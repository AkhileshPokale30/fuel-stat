import { Timestamp } from "firebase-admin/firestore";
import { ServiceError } from "../shared/errors";

export function programMonth(createdAt: unknown, now: Timestamp) {
  if (!(createdAt instanceof Timestamp) ||
      createdAt.toMillis() <= 0 || createdAt.toMillis() > now.toMillis() + 60000) {
    throw new ServiceError("INVALID_REQUEST");
  }
  const date = new Date(createdAt.toMillis() + 330 * 60000);
  return { year: date.getUTCFullYear(), month: date.getUTCMonth() + 1 };
}
export function progressId(uid: string, year: number, month: number): string {
  return `${uid}_${year}_${String(month).padStart(2, "0")}`;
}
export function passportId(uid: string, year: number): string {
  return `${uid}_${year}`;
}
export function completedMonths(value: unknown): number[] {
  if (!Array.isArray(value) || value.some((month) =>
    !Number.isInteger(month) || month < 1 || month > 12)) {
    throw new ServiceError("RECONCILIATION_REQUIRED");
  }
  return [...new Set<number>(value)].sort((a,b) => a-b);
}
export function updatePassportMonths(
  existing: number[], month: number, missionCompleted: boolean,
) {
  const months = new Set(completedMonths(existing));
  if (missionCompleted) months.add(month);
  else months.delete(month);
  const result = [...months].sort((a,b) => a-b);
  return { completedMonths: result, totalStamps: result.length,
    annualRewardUnlocked: result.length === 12 };
}
