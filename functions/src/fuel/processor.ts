import { FieldValue, Firestore, Timestamp } from "firebase-admin/firestore";
import { passportId, programMonth, progressId, updatePassportMonths } from "../passport/policy";
import { fuelPoints, missionFlags, tierFor, TIER_MULTIPLIERS } from "../rewards/policy";
import { accountState, passportMonths, progressState } from "../shared/aggregate";
import { checkedAdd, documentId, ServiceError } from "../shared/errors";
import { PurchaseVerifier, RejectionCode, submissionIdentity, validateFuel } from "./verification";

export type ProcessingResult = {
  result: "verified" | "rejected" | "already_processed" | "not_found" | "deferred";
  userId?: string; reason?: RejectionCode; points?: number;
};

/** One atomic engine, invoked only by the document-create function in runtime.
 * Reads the latest document (event snapshots may be stale or delivered twice). */
export async function processFuelTransaction(
  db: Firestore, transactionId: string, verifier: PurchaseVerifier, now = Timestamp.now(),
): Promise<ProcessingResult> {
  documentId(transactionId);
  const fuelRef = db.collection("fuel_transactions").doc(transactionId);
  const ledgerRef = db.collection("reward_ledger").doc("fuelEarn_" + transactionId);
  return db.runTransaction(async (tx) => {
    const fuelDoc = await tx.get(fuelRef);
    if (!fuelDoc.exists) return {result:"not_found"};
    const data = fuelDoc.data()!;
    const uid = typeof data.userId === "string" ? data.userId : undefined;
    if (data.status !== "pending") {
      if (["verified","rejected","reversed"].includes(data.status))
        return {result:"already_processed",userId:uid};
      throw new ServiceError("INVALID_STATE");
    }
    const reject = (reason: RejectionCode): ProcessingResult => {
      tx.update(fuelRef, {status:"rejected",pointsEarned:0,
        processedAt:FieldValue.serverTimestamp(),rejectionCode:reason});
      return {result:"rejected",userId:uid,reason};
    };
    const identity = submissionIdentity(transactionId,data);
    if (!identity) return reject("INVALID_TRANSACTION");
    const {userId,vehicleId,stationId} = identity;
    const [user,vehicle,station] = await tx.getAll(
      db.doc("users/" + userId),db.doc(`users/${userId}/vehicles/${vehicleId}`),
      db.doc("stations/" + stationId),
    );
    const validation = validateFuel(transactionId,data,user.data(),vehicle.data(),station.data(),now);
    if (!validation.accepted) return reject(validation.reason);
    const fuel = validation.fuel;
    const method = verifier.decide(fuel);
    if (method === "deferred") return {result:"deferred",userId};
    const currentYear = programMonth(now,now).year;
    const accountRef = db.doc("reward_accounts/" + userId);
    const progressRef = db.doc("monthly_progress/" + progressId(userId,fuel.year,fuel.month));
    const passportRef = db.doc("passports/" + passportId(userId,fuel.year));
    const currentPassportRef = db.doc("passports/" + passportId(userId,currentYear));
    const [ledgerDoc,accountDoc,progressDoc,passportDoc,currentPassportDoc] = await tx.getAll(
      ledgerRef,accountRef,progressRef,passportRef,currentPassportRef,
    );
    if (ledgerDoc.exists) throw new ServiceError("RECONCILIATION_REQUIRED");
    const multiplierBasisPoints = TIER_MULTIPLIERS[tierFor(passportMonths(currentPassportDoc.data(),userId,currentYear).length)];
    const points = fuelPoints(fuel.amountPaise,multiplierBasisPoints);
    const account = accountState(accountDoc.data(),userId);
    const oldProgress = progressState(progressDoc.data(),userId,fuel.year,fuel.month);
    const totals = {
      fuelSpendPaise:checkedAdd(oldProgress.fuelSpendPaise,fuel.amountPaise),
      fuelQuantityMl:checkedAdd(oldProgress.fuelQuantityMl,fuel.quantityMl),
      verifiedRefills:checkedAdd(oldProgress.verifiedRefills,1),
      verifiedPartnerRefills:checkedAdd(oldProgress.verifiedPartnerRefills,1),
    };
    const flags = missionFlags(totals.fuelQuantityMl,totals.verifiedRefills,totals.verifiedPartnerRefills,totals.fuelSpendPaise);
    const passport = updatePassportMonths(
      passportMonths(passportDoc.data(),userId,fuel.year),fuel.month,flags.missionCompleted,
    );
    const membershipStamps = fuel.year === currentYear ? passport.totalStamps :
      passportMonths(currentPassportDoc.data(),userId,currentYear).length;
    const timestamp = FieldValue.serverTimestamp();
    tx.create(ledgerRef,{
      id:ledgerRef.id,userId,transactionId,redemptionId:null,type:"fuelEarn",points,
      reason:"Verified partner fuel refill",createdAt:timestamp,
      verificationMethod:method,
    });
    tx.update(accountRef,{
      availablePoints:checkedAdd(account.availablePoints,points),
      lifetimePoints:checkedAdd(account.lifetimePoints,points),
      currentTier:tierFor(membershipStamps),stampsCompleted:membershipStamps,
      tierYear:currentYear,updatedAt:timestamp,
    });
    tx.set(progressRef,{
      userId,year:fuel.year,month:fuel.month,...totals,...flags,policyVersion:2,
      stampAwarded:flags.missionCompleted,updatedAt:timestamp,
    });
    tx.set(passportRef,{userId,year:fuel.year,...passport,policyVersion:2,updatedAt:timestamp});
    tx.update(fuelRef,{
      status:"verified",pointsEarned:points,verifiedAt:timestamp,processedAt:timestamp,
      verificationMethod:method,processorVersion:2,
      rewardContribution:{...fuel,points,multiplierBasisPoints,policyVersion:2},
    });
    return {result:"verified",userId,points};
  });
}
