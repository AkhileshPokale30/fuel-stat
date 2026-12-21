import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { logger } from "firebase-functions";
import { defineBoolean, defineString } from "firebase-functions/params";
import { setGlobalOptions } from "firebase-functions/v2";
import { onDocumentCreated } from "firebase-functions/v2/firestore";
import { CallableRequest, onCall } from "firebase-functions/v2/https";
import { processFuelTransaction } from "./fuel/processor";
import { reverseFuelTransaction as reverse } from "./fuel/reversal";
import { selectVerifier } from "./fuel/verification";
import { redeemReward as redeem } from "./rewards/redemption";
import { authenticatedUid, safeCallableError, strictInput } from "./shared/callable";
import { documentId, ServiceError } from "./shared/errors";

initializeApp(); // Firebase-managed credentials; no service-account file.
const db = getFirestore();
const region = defineString("FUNCTIONS_REGION",{default:"asia-south1"});
const development = defineBoolean("DEVELOPMENT_VERIFICATION_ENABLED",{default:false});
const developmentProjects = defineString("DEVELOPMENT_VERIFICATION_PROJECT_IDS",{default:""});
// Enable after the Android App Check provider is configured, not as an auth substitute.
const requireAppCheck = defineBoolean("REQUIRE_APP_CHECK",{default:false});
setGlobalOptions({region,maxInstances:10});

function callableUid(request: CallableRequest): string {
  const uid = authenticatedUid(request);
  // Evaluate the parameter at runtime (the SDK eagerly evaluates config expressions).
  if (requireAppCheck.value() && !request.app) throw new ServiceError("FORBIDDEN");
  return uid;
}

export const processPendingFuelTransaction = onDocumentCreated(
  {document:"fuel_transactions/{transactionId}",retry:true},
  async (event) => {
    const transactionId = event.params.transactionId;
    const projectId = process.env.GCLOUD_PROJECT ?? "";
    const verifier = selectVerifier(process.env.FUNCTIONS_EMULATOR === "true",
      development.value(),projectId,developmentProjects.value());
    try {
      const result = await processFuelTransaction(db,transactionId,verifier);
      logger.info("fuel_processing",{function:"processPendingFuelTransaction",eventId:event.id,transactionId,...result});
    } catch (error) {
      // Permanent invalid/corrupt state requires operator reconciliation, not an endless retry.
      if (error instanceof ServiceError) {
        logger.error("fuel_processing_review",{function:"processPendingFuelTransaction",transactionId,result:error.code});
        return;
      }
      logger.error("fuel_processing_retry",{function:"processPendingFuelTransaction",transactionId,result:"transient_failure"});
      throw error;
    }
  },
);

export const redeemReward = onCall(async (request) => {
  let userId: string | undefined;
  try {
    userId = callableUid(request);
    const input = strictInput(request.data,["rewardId","requestId"]);
    const rewardId = documentId(input.rewardId);
    if (typeof input.requestId !== "string") throw new ServiceError("INVALID_REQUEST");
    const result = await redeem(db,userId,rewardId,input.requestId);
    logger.info("redemption",{function:"redeemReward",userId,...result});
    return result;
  } catch (error) {
    const safe = safeCallableError(error);
    logger.warn("redemption_failed",{function:"redeemReward",userId,result:safe.code});
    throw safe;
  }
});

export const reverseFuelTransaction = onCall(async (request) => {
  let operatorId: string | undefined;
  let transactionId: string | undefined;
  try {
    operatorId = callableUid(request);
    if (request.auth?.token.fuelVerifier !== true) throw new ServiceError("FORBIDDEN");
    transactionId = documentId(strictInput(request.data,["transactionId"]).transactionId);
    const result = await reverse(db,transactionId);
    logger.info("fuel_reversal",{function:"reverseFuelTransaction",operatorId,transactionId,...result});
    return result;
  } catch (error) {
    const safe = safeCallableError(error);
    logger.warn("fuel_reversal_failed",{function:"reverseFuelTransaction",operatorId,transactionId,result:safe.code});
    throw safe;
  }
});
