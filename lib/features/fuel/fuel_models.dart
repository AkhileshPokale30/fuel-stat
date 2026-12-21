enum FuelType { petrol, diesel }

extension FuelTypeLabel on FuelType {
  String get label => this == FuelType.petrol ? 'Petrol' : 'Diesel';
}

class Vehicle {
  const Vehicle(
      {required this.id,
      required this.nickname,
      required this.registrationNumber,
      required this.vehicleType,
      required this.fuelType,
      this.make,
      this.model,
      this.modelYear});
  final String? make, model;
  final int? modelYear;
  final String id, nickname, registrationNumber, vehicleType;
  final FuelType fuelType;
}

enum StationSource { catalogue, mappls, demo }

/// A published city-wide reference, never a confirmed price for a specific pump.
class CityFuelReference {
  const CityFuelReference(
      {required this.city,
      required this.regionState,
      required this.fuelType,
      required this.price,
      required this.asOf,
      required this.sourceUrl,
      this.sourceName = 'Hindustan Times',
      this.brandKey,
      this.grade});
  final String city, regionState, sourceUrl, sourceName;
  final FuelType fuelType;
  final double price;
  final DateTime asOf;
  // A brand's published city reference must never be reused by another brand.
  final String? brandKey, grade;
}

class FuelStation {
  const FuelStation(
      {required this.id,
      required this.name,
      required this.brand,
      required this.area,
      required this.distanceKm,
      required this.petrolPrice,
      required this.dieselPrice,
      required this.isPartner,
      required this.rating,
      this.source = StationSource.catalogue,
      this.mapplsPin,
      this.openingHours,
      this.city,
      this.regionState,
      this.petrolReference,
      this.dieselReference,
      this.latitude,
      this.longitude});
  final String id, name, brand, area;
  final double distanceKm, petrolPrice, dieselPrice, rating;
  final bool isPartner;
  final StationSource source;
  final String? mapplsPin, openingHours;
  final String? city, regionState;
  final CityFuelReference? petrolReference, dieselReference;
  final double? latitude, longitude;
  bool get hasCoordinates =>
      latitude != null &&
      longitude != null &&
      latitude!.isFinite &&
      longitude!.isFinite &&
      latitude!.abs() <= 90 &&
      longitude!.abs() <= 180 &&
      !(latitude == 0 && longitude == 0);
  double priceFor(FuelType type) =>
      type == FuelType.petrol ? petrolPrice : dieselPrice;
  CityFuelReference? referenceFor(FuelType type) =>
      type == FuelType.petrol ? petrolReference : dieselReference;

  FuelStation withReferences(
          CityFuelReference? petrol, CityFuelReference? diesel) =>
      FuelStation(
          id: id,
          name: name,
          brand: brand,
          area: area,
          distanceKm: distanceKm,
          petrolPrice: petrolPrice,
          dieselPrice: dieselPrice,
          isPartner: isPartner,
          rating: rating,
          source: source,
          mapplsPin: mapplsPin,
          openingHours: openingHours,
          latitude: latitude,
          longitude: longitude,
          city: city,
          regionState: regionState,
          petrolReference: petrol,
          dieselReference: diesel);
}

class FuelTransaction {
  const FuelTransaction(
      {required this.id,
      required this.stationId,
      required this.stationName,
      required this.vehicleId,
      required this.fuelType,
      required this.amount,
      required this.litres,
      required this.pricePerLitre,
      required this.timestamp,
      required this.pointsEarned,
      required this.verified,
      required this.isPartner,
      this.paymentId,
      this.statusLabel,
      this.statusMessage});
  final String id, stationId, stationName, vehicleId;
  final FuelType fuelType;
  final double amount, litres, pricePerLitre;
  final DateTime timestamp;
  final int pointsEarned;
  final bool verified, isPartner;
  final String? paymentId;
  final String? statusLabel;
  final String? statusMessage;
}
