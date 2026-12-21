import { createHash } from "node:crypto";
import { FieldValue, Firestore } from "firebase-admin/firestore";
import { accountState } from "../shared/aggregate";
import { checkedAdd, documentId, ServiceError } from "../shared/errors";

export function redemptionId(uid: string, requestId: string): string {
  return createHash("sha256").update(JSON.stringify([uid,requestId])).digest("hex");
}

/** UID is supplied ONLY by the authenticated callable adapter, not request data. */
export async function redeemReward(db: Firestore, uid: string, rewardId: string, requestId: string) {
  documentId(uid); documentId(rewardId);
  if (!/^[A-Za-z0-9_-]{16,128}$/.test(requestId)) throw new ServiceError("INVALID_REQUEST");
  const id = redemptionId(uid,requestId);
  const redemptionRef = db.doc("redemptions/" + id);
  const ledgerRef = db.doc("reward_ledger/rewardRedeem_" + id);
  const accountRef = db.doc("reward_accounts/" + uid);
  const rewardRef = db.doc("rewards/" + rewardId);
  return db.runTransaction(async (tx) => {
    const [existingDoc,ledgerDoc,accountDoc,rewardDoc] =
      await tx.getAll(redemptionRef,ledgerRef,accountRef,rewardRef);
    const existing = existingDoc.data();
    if (existing) {
      if (existing.userId !== uid || existing.rewardId !== rewardId)
        throw new ServiceError("REQUEST_CONFLICT");
      const debit = ledgerDoc.data();
      if (!debit || debit.userId !== uid || debit.redemptionId !== id ||
          debit.type !== "rewardRedeem" || debit.points !== -existing.pointsSpent)
        throw new ServiceError("RECONCILIATION_REQUIRED");
      return {redemptionId:id,status:existing.status,alreadyProcessed:true};
    }
    if (ledgerDoc.exists) throw new ServiceError("RECONCILIATION_REQUIRED");
    const reward = rewardDoc.data();
    if (!reward || reward.id !== rewardId) throw new ServiceError("NOT_FOUND");
    if (reward.active !== true) throw new ServiceError("INACTIVE_REWARD");
    if (!Number.isSafeInteger(reward.pointsCost) || reward.pointsCost <= 0)
      throw new ServiceError("RECONCILIATION_REQUIRED");
    const account = accountState(accountDoc.data(),uid);
    if (account.availablePoints < reward.pointsCost) throw new ServiceError("INSUFFICIENT_POINTS");
    const timestamp = FieldValue.serverTimestamp();
    tx.update(accountRef,{availablePoints:checkedAdd(account.availablePoints,-reward.pointsCost),updatedAt:timestamp});
    tx.create(ledgerRef,{
      id:ledgerRef.id,userId:uid,transactionId:null,redemptionId:id,type:"rewardRedeem",
      points:-reward.pointsCost,reason:"Reward redemption request",createdAt:timestamp,
    });
    tx.create(redemptionRef,{
      id,userId:uid,rewardId,pointsSpent:reward.pointsCost,status:"pending",
      createdAt:timestamp,redeemedAt:null,
    });
    // Debit/reservation is complete; voucher/partner fulfilment is NOT implemented.
    return {redemptionId:id,status:"pending",alreadyProcessed:false};
  });
}
