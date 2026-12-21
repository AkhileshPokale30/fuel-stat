import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'demo_fuel_repository.dart';
import 'fuel_models.dart';
import '../../backend/backend_providers.dart';
import '../../backend/presentation_adapter.dart';
import '../auth/auth_providers.dart';

final fuelRepositoryProvider = Provider<FuelRepository>((ref) {
  ref.watch(authStateProvider.select((state) => state.valueOrNull?.uid));
  ref.watch(backendModeProvider);
  return DemoFuelRepository();
});
final fuelProvider = StateNotifierProvider<FuelController, FuelSnapshot>((ref) {
  if (ref.watch(backendModeProvider) != BackendMode.demo) {
    final view = ref.watch(backendViewProvider).valueOrNull;
    return FuelController(ref.watch(fuelRepositoryProvider),
        realSnapshot: view == null
            ? FuelSnapshot(
                transactions: const [],
                vehicle: null,
                pointsBalance: 0,
                lifetimePoints: 0)
            : BackendFuelSnapshot(view));
  }
  // A fresh demo controller per UID prevents demo state leaking across sessions.
  return FuelController(ref.watch(fuelRepositoryProvider));
});

/// UI → Riverpod controller → repository → immutable local snapshot.
class FuelController extends StateNotifier<FuelSnapshot> {
  FuelController(this.repository, {FuelSnapshot? realSnapshot})
      : _real = realSnapshot != null,
        super(realSnapshot ?? repository.snapshot);
  final bool _real;
  final FuelRepository repository;
  FuelTransaction refill(
      {required String stationId,
      required FuelType fuelType,
      required double amount}) {
    if (_real) throw StateError('Use the pending transaction repository');
    final result = repository.refill(
        stationId: stationId, fuelType: fuelType, amount: amount);
    state = repository.snapshot;
    return result;
  }

  FuelTransaction submitPayment(
      {required String requestId,
      required String paymentId,
      required String stationId,
      required FuelType fuelType,
      required int amountPaise}) {
    if (_real) throw StateError('Use the backend transaction repository');
    final t = repository.submitPayment(
        requestId: requestId,
        paymentId: paymentId,
        stationId: stationId,
        fuelType: fuelType,
        amountPaise: amountPaise);
    state = repository.snapshot;
    return t;
  }

  FuelTransaction verifyPayment(String id) {
    if (_real) throw StateError('Only the backend can verify');
    final t = repository.verifyPayment(id);
    state = repository.snapshot;
    return t;
  }

  void saveVehicle(Vehicle vehicle, {required bool creating}) {
    if (_real) throw StateError('Use the vehicle repository');
    repository.saveVehicle(vehicle, creating: creating);
    state = repository.snapshot;
  }

  void redeem(String id) {
    if (_real) throw StateError('Server redemption is not available yet');
    repository.redeem(id);
    state = repository.snapshot;
  }

  void reset() {
    if (_real) return;
    repository.reset();
    state = repository.snapshot;
  }
}
