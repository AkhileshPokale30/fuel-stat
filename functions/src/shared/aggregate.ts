import { DocumentData } from "firebase-admin/firestore";
import { completedMonths } from "../passport/policy";
import { nonnegativeInteger, ServiceError } from "./errors";

export function accountState(data: DocumentData | undefined, uid: string) {
  if (!data || data.userId !== uid) throw new ServiceError("RECONCILIATION_REQUIRED");
  return {
    availablePoints: nonnegativeInteger(data.availablePoints),
    lifetimePoints: nonnegativeInteger(data.lifetimePoints),
  };
}
export function progressState(data: DocumentData | undefined, uid: string, year: number, month: number) {
  if (data && (data.userId !== uid || data.year !== year || data.month !== month))
    throw new ServiceError("RECONCILIATION_REQUIRED");
  if (data && data.policyVersion !== 2) throw new ServiceError("RECONCILIATION_REQUIRED");
  return {
    fuelSpendPaise: data ? nonnegativeInteger(data.fuelSpendPaise) : 0,
    fuelQuantityMl: data ? nonnegativeInteger(data.fuelQuantityMl) : 0,
    verifiedRefills: data ? nonnegativeInteger(data.verifiedRefills) : 0,
    verifiedPartnerRefills: data ? nonnegativeInteger(data.verifiedPartnerRefills) : 0,
  };
}
export function passportMonths(data: DocumentData | undefined, uid: string, year: number): number[] {
  if (!data) return [];
  if (data.policyVersion !== 2 || data.userId !== uid || data.year !== year) throw new ServiceError("RECONCILIATION_REQUIRED");
  return completedMonths(data.completedMonths);
}
