import { Timestamp } from "firebase-admin/firestore";
import { documentId, ServiceError } from "../shared/errors";
import { programMonth } from "../passport/policy";
import { fuelPoints } from "../rewards/policy";

type Data = Record<string, unknown>;
export type RejectionCode = "INVALID_USER" | "INVALID_VEHICLE" | "INVALID_STATION" |
  "NOT_PARTNER" | "UNSUPPORTED_FUEL" | "INVALID_AMOUNT" | "INVALID_QUANTITY" |
  "PRICE_MISMATCH" | "INVALID_TIMESTAMP" | "INVALID_TRANSACTION";
export interface ValidatedFuel {
  userId: string; vehicleId: string; stationId: string;
  fuelType: "petrol" | "diesel"; amountPaise: number; quantityMl: number;
  pricePerLitrePaise: number; isPartner: true; year: number; month: number;
}
export type Validation = { accepted: true; fuel: ValidatedFuel } |
  { accepted: false; reason: RejectionCode };

export function submissionIdentity(id: string, data: Data):
  { userId: string; vehicleId: string; stationId: string } | null {
  try {
    if (data.id !== id || data.pointsEarned !== 0 || data.verifiedAt !== null ||
        data.rewardContribution !== undefined || data.verificationMethod !== undefined) return null;
    return { userId: documentId(data.userId),
      vehicleId: documentId(data.vehicleId), stationId: documentId(data.stationId) };
  } catch { return null; }
}

/** Structural checks use server-owned related documents, never UI balances or
 * mission flags. This is NOT proof of a real-world fuel purchase. */
export function validateFuel(
  id: string, data: Data, user: Data | undefined, vehicle: Data | undefined,
  station: Data | undefined, now: Timestamp,
): Validation {
  const identity = submissionIdentity(id, data);
  const reject = (reason: RejectionCode): Validation => ({accepted:false,reason});
  if (!identity) return reject("INVALID_TRANSACTION");
  if (!user || user.id !== identity.userId) return reject("INVALID_USER");
  if (!vehicle || vehicle.id !== identity.vehicleId || vehicle.userId !== identity.userId)
    return reject("INVALID_VEHICLE");
  if (!station || station.id !== identity.stationId || station.active !== true)
    return reject("INVALID_STATION");
  if (station.isPartner !== true) return reject("NOT_PARTNER");
  if (data.fuelType !== "petrol" && data.fuelType !== "diesel") return reject("UNSUPPORTED_FUEL");
  if (data.fuelType !== vehicle.fuelType ||
      station.supportedFuelTypes !== undefined &&
      (!Array.isArray(station.supportedFuelTypes) || !station.supportedFuelTypes.includes(data.fuelType)))
    return reject("UNSUPPORTED_FUEL");
  const positive = (n: unknown, max: number): n is number =>
    Number.isSafeInteger(n) && (n as number) > 0 && (n as number) <= max;
  if (!positive(data.amountPaise, 1000000) || data.amountPaise < 10000) return reject("INVALID_AMOUNT");
  if (!positive(data.quantityMl, 200000)) return reject("INVALID_QUANTITY");
  const cataloguePrice = data.fuelType === "petrol" ? station.petrolPricePaise : station.dieselPricePaise;
  if (!positive(cataloguePrice,100000)) return reject("UNSUPPORTED_FUEL");
  if (!positive(data.pricePerLitrePaise,100000) || data.pricePerLitrePaise !== cataloguePrice)
    return reject("PRICE_MISMATCH");
  const difference = BigInt(data.amountPaise) * 1000n -
    BigInt(data.quantityMl) * BigInt(cataloguePrice);
  // At most 1 ml of rounding error, using integer cross multiplication.
  if (difference > BigInt(cataloguePrice) || difference < -BigInt(cataloguePrice))
    return reject("INVALID_QUANTITY");
  let calendar;
  try { calendar = programMonth(data.createdAt, now); }
  catch { return reject("INVALID_TIMESTAMP"); }
  return {accepted:true,fuel:{
    ...identity, ...calendar, fuelType:data.fuelType,
    amountPaise:data.amountPaise,quantityMl:data.quantityMl,
    pricePerLitrePaise:cataloguePrice,isPartner:true,
  }};
}

export type VerificationDecision = "development_structural" | "deferred";
export interface PurchaseVerifier {
  decide(fuel: ValidatedFuel): VerificationDecision;
}
export class DevelopmentPurchaseVerifier implements PurchaseVerifier {
  decide(_fuel: ValidatedFuel): VerificationDecision { return "development_structural"; }
}
export class ProductionPurchaseVerifier implements PurchaseVerifier {
  decide(_fuel: ValidatedFuel): VerificationDecision { return "deferred"; }
}
export function selectVerifier(
  emulator: boolean, enabled: boolean, projectId: string, allowedProjects: string,
): PurchaseVerifier {
  if (emulator && projectId.startsWith("demo-") ||
      enabled && allowedProjects.split(",").map((id) => id.trim()).includes(projectId)) {
    return new DevelopmentPurchaseVerifier();
  }
  return new ProductionPurchaseVerifier();
}

export function requireContribution(data: Data): ValidatedFuel & {points: number} {
  const c = data.rewardContribution as Data | undefined;
  if (!c || c.userId !== data.userId || c.isPartner !== true ||
      !Number.isSafeInteger(c.points) || (c.points as number) < 0 ||
      !Number.isSafeInteger(c.amountPaise) || (c.amountPaise as number) < 10000 || (c.amountPaise as number) > 1000000 ||
      !Number.isSafeInteger(c.quantityMl) || (c.quantityMl as number) <= 0 || (c.quantityMl as number) > 200000 ||
      !Number.isSafeInteger(c.year) || !Number.isInteger(c.month) ||
      (c.month as number) < 1 || (c.month as number) > 12) {
    throw new ServiceError("RECONCILIATION_REQUIRED");
  }
  if (data.processorVersion === 2 && (c.policyVersion !== 2 ||
      ![10000,11000,12500,15000].includes(c.multiplierBasisPoints as number)))
    throw new ServiceError("RECONCILIATION_REQUIRED");
  // Fail closed if stored provenance no longer matches the immutable original.
  for (const key of ["userId","vehicleId","stationId","fuelType","amountPaise","quantityMl","pricePerLitrePaise"]) {
    if (c[key] !== data[key]) throw new ServiceError("RECONCILIATION_REQUIRED");
  }
  if (fuelPoints(c.amountPaise as number, data.processorVersion === 1 ? 10000 : c.multiplierBasisPoints as number) !== c.points || !(data.createdAt instanceof Timestamp))
    throw new ServiceError("RECONCILIATION_REQUIRED");
  const originalMonth = programMonth(data.createdAt,data.createdAt);
  if (originalMonth.year !== c.year || originalMonth.month !== c.month)
    throw new ServiceError("RECONCILIATION_REQUIRED");
  return c as unknown as ValidatedFuel & {points:number};
}
