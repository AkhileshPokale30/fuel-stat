export type ErrorCode =
  | "INVALID_REQUEST" | "UNAUTHENTICATED" | "FORBIDDEN"
  | "NOT_FOUND" | "INACTIVE_REWARD" | "INSUFFICIENT_POINTS"
  | "REQUEST_CONFLICT" | "INVALID_STATE" | "RECONCILIATION_REQUIRED";

/** Machine-readable codes only; do not return raw SDK/anti-fraud exceptions. */
export class ServiceError extends Error {
  constructor(readonly code: ErrorCode) { super(code); }
}

export function documentId(value: unknown): string {
  if (typeof value !== "string" || value.length === 0 ||
      value.length > 128 || value.includes("/") || value === "." || value === "..") {
    throw new ServiceError("INVALID_REQUEST");
  }
  return value;
}

export function nonnegativeInteger(value: unknown): number {
  if (!Number.isSafeInteger(value) || (value as number) < 0) {
    throw new ServiceError("RECONCILIATION_REQUIRED");
  }
  return value as number;
}

export function checkedAdd(value: number, delta: number): number {
  const result = BigInt(nonnegativeInteger(value)) + BigInt(delta);
  if (result < 0n || result > BigInt(Number.MAX_SAFE_INTEGER)) {
    throw new ServiceError("RECONCILIATION_REQUIRED");
  }
  return Number(result);
}
