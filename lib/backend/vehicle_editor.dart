import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../features/fuel/fuel_models.dart';
import '../features/fuel/fuel_providers.dart';
import 'backend_providers.dart';
import 'presentation_adapter.dart';
import 'domain/models.dart' as domain;
import 'repositories/repositories.dart';

class VehicleEditor extends ConsumerStatefulWidget {
  const VehicleEditor({super.key, this.replace = false});
  final bool replace;
  @override
  ConsumerState<VehicleEditor> createState() => _VehicleEditorState();
}

class _VehicleEditorState extends ConsumerState<VehicleEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _nickname,
      _registration,
      _type,
      _make,
      _model;
  late FuelType _fuelType;
  Vehicle? _original;
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _original = ref.read(currentVehicleProvider);
    final v = widget.replace ? null : _original;
    _nickname = TextEditingController(text: v?.nickname);
    _registration = TextEditingController(text: v?.registrationNumber);
    _type = TextEditingController(text: v?.vehicleType ?? 'Car');
    _make = TextEditingController(text: v?.make);
    _model = TextEditingController(text: v?.model);
    _fuelType = v?.fuelType ?? FuelType.petrol;
  }

  @override
  void dispose() {
    for (final field in [_nickname, _registration, _type, _make, _model]) {
      field.dispose();
    }
    super.dispose();
  }

  String? _optional(TextEditingController field) =>
      field.text.trim().isEmpty ? null : field.text.trim();
  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final current = ref.read(currentVehicleProvider);
      if (current?.id != _original?.id) throw StateError('Vehicle changed');
      final demo = ref.read(backendModeProvider) == BackendMode.demo;
      final fuel = domain.FuelType.values.byName(_fuelType.name);
      if (demo) {
        ref.read(fuelProvider.notifier).saveVehicle(
            Vehicle(
                id: current?.id ?? const Uuid().v4(),
                nickname: _nickname.text.trim(),
                registrationNumber: _registration.text.trim().toUpperCase(),
                vehicleType: _type.text.trim(),
                fuelType: _fuelType,
                make: _optional(_make),
                model: _optional(_model),
                modelYear: widget.replace ? null : current?.modelYear),
            creating: current == null);
      } else {
        final repo = ref.read(vehicleRepositoryProvider);
        if (current == null) {
          await repo.createVehicle(
              nickname: _nickname.text,
              registrationNumber: _registration.text,
              vehicleType: _type.text,
              fuelType: fuel,
              make: _optional(_make),
              model: _optional(_model));
        } else {
          await repo.updateVehicle(current.id,
              nickname: _nickname.text,
              registrationNumber: _registration.text,
              vehicleType: _type.text,
              fuelType: fuel,
              make: _optional(_make),
              model: _optional(_model),
              modelYear: widget.replace ? null : current.modelYear);
        }
        ref.invalidate(vehiclesProvider);
      }
      if (mounted) Navigator.pop(context);
    } on VehicleSaveFailure catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error =
              'Could not confirm the save. Check Vehicle Profile before trying again.';
        });
      }
    }
  }

  Widget _field(TextEditingController controller, String label,
          {int max = 100, bool required = false}) =>
      TextFormField(
          controller: controller,
          enabled: !_saving,
          maxLength: max,
          decoration: InputDecoration(labelText: label, counterText: ''),
          validator: (value) =>
              required && (value == null || value.trim().isEmpty)
                  ? 'Required'
                  : null);
  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(_original == null
              ? 'Add Vehicle'
              : widget.replace
                  ? 'Replace Vehicle'
                  : 'Edit Vehicle'),
          content: SingleChildScrollView(
              child: Form(
                  key: _form,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (_original != null)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                              'Current Vehicle: ${_original!.nickname}\n${_original!.registrationNumber}')),
                    if (widget.replace)
                      const Text(
                          'Save the replacement as your single current vehicle. Previous fuel records stay in your history.'),
                    _field(_nickname, 'Nickname', required: true),
                    _field(_registration, 'Registration number',
                        max: 32, required: true),
                    _field(_type, 'Vehicle type', max: 32, required: true),
                    _field(_make, 'Make (optional)'),
                    _field(_model, 'Model (optional)'),
                    DropdownButtonFormField<FuelType>(
                        initialValue: _fuelType,
                        decoration:
                            const InputDecoration(labelText: 'Fuel type'),
                        items: FuelType.values
                            .map((type) => DropdownMenuItem(
                                value: type, child: Text(type.label)))
                            .toList(),
                        onChanged: _saving
                            ? null
                            : (type) => setState(() => _fuelType = type!)),
                    if (_error != null)
                      Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                  ]))),
          actions: [
            TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: const Text('CANCEL')),
            FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'SAVING…' : 'SAVE'))
          ]);
}

class CurrentVehicleCard extends ConsumerWidget {
  const CurrentVehicleCard(
      {super.key, this.compact = false, this.editable = true});
  final bool compact, editable;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vehicle = ref.watch(currentVehicleProvider);
    final real = ref.watch(backendModeProvider) != BackendMode.demo;
    final loading = real && ref.watch(vehiclesProvider).isLoading;
    final error = real && ref.watch(vehiclesProvider).hasError;
    if (loading) return const Text('Loading current vehicle…');
    if (error) {
      return TextButton(
          onPressed: () => ref.invalidate(vehiclesProvider),
          child: const Text('Unable to load vehicle. Retry'));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(vehicle == null ? 'Add Vehicle' : 'Vehicle Profile',
          style: Theme.of(context).textTheme.titleLarge),
      SizedBox(height: compact ? 6 : 12),
      if (vehicle != null) ...[
        Text(
            [vehicle.make, vehicle.model]
                    .whereType<String>()
                    .where((v) => v.isNotEmpty)
                    .join(' ')
                    .isEmpty
                ? vehicle.nickname
                : [vehicle.make, vehicle.model].whereType<String>().join(' '),
            style: Theme.of(context).textTheme.titleMedium),
        Text(compact
            ? '${vehicle.registrationNumber} · ${vehicle.fuelType.label}'
            : '${vehicle.registrationNumber}\n${vehicle.fuelType.label} · ${vehicle.vehicleType}'),
      ] else
        const Text('Add your vehicle before making a fuel payment.'),
      Wrap(spacing: 12, children: [
        TextButton(
            onPressed: !editable
                ? null
                : () => showDialog<void>(
                    context: context, builder: (_) => const VehicleEditor()),
            child: Text(vehicle == null ? 'ADD VEHICLE' : 'EDIT VEHICLE')),
        if (vehicle != null && !compact)
          TextButton(
              onPressed: !editable
                  ? null
                  : () => showDialog<void>(
                      context: context,
                      builder: (_) => const VehicleEditor(replace: true)),
              child: const Text('REPLACE VEHICLE')),
      ])
    ]);
  }
}
