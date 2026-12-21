import { CallableRequest, HttpsError, FunctionsErrorCode } from "firebase-functions/v2/https";
import { ServiceError, documentId } from "./errors";

export function authenticatedUid(request: CallableRequest): string {
  if (!request.auth) throw new ServiceError("UNAUTHENTICATED");
  return documentId(request.auth.uid);
}
export function strictInput(data: unknown, keys: string[]): Record<string, unknown> {
  if (!data || typeof data !== "object" || Array.isArray(data) ||
      Object.keys(data).length !== keys.length || keys.some((key) => !(key in data)))
    throw new ServiceError("INVALID_REQUEST");
  return data as Record<string,unknown>;
}
export function safeCallableError(error: unknown): HttpsError {
  if (!(error instanceof ServiceError)) return new HttpsError("internal","Request could not be completed. Retry with the same request ID.");
  const codes: Record<string,FunctionsErrorCode> = {
    UNAUTHENTICATED:"unauthenticated",FORBIDDEN:"permission-denied",INVALID_REQUEST:"invalid-argument",
    NOT_FOUND:"not-found",INACTIVE_REWARD:"failed-precondition",INSUFFICIENT_POINTS:"failed-precondition",
    REQUEST_CONFLICT:"already-exists",INVALID_STATE:"failed-precondition",RECONCILIATION_REQUIRED:"failed-precondition",
  };
  const messages: Record<string,string> = {
    UNAUTHENTICATED:"Sign in to continue.", FORBIDDEN:"This operation is not permitted.",
    INVALID_REQUEST:"Invalid request.", NOT_FOUND:"Requested item is unavailable.",
    INACTIVE_REWARD:"This reward is unavailable.", INSUFFICIENT_POINTS:"Not enough points for this reward.",
    REQUEST_CONFLICT:"This request ID has already been used for another reward.",
    INVALID_STATE:"This transaction cannot be reversed.",
    RECONCILIATION_REQUIRED:"This operation requires trusted support review.",
  };
  return new HttpsError(codes[error.code],messages[error.code],{code:error.code});
}
