import 'dart:async';
import 'dart:convert';

import 'package:ev_stat/backend/backend_providers.dart';
import 'package:ev_stat/backend/domain/models.dart' as domain;
import 'package:ev_stat/backend/repositories/redemption_support.dart';
import 'package:ev_stat/backend/repositories/repositories.dart';
import 'package:ev_stat/backend/repositories/supabase_repositories.dart';
import 'package:ev_stat/core/config/supabase_config.dart';
import 'package:ev_stat/features/auth/auth_providers.dart';
import 'package:ev_stat/features/auth/auth_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

class _User extends Fake implements User {
  _User(this.id);
  @override
  final String id;
  @override
  Map<String, dynamic> get userMetadata => {'full_name': 'Alice'};
  @override
  String? get phone => null;
}

class _Auth extends Fake implements GoTrueClient {
  User? user = _User('supabase-alice');
  bool expired = false;
  final refreshRequests = <bool>[];
  Future<AuthResponse> Function()? refreshResult;
  @override
  User? get currentUser => user;
  @override
  Session? get currentSession {
    if (user == null) return null;
    final session = Session(
        accessToken: 'fake-supabase-access-token',
        tokenType: 'bearer',
        user: user!);
    session.expiresAt = expired ? 1 : 4102444800;
    return session;
  }

  @override
  Future<AuthResponse> refreshSession([String? refreshToken]) async {
    refreshRequests.add(true);
    if (refreshResult != null) return refreshResult!();
    expired = false;
    return AuthResponse(session: currentSession);
  }
}

class _Request {
  _Request(this.method, this.url, this.headers, this.body);
  final String method;
  final Uri url;
  final Map<String, String> headers;
  final Map<String, dynamic>? body;
}

class _Http extends http.BaseClient {
  final requests = <_Request>[];
  FutureOr<http.Response> Function(_Request)? respond;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().bytesToString();
    final captured = _Request(request.method, request.url, request.headers,
        body.isEmpty ? null : jsonDecode(body) as Map<String, dynamic>);
    requests.add(captured);
    final response =
        respond == null ? http.Response('', 204) : await respond!(captured);
    return http.StreamedResponse(
        Stream.value(response.bodyBytes), response.statusCode,
        headers: {'content-type': 'application/json', ...response.headers},
        request: request);
  }
}

SupabaseClient _client(_Auth auth, _Http httpClient) {
  final client = SupabaseClient(
      'https://test.invalid', 'sb_publishable_test_only',
      httpClient: httpClient,
      accessToken: () =>
          supabaseAccessToken(auth, expectedUserId: 'supabase-alice'),
      authOptions: const AuthClientOptions(autoRefreshToken: false));
  addTearDown(client.dispose);
  return client;
}

class _RowsSession extends SupabaseSession {
  _RowsSession(super.db, super.auth, super.userId, this.tables);
  final Map<String, List<Map<String, dynamic>>> tables;
  @override
  Stream<List<Map<String, dynamic>>> watch(String table, List<String> key,
      {bool owned = true, bool active = false, bool recent = false}) {
    uid;
    return Stream.value(tables[table] ?? []);
  }
}

class _Channel extends Fake implements RealtimeChannel {
  final events = <PostgresChangeEvent>[];
  final filters = <PostgresChangeFilter?>[];
  @override
  RealtimeChannel onPostgresChanges(
      {required PostgresChangeEvent event,
      String? schema,
      String? table,
      PostgresChangeFilter? filter,
      List<PostgresChangeFilter>? filters,
      List<String>? select,
      required void Function(PostgresChangePayload) callback}) {
    events.add(event);
    this.filters.add(filter);
    return this;
  }

  @override
  RealtimeChannel subscribe(
          [void Function(RealtimeSubscribeStatus, Object?)? callback,
          Duration? timeout]) =>
      this;
}

class _WatchClient extends SupabaseClient {
  _WatchClient(_Auth auth, _Http httpClient)
      : super('https://test.invalid', 'sb_publishable_test_only',
            httpClient: httpClient,
            accessToken: () =>
                supabaseAccessToken(auth, expectedUserId: 'supabase-alice'),
            authOptions: const AuthClientOptions(autoRefreshToken: false));
  final observed = _Channel();
  bool removed = false;
  @override
  RealtimeChannel channel(String name,
          {RealtimeChannelConfig opts = const RealtimeChannelConfig()}) =>
      observed;
  @override
  Future<String> removeChannel(RealtimeChannel channel) async {
    removed = true;
    return 'ok';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'same-user auth refresh retains redemption intents; identity changes clear them',
      () async {
    final events = StreamController<AuthUser?>();
    final container = ProviderContainer(overrides: [
      authStateProvider.overrideWith((ref) => events.stream),
    ]);
    addTearDown(events.close);
    addTearDown(container.dispose);
    final subscription = container.listen(authStateProvider, (_, __) {});
    addTearDown(subscription.close);
    events.add(const AuthUser(uid: 'alice'));
    await Future<void>.delayed(Duration.zero);
    final intents = container.read(redemptionRequestIdsProvider);
    intents['reward'] = 'retry-same-request';
    events.add(const AuthUser(uid: 'alice', displayName: 'Updated'));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(redemptionRequestIdsProvider), same(intents));
    events.add(const AuthUser(uid: 'bob'));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(redemptionRequestIdsProvider), isEmpty);
  });
  test('backend modes are explicit and Supabase is the default', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(backendModeProvider), BackendMode.supabase);
    for (final mode in BackendMode.values) {
      expect(backendModeFromEnvironment(mode.name), mode);
    }
    expect(() => backendModeFromEnvironment('typo'), throwsStateError);
  });
  test('only HTTPS build-time publishable configuration is accepted', () {
    const SupabaseConfig(
            url: 'https://test.supabase.co',
            publishableKey: 'sb_publishable_test')
        .validate();
    for (final config in [
      const SupabaseConfig(
          url: 'http://test.supabase.co',
          publishableKey: 'sb_publishable_test'),
      const SupabaseConfig(
          url: 'https://user:password@test.invalid',
          publishableKey: 'sb_publishable_test'),
      const SupabaseConfig(
          url: 'https://test.supabase.co',
          publishableKey: 'sb_secret_not_allowed'),
      const SupabaseConfig(url: '', publishableKey: ''),
    ]) {
      expect(config.validate, throwsStateError);
    }
    expect(SupabaseConfig.fromEnvironment().isConfigured, false);
  });
  test('Supabase SDK refresh is guarded across account switches', () async {
    final auth = _Auth();
    expect(await supabaseAccessToken(auth), 'fake-supabase-access-token');
    expect(auth.refreshRequests, isEmpty);
    auth.expired = true;
    final pending = Completer<AuthResponse>();
    auth.refreshResult = () => pending.future;
    final old = supabaseAccessToken(auth, expectedUserId: 'supabase-alice');
    auth.user = _User('supabase-bob');
    pending.complete(AuthResponse(session: auth.currentSession));
    await expectLater(old, throwsStateError);
    auth.user = null;
    expect(await supabaseAccessToken(auth), isNull);
  });
  test('OAuth callback is restricted to the exact Android redirect', () {
    expect(isSupabaseAuthCallback(Uri.parse('$supabaseAuthRedirect?code=test')),
        true);
    for (final link in [
      'evil://auth-callback',
      'fule.stat://other',
      'fule.stat://auth-callback/extra',
      'https://example.com?code=anything',
      supabaseAuthRedirect,
      '$supabaseAuthRedirect#access_token=anything',
      '$supabaseAuthRedirect?code=test#access_token=anything'
    ]) {
      expect(isSupabaseAuthCallback(Uri.parse(link)), false);
    }
  });
  test('all six Supabase repositories route through Riverpod without Firebase',
      () {
    final auth = _Auth(), httpClient = _Http();
    final session =
        SupabaseSession(_client(auth, httpClient), auth, 'supabase-alice');
    final container = ProviderContainer(overrides: [
      backendModeProvider.overrideWithValue(BackendMode.supabase),
      supabaseSessionProvider.overrideWithValue(session),
    ]);
    addTearDown(container.dispose);
    expect(
        container.read(userRepositoryProvider), isA<SupabaseUserRepository>());
    expect(container.read(vehicleRepositoryProvider),
        isA<SupabaseVehicleRepository>());
    expect(container.read(stationRepositoryProvider),
        isA<SupabaseStationRepository>());
    expect(container.read(fuelTransactionRepositoryProvider),
        isA<SupabaseFuelTransactionRepository>());
    expect(container.read(rewardsRepositoryProvider),
        isA<SupabaseRewardsRepository>());
    expect(container.read(passportRepositoryProvider),
        isA<SupabasePassportRepository>());
    expect(container.read(redemptionServiceProvider),
        isA<SupabaseRedemptionService>());
    expect(container.read(backendAccountLabelProvider), 'FUEL STAT ACCOUNT');
  });
  test(
      'profile and vehicle writes send only normal fields with a Supabase bearer',
      () async {
    final auth = _Auth(), httpClient = _Http();
    final session =
        SupabaseSession(_client(auth, httpClient), auth, 'supabase-alice');
    final users = SupabaseUserRepository(session);
    await users.ensureCurrentUser();
    expect(httpClient.requests.last.body, {
      'p_display_name': 'Alice',
      'p_photo_url': null,
      'p_phone_number': null
    });
    await users.updateProfile(displayName: ' Updated ', phoneNumber: null);
    expect(httpClient.requests.last.body,
        {'display_name': 'Updated', 'phone_number': null});
    final id = await SupabaseVehicleRepository(session).createVehicle(
        nickname: ' Car ',
        registrationNumber: ' ka-01 ',
        vehicleType: 'car',
        fuelType: domain.FuelType.petrol);
    expect(RegExp(r'^[0-9a-f-]{36}$').hasMatch(id), true);
    expect(httpClient.requests.last.body, {
      'id': id,
      'user_id': 'supabase-alice',
      'nickname': 'Car',
      'registration_number': 'KA-01',
      'vehicle_type': 'car',
      'fuel_type': 'petrol'
    });
    for (final r in httpClient.requests) {
      expect(r.headers['Authorization'] ?? r.headers['authorization'],
          'Bearer fake-supabase-access-token');
      expect(r.url.host, 'test.invalid');
    }
  });
  test(
      'blank vehicle metadata is omitted so basic saves work on the older schema',
      () async {
    final auth = _Auth(), httpClient = _Http();
    httpClient.respond = (request) => request.body!.keys
            .any((key) => const ['make', 'model', 'model_year'].contains(key))
        ? http.Response(
            jsonEncode(
                {'code': 'PGRST204', 'message': 'missing vehicle column'}),
            400)
        : http.Response('', 201);
    final repo = SupabaseVehicleRepository(
        SupabaseSession(_client(auth, httpClient), auth, 'supabase-alice'));
    await repo.createVehicle(
        nickname: 'Car',
        registrationNumber: 'TEST-01',
        vehicleType: 'Car',
        fuelType: domain.FuelType.diesel);
    expect(httpClient.requests.single.body!.containsKey('make'), false);
    expect(httpClient.requests.single.body!['fuel_type'], 'diesel');
  });
  test(
      'optional vehicle metadata persists when supplied and can be cleared on edit',
      () async {
    final auth = _Auth(), httpClient = _Http();
    final repo = SupabaseVehicleRepository(
        SupabaseSession(_client(auth, httpClient), auth, 'supabase-alice'));
    final id = await repo.createVehicle(
        nickname: 'Car',
        registrationNumber: 'TEST-01',
        vehicleType: 'SUV',
        fuelType: domain.FuelType.petrol,
        make: 'Hyundai',
        model: 'Creta',
        modelYear: 2024);
    expect(httpClient.requests.last.body!['make'], 'Hyundai');
    expect(httpClient.requests.last.body!['model_year'], 2024);
    await repo.updateVehicle(id,
        nickname: 'Car',
        registrationNumber: 'TEST-01',
        vehicleType: 'SUV',
        fuelType: domain.FuelType.petrol);
    expect(httpClient.requests.last.body!['make'], isNull);
    expect(httpClient.requests.last.body!.containsKey('make'), true);
  });
  test(
      'duplicate vehicle and schema failures give useful errors without database details',
      () async {
    final auth = _Auth(), httpClient = _Http();
    var code = '23505';
    httpClient.respond = (_) => http.Response(
        jsonEncode({'code': code, 'message': 'private database details'}), 400);
    final repo = SupabaseVehicleRepository(
        SupabaseSession(_client(auth, httpClient), auth, 'supabase-alice'));
    Future<String> save() => repo.createVehicle(
        nickname: 'Car',
        registrationNumber: 'TEST-01',
        vehicleType: 'Car',
        fuelType: domain.FuelType.petrol);
    await expectLater(
        save(),
        throwsA(isA<VehicleSaveFailure>().having(
            (e) => e.message, 'message', contains('already has a vehicle'))));
    code = 'PGRST204';
    await expectLater(
        save(),
        throwsA(isA<VehicleSaveFailure>().having((e) => e.message, 'message',
            'Vehicle setup is temporarily unavailable. Please try again later.')));
  });
  test(
      'fuel retries reuse the UUID and never send client status, points or dates',
      () async {
    final auth = _Auth(), httpClient = _Http();
    Map<String, dynamic>? stored;
    httpClient.respond = (r) {
      if (r.method == 'GET') {
        return http.Response(jsonEncode(stored == null ? [] : [stored]), 200);
      }
      stored = {...r.body!, 'status': 'verified', 'points_earned': 100};
      return http.Response('', 201);
    };
    final repo = SupabaseFuelTransactionRepository(
        SupabaseSession(_client(auth, httpClient), auth, 'supabase-alice'));
    final id = repo.newTransactionId();
    const input = FuelTransactionInput(
        vehicleId: '30000000-0000-4000-8000-000000000001',
        stationId: '10000000-0000-4000-8000-000000000001',
        fuelType: domain.FuelType.petrol,
        amountPaise: 100000,
        quantityMl: 10000,
        pricePerLitrePaise: 10000);
    await repo.createTransaction(id, input);
    await repo.createTransaction(id, input);
    final writes =
        httpClient.requests.where((r) => r.method == 'POST').toList();
    expect(writes.length, 1);
    expect(writes.single.body!.keys.toSet(), {
      'id',
      'user_id',
      'vehicle_id',
      'station_id',
      'fuel_type',
      'amount_paise',
      'quantity_ml',
      'price_per_litre_paise'
    });
    await expectLater(
        repo.createTransaction(
            id,
            const FuelTransactionInput(
                vehicleId: 'different-vehicle',
                stationId: '10000000-0000-4000-8000-000000000001',
                fuelType: domain.FuelType.petrol,
                amountPaise: 100000,
                quantityMl: 10000,
                pricePerLitrePaise: 10000)),
        throwsStateError);
  });
  test(
      'redemption RPC never sends UID, cost or balances; late switched-user response is discarded',
      () async {
    final auth = _Auth(), httpClient = _Http();
    httpClient.respond = (r) => http.Response(
        jsonEncode({'redemption_id': 'trusted-id', 'status': 'pending'}), 200);
    final service = SupabaseRedemptionService(
        SupabaseSession(_client(auth, httpClient), auth, 'supabase-alice'));
    expect(
        await service.redeem(
            rewardId: 'reward-id', requestId: 'request_1234567890'),
        'trusted-id');
    expect(httpClient.requests.single.body,
        {'p_reward_id': 'reward-id', 'p_request_id': 'request_1234567890'});
    httpClient.respond = (r) {
      auth.user = null;
      return http.Response(jsonEncode({'redemption_id': 'old-id'}), 200);
    };
    await expectLater(
        service.redeem(rewardId: 'reward-id', requestId: 'request_1234567890'),
        throwsStateError);
    final count = httpClient.requests.length;
    await expectLater(
        service.redeem(rewardId: 'reward-id', requestId: 'request_1234567890'),
        throwsStateError);
    expect(httpClient.requests.length, count);
  });
  test(
      'identity switch while acquiring a token blocks the RPC before HTTP submission',
      () async {
    final auth = _Auth(), httpClient = _Http();
    auth.expired = true;
    final pending = Completer<AuthResponse>();
    auth.refreshResult = () => pending.future;
    final service = SupabaseRedemptionService(
        SupabaseSession(_client(auth, httpClient), auth, 'supabase-alice'));
    final response =
        service.redeem(rewardId: 'reward', requestId: 'request_1234567890');
    final assertion = expectLater(response, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    auth.user = _User('supabase-bob');
    pending.complete(AuthResponse(session: auth.currentSession));
    await assertion;
    expect(httpClient.requests, isEmpty);
  });
  test('safe redemption errors hide raw database details', () async {
    final auth = _Auth(), httpClient = _Http();
    final service = SupabaseRedemptionService(
        SupabaseSession(_client(auth, httpClient), auth, 'supabase-alice'));
    httpClient.respond = (r) => http.Response(
        jsonEncode({
          'code': 'P0001',
          'message': 'INSUFFICIENT_POINTS',
          'details': 'private debug',
          'hint': null
        }),
        400);
    await expectLater(
        service.redeem(rewardId: 'reward', requestId: 'request_1234567890'),
        throwsA(isA<RedemptionFailure>().having(
            (e) => e.message, 'safe', 'Not enough points for this reward.')));
    httpClient.respond = (r) => http.Response(
        jsonEncode({
          'code': 'XX000',
          'message': 'private credentials',
          'details': null,
          'hint': null
        }),
        500);
    await expectLater(
        service.redeem(rewardId: 'reward', requestId: 'request_1234567890'),
        throwsA(isA<RedemptionFailure>()
            .having((e) => e.message, 'redacted', isNot(contains('private')))));
  });
  test(
      'watch uses owner-filtered REST, only INSERT/UPDATE, and disposes the channel',
      () async {
    final auth = _Auth(), httpClient = _Http();
    httpClient.respond = (r) => http.Response(
        jsonEncode([
          {'user_id': 'supabase-alice', 'available_points': 100}
        ]),
        200);
    final client = _WatchClient(auth, httpClient);
    addTearDown(client.dispose);
    final session = SupabaseSession(client, auth, 'supabase-alice');
    final rows = await session.watch('reward_accounts', ['user_id']).first;
    expect(rows.single['available_points'], 100);
    expect(httpClient.requests.single.url.queryParameters['user_id'],
        'eq.supabase-alice');
    expect(client.observed.events,
        [PostgresChangeEvent.insert, PostgresChangeEvent.update]);
    expect(
        client.observed.filters.every(
            (f) => f?.column == 'user_id' && f?.value == 'supabase-alice'),
        true);
    expect(client.removed, true);
  });
  test(
      'snake-case PostgreSQL data maps all ten tables into existing domain models',
      () async {
    final auth = _Auth(), httpClient = _Http();
    const uid = 'supabase-alice';
    const created = '2026-10-03T00:00:00+00:00';
    final session = _RowsSession(_client(auth, httpClient), auth, uid, {
      'profiles': [
        {
          'user_id': uid,
          'display_name': 'Alice',
          'email': 'alice@test.invalid',
          'created_at': created
        }
      ],
      'vehicles': [
        {
          'id': 'vehicle',
          'user_id': uid,
          'nickname': 'Car',
          'registration_number': 'KA01',
          'vehicle_type': 'car',
          'fuel_type': 'petrol'
        }
      ],
      'stations': [
        {
          'id': 'station',
          'name': 'Demo',
          'brand': 'Fictional',
          'address': 'Demo area',
          'latitude': 12.0,
          'longitude': 77.0,
          'is_partner': true,
          'petrol_price_paise': '10000',
          'diesel_price_paise': 9000,
          'active': true
        }
      ],
      'fuel_transactions': [
        {
          'id': 'fuel',
          'user_id': uid,
          'vehicle_id': 'vehicle',
          'station_id': 'station',
          'fuel_type': 'petrol',
          'amount_paise': '100000',
          'quantity_ml': 10000,
          'price_per_litre_paise': 10000,
          'status': 'verified',
          'points_earned': '100',
          'created_at': created,
          'verified_at': created,
          'verification_method': 'development_structural'
        }
      ],
      'reward_accounts': [
        {
          'user_id': uid,
          'available_points': '25',
          'lifetime_points': '100',
          'current_tier': 'silver',
          'stamps_completed': 3
        }
      ],
      'reward_ledger': [
        {
          'id': 'ledger',
          'user_id': uid,
          'redemption_id': 'redemption',
          'type': 'rewardRedeem',
          'points': '-75',
          'reason': 'Pending request',
          'created_at': created
        }
      ],
      'monthly_progress': [
        {
          'user_id': uid,
          'year': 2026,
          'month': 10,
          'fuel_spend_paise': '300000',
          'fuel_quantity_ml': '30000',
          'verified_refills': 2,
          'verified_partner_refills': 2,
          'first_refill_completed': true,
          'second_refill_completed': true,
          'verified_refill_completed': true,
          'litres_target_completed': true,
          'mission_completed': true,
          'stamp_awarded': true
        }
      ],
      'fuel_passports': [
        {
          'user_id': uid,
          'year': 2026,
          'completed_months': [1, 2, 10],
          'total_stamps': 3,
          'annual_reward_unlocked': false
        }
      ],
      'rewards': [
        {
          'id': 'reward',
          'title': 'Demo',
          'description': 'Not real',
          'points_cost': '75',
          'type': 'fuelVoucher',
          'value_paise': '5000',
          'active': true
        }
      ],
      'redemptions': [
        {
          'id': 'redemption',
          'user_id': uid,
          'reward_id': 'reward',
          'points_spent': '75',
          'status': 'pending',
          'request_id': 'request_1234567890',
          'created_at': created
        }
      ],
    });
    expect((await SupabaseUserRepository(session).watchCurrentUser().first)!.id,
        uid);
    expect(
        (await SupabaseVehicleRepository(session).getVehicles().first)
            .single
            .fuelType,
        domain.FuelType.petrol);
    expect(
        (await SupabaseStationRepository(session).getStations().first)
            .single
            .petrolPricePaise,
        10000);
    final feed = await SupabaseFuelTransactionRepository(session)
        .getTransactions()
        .first;
    expect(feed.transactions.single.pointsEarned, 100);
    expect(feed.isFromCache, false);
    expect(feed.transactions.single.createdAt, DateTime.utc(2026, 10, 3));
    final rewards = SupabaseRewardsRepository(session);
    expect((await rewards.watchAccount().first)!.currentTier,
        domain.RewardTier.silver);
    expect((await rewards.watchLedger().first).single.points, -75);
    expect((await rewards.getRewards().first).single.pointsCost, 75);
    expect((await rewards.getRedemptions().first).single.status,
        domain.RedemptionStatus.pending);
    final passports = SupabasePassportRepository(session);
    expect(
        (await passports.watchMonthlyProgress(2026, 10).first)!.fuelQuantityMl,
        30000);
    expect(await passports.watchMonthlyProgress(2026, 11).first, isNull);
    expect((await passports.watchPassport(2026).first)!.completedMonths,
        [1, 2, 10]);
    expect(await passports.watchPassport(2027).first, isNull);
  });
  test(
      'malformed dates and cross-user streamed rows fail rather than fabricating balances',
      () async {
    expect(() => supabaseDomainRow({'created_at': 'not-a-date'}),
        throwsFormatException);
    final auth = _Auth(), httpClient = _Http();
    final session =
        _RowsSession(_client(auth, httpClient), auth, 'supabase-alice', {
      'reward_accounts': [
        {
          'user_id': 'supabase-bob',
          'available_points': 999,
          'lifetime_points': 999,
          'current_tier': 'bronze',
          'stamps_completed': 0
        }
      ]
    });
    await expectLater(SupabaseRewardsRepository(session).watchAccount().first,
        throwsFormatException);
  });
}
