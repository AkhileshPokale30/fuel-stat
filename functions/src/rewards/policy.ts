import { ServiceError } from "../shared/errors";

export const PAISE_PER_POINT = 1000;
export const MONTHLY_TARGET_ML = 30000;
export const MONTHLY_SPEND_TARGET_PAISE = 300000;
export const TIER_MULTIPLIERS = { bronze: 10000, silver: 11000, gold: 12500, platinum: 15000 } as const;
export type Tier = "bronze" | "silver" | "gold" | "platinum";

/** Authoritative server reward calculation; integer division only. */
export function fuelPoints(amountPaise: number, multiplierBasisPoints = 10000): number {
  if (!Number.isSafeInteger(amountPaise) || amountPaise <= 0) {
    throw new ServiceError("INVALID_REQUEST");
  }
  if (![10000,11000,12500,15000].includes(multiplierBasisPoints)) throw new ServiceError("INVALID_REQUEST");
  return Number((BigInt(amountPaise) / BigInt(PAISE_PER_POINT)) * BigInt(multiplierBasisPoints) / 10000n);
}
export function tierFor(stamps: number): Tier {
  return stamps >= 12 ? "platinum" : stamps >= 6 ? "gold" :
    stamps >= 3 ? "silver" : "bronze";
}
export function missionFlags(
  quantityMl: number, verifiedRefills: number, verifiedPartnerRefills: number, fuelSpendPaise: number,
) {
  const firstRefillCompleted = verifiedPartnerRefills >= 1;
  const secondRefillCompleted = verifiedPartnerRefills >= 2;
  const verifiedRefillCompleted = verifiedRefills >= 1;
  const spendTargetCompleted = fuelSpendPaise >= MONTHLY_SPEND_TARGET_PAISE;
  const litresTargetCompleted = quantityMl >= MONTHLY_TARGET_ML;
  return {
    firstRefillCompleted, secondRefillCompleted, verifiedRefillCompleted,
    litresTargetCompleted, spendTargetCompleted,
    missionCompleted: firstRefillCompleted && secondRefillCompleted &&
      spendTargetCompleted && litresTargetCompleted,
  };
}
