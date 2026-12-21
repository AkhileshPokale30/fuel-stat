import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/supabase_config.dart';
import '../domain/models.dart';
import 'repositories.dart';
import 'redemption_support.dart';

/// Shared authenticated session, never a service-role client.
class SupabaseSession {
  SupabaseSession(this.db, this.auth, this.userId);
  final SupabaseClient db;
  final GoTrueClient auth;
  final String userId;
  String get uid {
    if (auth.currentSession?.user.id != userId) {
      throw StateError('Authenticated session changed');
    }
    return userId;
  }

  Stream<List<Map<String, dynamic>>> watch(String table, List<String> key,
      {bool owned = true, bool active = false, bool recent = false}) {
    final owner = uid;
    late final StreamController<List<Map<String, dynamic>>> controller;
    RealtimeChannel? channel;
    Timer? timer;
    var closed = false, fetching = false, again = false;
    Future<void> refresh() async {
      if (closed) return;
      if (fetching) {
        again = true;
        return;
      }
      fetching = true;
      try {
        uid;
        final query = db.from(table).select();
        final filtered = owned
            ? query.eq('user_id', owner)
            : active
                ? query.eq('active', true)
                : query;
        final rows = await (recent
                ? filtered.order('created_at', ascending: false)
                : filtered)
            .timeout(const Duration(seconds: 15));
        uid;
        if (!closed) controller.add(rows);
      } catch (error, stack) {
        if (!closed) controller.addError(error, stack);
      } finally {
        fetching = false;
        if (again && !closed) {
          again = false;
          unawaited(refresh());
        }
      }
    }

    Future<void> start() async {
      try {
        final token = await supabaseAccessToken(auth, expectedUserId: userId);
        uid;
        if (closed) return;
        if (token == null) {
          throw StateError('Sign in before accessing Supabase');
        }
        await db.realtime.setAuth(token);
        if (closed) return;
        channel = db.channel('fuel-$table-${const Uuid().v4()}');
        final filter = owned
            ? PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'user_id',
                value: owner)
            : null;
        for (final event in [
          PostgresChangeEvent.insert,
          PostgresChangeEvent.update
        ]) {
          channel!.onPostgresChanges(
              event: event,
              schema: 'public',
              table: table,
              filter: filter,
              callback: (_) => unawaited(refresh()));
        }
        channel!.subscribe((status, _) {
          if (status == RealtimeSubscribeStatus.subscribed) {
            unawaited(refresh());
          }
        });
        // DELETE broadcasts are intentionally disabled by our migration. Also
        // catch catalogue deactivation and missed events with authorized REST.
        timer = Timer.periodic(
            const Duration(seconds: 30), (_) => unawaited(refresh()));
        await refresh();
      } catch (error, stack) {
        if (!closed) controller.addError(error, stack);
      }
    }

    controller = StreamController(
        onListen: () => unawaited(start()),
        onCancel: () async {
          closed = true;
          timer?.cancel();
          final current = channel;
          if (current != null) await db.removeChannel(current);
        });
    return controller.stream;
  }
}

/// PostgreSQL snake_case / timestamptz / bigint -> unchanged domain models.
Map<String, Object?> supabaseDomainRow(Map<String, dynamic> row,
    {bool profile = false}) {
  final result = <String, Object?>{};
  for (final entry in row.entries) {
    final name = entry.key.replaceAllMapped(
        RegExp(r'_([a-z])'), (match) => match[1]!.toUpperCase());
    Object? value = entry.value;
    if (value != null &&
        const [
          'createdAt',
          'updatedAt',
          'verifiedAt',
          'redeemedAt',
          'processedAt',
          'reversedAt'
        ].contains(name)) {
      value = DateTime.parse(value as String);
    }
    if (value is String &&
        const [
          'amountPaise',
          'quantityMl',
          'pricePerLitrePaise',
          'petrolPricePaise',
          'dieselPricePaise',
          'availablePoints',
          'lifetimePoints',
          'pointsEarned',
          'points',
          'fuelSpendPaise',
          'fuelQuantityMl',
          'pointsCost',
          'valuePaise',
          'pointsSpent'
        ].contains(name)) {
      value = int.parse(value);
    }
    result[name] = value;
  }
  if (profile) result['id'] = row['user_id'];
  return result;
}

T _parse<T>(Map<String, dynamic> row, T Function(Map<String, Object?>) factory,
    {String? uid, bool profile = false}) {
  if (uid != null && row['user_id'] != uid) {
    throw const FormatException('Inconsistent backend identity');
  }
  return factory(supabaseDomainRow(row, profile: profile));
}

class SupabaseUserRepository implements UserRepository {
  SupabaseUserRepository(this.session);
  final SupabaseSession session;
  @override
  Future<void> ensureCurrentUser() async {
    session.uid;
    final user = session.auth.currentUser!;
    await session.db.rpc('bootstrap_profile', params: {
      'p_display_name':
          user.userMetadata?['full_name'] ?? user.userMetadata?['name'] ?? '',
      'p_photo_url':
          user.userMetadata?['avatar_url'] ?? user.userMetadata?['picture'],
      'p_phone_number': user.phone
    }).timeout(const Duration(seconds: 15));
    session.uid;
  }

  @override
  Stream<AppUser?> watchCurrentUser() =>
      session.watch('profiles', ['user_id']).map((rows) => rows.isEmpty
          ? null
          : _parse(rows.single, AppUser.fromMap,
              uid: session.uid, profile: true));
  @override
  Future<void> updateProfile(
      {required String displayName, String? phoneNumber}) async {
    await session.db
        .from('profiles')
        .update(
            {'display_name': displayName.trim(), 'phone_number': phoneNumber})
        .eq('user_id', session.uid)
        .timeout(const Duration(seconds: 15));
    session.uid;
  }
}

class SupabaseVehicleRepository implements VehicleRepository {
  SupabaseVehicleRepository(this.session);
  final SupabaseSession session;
  Future<void> _save(Future<void> Function() write) async {
    try {
      await write().timeout(const Duration(seconds: 15));
      session.uid;
    } on PostgrestException catch (error) {
      throw VehicleSaveFailure(switch (error.code) {
        '23505' =>
          'Your account already has a vehicle. Open Vehicle Profile to edit or replace it.',
        '42703' ||
        'PGRST204' =>
          'Vehicle setup is temporarily unavailable. Please try again later.',
        '42501' ||
        'PGRST301' =>
          'Your session could not save this vehicle. Sign out and sign in again.',
        '23503' =>
          'Your profile is not ready yet. Reopen the app and try again.',
        '23514' =>
          'Check your registration number and vehicle details, then try again.',
        _ =>
          'Could not confirm the save. Check Vehicle Profile before trying again.',
      });
    }
  }

  Map<String, Object?> _fields(
      String nickname, String registration, String type, FuelType fuel) {
    if (nickname.trim().isEmpty ||
        registration.trim().isEmpty ||
        type.trim().isEmpty) {
      throw ArgumentError('Vehicle fields required');
    }
    return {
      'nickname': nickname.trim(),
      'registration_number': registration.trim().toUpperCase(),
      'vehicle_type': type.trim(),
      'fuel_type': fuel.name
    };
  }

  @override
  Stream<List<Vehicle>> getVehicles() =>
      session.watch('vehicles', ['id']).map((rows) => rows
          .map((r) => _parse(r, Vehicle.fromMap, uid: session.uid))
          .toList());
  @override
  Future<String> createVehicle(
      {required String nickname,
      required String registrationNumber,
      required String vehicleType,
      required FuelType fuelType,
      String? make,
      String? model,
      int? modelYear}) async {
    final id = const Uuid().v4();
    await _save(() async {
      await session.db.from('vehicles').insert({
        'id': id,
        'user_id': session.uid,
        ..._fields(nickname, registrationNumber, vehicleType, fuelType),
        if (make != null) 'make': make,
        if (model != null) 'model': model,
        if (modelYear != null) 'model_year': modelYear
      });
    });
    return id;
  }

  @override
  Future<void> updateVehicle(String id,
      {required String nickname,
      required String registrationNumber,
      required String vehicleType,
      required FuelType fuelType,
      String? make,
      String? model,
      int? modelYear}) async {
    await _save(() async {
      await session.db
          .from('vehicles')
          .update({
            ..._fields(nickname, registrationNumber, vehicleType, fuelType),
            'make': make,
            'model': model,
            'model_year': modelYear
          })
          .eq('id', id)
          .eq('user_id', session.uid);
    });
  }

  @override
  Future<void> deleteVehicle(String id) async {
    await session.db
        .from('vehicles')
        .delete()
        .eq('id', id)
        .eq('user_id', session.uid)
        .timeout(const Duration(seconds: 15));
    session.uid;
  }
}

class SupabaseStationRepository implements StationRepository {
  SupabaseStationRepository(this.session);
  final SupabaseSession session;
  @override
  Stream<List<FuelStation>> getStations({bool partnersOnly = false}) => session
      .watch('stations', ['id'], owned: false, active: true)
      .map((rows) => rows
          .where((r) => !partnersOnly || r['is_partner'] == true)
          .map((r) => _parse(r, FuelStation.fromMap))
          .toList());
  @override
  Future<FuelStation?> getStationById(String id) async {
    session.uid;
    final row = await session.db
        .from('stations')
        .select()
        .eq('id', id)
        .eq('active', true)
        .maybeSingle()
        .timeout(const Duration(seconds: 15));
    session.uid;
    return row == null ? null : _parse(row, FuelStation.fromMap);
  }
}

class SupabaseFuelTransactionRepository implements FuelTransactionRepository {
  SupabaseFuelTransactionRepository(this.session);
  final SupabaseSession session;
  @override
  String newTransactionId() {
    session.uid;
    return const Uuid().v4();
  }

  @override
  Stream<TransactionFeed> getTransactions() => session
      .watch('fuel_transactions', ['id'], recent: true)
      .map((rows) => TransactionFeed(rows
          .map((r) => _parse(r, FuelTransaction.fromMap, uid: session.uid))
          .toList()));
  @override
  Future<void> createTransaction(
      String requestId, FuelTransactionInput input) async {
    input.validate();
    final uid = session.uid;
    final fields = <String, Object?>{
      'id': requestId,
      'user_id': uid,
      'vehicle_id': input.vehicleId,
      'station_id': input.stationId,
      'fuel_type': input.fuelType.name,
      'amount_paise': input.amountPaise,
      'quantity_ml': input.quantityMl,
      'price_per_litre_paise': input.pricePerLitrePaise,
      if (input.paymentId != null) 'payment_id': input.paymentId
    };
    Future<bool> identicalExisting() async {
      final row = await session.db
          .from('fuel_transactions')
          .select()
          .eq('id', requestId)
          .eq('user_id', uid)
          .maybeSingle()
          .timeout(const Duration(seconds: 15));
      session.uid;
      if (row == null) return false;
      if (fields.entries.any((e) => row[e.key] != e.value)) {
        throw StateError('Request ID belongs to another submission');
      }
      return true;
    }

    if (await identicalExisting()) return;
    try {
      // Only allowed claim columns; server owns timestamps/status/points/provenance.
      await session.db
          .from('fuel_transactions')
          .insert(fields)
          .timeout(const Duration(seconds: 15));
      session.uid;
    } on PostgrestException catch (error) {
      if (error.code != '23505' || !await identicalExisting()) rethrow;
    }
  }
}

class SupabaseRewardsRepository implements RewardsRepository {
  SupabaseRewardsRepository(this.session);
  final SupabaseSession session;
  @override
  Stream<RewardAccount?> watchAccount() =>
      session.watch('reward_accounts', ['user_id']).map((rows) => rows.isEmpty
          ? null
          : _parse(rows.single, RewardAccount.fromMap, uid: session.uid));
  @override
  Stream<List<Reward>> getRewards() => session
      .watch('rewards', ['id'], owned: false, active: true)
      .map((rows) => rows.map((r) => _parse(r, Reward.fromMap)).toList());
  @override
  Stream<List<RewardLedgerEntry>> watchLedger() =>
      session.watch('reward_ledger', ['id'], recent: true).map((rows) => rows
          .map((r) => _parse(r, RewardLedgerEntry.fromMap, uid: session.uid))
          .toList());
  @override
  Stream<List<RewardRedemption>> getRedemptions() =>
      session.watch('redemptions', ['id'], recent: true).map((rows) => rows
          .map((r) => _parse(r, RewardRedemption.fromMap, uid: session.uid))
          .toList());
}

class SupabasePassportRepository implements PassportRepository {
  SupabasePassportRepository(this.session);
  final SupabaseSession session;
  @override
  Stream<MonthlyProgress?> watchMonthlyProgress(int year, int month) => session
          .watch('monthly_progress', ['user_id', 'year', 'month']).map((rows) {
        final matching =
            rows.where((r) => r['year'] == year && r['month'] == month);
        return matching.isEmpty
            ? null
            : _parse(matching.single, MonthlyProgress.fromMap,
                uid: session.uid);
      });
  @override
  Stream<FuelPassport?> watchPassport(int year) =>
      session.watch('fuel_passports', ['user_id', 'year']).map((rows) {
        final matching = rows.where((r) => r['year'] == year);
        return matching.isEmpty
            ? null
            : _parse(matching.single, FuelPassport.fromMap, uid: session.uid);
      });
}

class SupabaseRedemptionService implements RedemptionService {
  SupabaseRedemptionService(this.session);
  final SupabaseSession session;
  @override
  Future<String> redeem(
      {required String rewardId, required String requestId}) async {
    session.uid;
    try {
      final data = await session.db.rpc('redeem_reward', params: {
        'p_reward_id': rewardId,
        'p_request_id': requestId
      }).timeout(const Duration(seconds: 15));
      session.uid;
      if (data is! Map || data['redemption_id'] is! String) {
        throw const RedemptionFailure('Check history before trying again.');
      }
      return data['redemption_id'] as String;
    } on PostgrestException catch (error) {
      throw RedemptionFailure(switch (error.message) {
        'INSUFFICIENT_POINTS' => 'Not enough points for this reward.',
        'INACTIVE_REWARD' => 'This reward is no longer available.',
        'REQUEST_CONFLICT' ||
        'RECONCILIATION_REQUIRED' =>
          'This request needs trusted support review.',
        _ => 'Unable to confirm. Check history or retry the same request.',
      });
    }
  }
}
