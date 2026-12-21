import { FieldValue, Firestore, Timestamp } from "firebase-admin/firestore";
import { passportId, programMonth, progressId, updatePassportMonths } from "../passport/policy";
import { missionFlags, tierFor } from "../rewards/policy";
import { accountState, passportMonths, progressState } from "../shared/aggregate";
import { checkedAdd, documentId, ServiceError } from "../shared/errors";
import { requireContribution } from "./verification";

/** Compensation only: immutable negative ledger, no deletes or negative balance.
 * If credited points have been spent, block until trusted reconciliation. */
export async function reverseFuelTransaction(
  db: Firestore, transactionId: string, now = Timestamp.now(),
) {
  documentId(transactionId);
  const fuelRef = db.doc("fuel_transactions/" + transactionId);
  const earnRef = db.doc("reward_ledger/fuelEarn_" + transactionId);
  const reversalRef = db.doc("reward_ledger/fuelReverse_" + transactionId);
  return db.runTransaction(async (tx) => {
    const fuelDoc = await tx.get(fuelRef);
    if (!fuelDoc.exists) throw new ServiceError("NOT_FOUND");
    const data = fuelDoc.data()!;
    if (data.status === "reversed") return {result:"already_reversed",userId:data.userId};
    if (data.status !== "verified" || ![1,2].includes(data.processorVersion)) throw new ServiceError("INVALID_STATE");
    const fuel = requireContribution(data);
    documentId(fuel.userId);
    const uid = fuel.userId;
    const currentYear = programMonth(now,now).year;
    const accountRef = db.doc("reward_accounts/" + uid);
    const progressRef = db.doc("monthly_progress/" + progressId(uid,fuel.year,fuel.month));
    const passportRef = db.doc("passports/" + passportId(uid,fuel.year));
    const currentPassportRef = db.doc("passports/" + passportId(uid,currentYear));
    const [earnDoc,reversalDoc,accountDoc,progressDoc,passportDoc,currentPassportDoc] =
      await tx.getAll(earnRef,reversalRef,accountRef,progressRef,passportRef,currentPassportRef);
    const earn = earnDoc.data();
    if (!earn || earn.type !== "fuelEarn" || earn.userId !== uid ||
        earn.transactionId !== transactionId || earn.points !== fuel.points ||
        data.pointsEarned !== fuel.points || reversalDoc.exists ||
        !progressDoc.exists || !passportDoc.exists) throw new ServiceError("RECONCILIATION_REQUIRED");
    const account = accountState(accountDoc.data(),uid);
    if (account.availablePoints < fuel.points) throw new ServiceError("RECONCILIATION_REQUIRED");
    const oldProgress = progressState(progressDoc.data(),uid,fuel.year,fuel.month);
    const totals = {
      fuelSpendPaise:checkedAdd(oldProgress.fuelSpendPaise,-fuel.amountPaise),
      fuelQuantityMl:checkedAdd(oldProgress.fuelQuantityMl,-fuel.quantityMl),
      verifiedRefills:checkedAdd(oldProgress.verifiedRefills,-1),
      verifiedPartnerRefills:checkedAdd(oldProgress.verifiedPartnerRefills,-1),
    };
    const flags = missionFlags(totals.fuelQuantityMl,totals.verifiedRefills,totals.verifiedPartnerRefills,totals.fuelSpendPaise);
    const passport = updatePassportMonths(
      passportMonths(passportDoc.data(),uid,fuel.year),fuel.month,flags.missionCompleted,
    );
    const membershipStamps = fuel.year === currentYear ? passport.totalStamps :
      passportMonths(currentPassportDoc.data(),uid,currentYear).length;
    const timestamp = FieldValue.serverTimestamp();
    tx.create(reversalRef,{
      id:reversalRef.id,userId:uid,transactionId,redemptionId:null,type:"reversal",
      points:-fuel.points,reason:"Reversed partner fuel refill",createdAt:timestamp,
    });
    tx.update(accountRef,{
      availablePoints:checkedAdd(account.availablePoints,-fuel.points),
      lifetimePoints:checkedAdd(account.lifetimePoints,-fuel.points),
      currentTier:tierFor(membershipStamps),stampsCompleted:membershipStamps,
      tierYear:currentYear,updatedAt:timestamp,
    });
    tx.set(progressRef,{userId:uid,year:fuel.year,month:fuel.month,...totals,...flags,policyVersion:2,
      stampAwarded:flags.missionCompleted,updatedAt:timestamp});
    tx.set(passportRef,{userId:uid,year:fuel.year,...passport,policyVersion:2,updatedAt:timestamp});
    tx.update(fuelRef,{status:"reversed",reversedAt:timestamp,processedAt:timestamp});
    return {result:"reversed",userId:uid,points:-fuel.points};
  });
}
