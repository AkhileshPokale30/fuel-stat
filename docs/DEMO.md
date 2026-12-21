# Fuel Stat Android demo - October 2026

Use the debug **Continue as Demo User** action. Real sign-in continues to use Supabase Auth; demo data is kept separate and in memory. No payment is taken, no fuel is purchased and no real rewards are issued. Package and applicationId remain stable.

## Walkthrough

1. Home: Gold / 1.25x, 2,450 Fuel Points, 18.4 L / 30 L, two completed objectives, seven stamps. Monthly stats include only verified partner records: 1,930 rupees, 18.4 L, two refills and 241 earned points.
2. Stations -> IndianOil Indiranagar -> VIEW PETROL PUMP -> PAY FOR FUEL. Pay opens with that station and the one Hyundai Creta selected.
3. Keep 1,000 rupees: Petrol, 104.80 rupees/L, estimated 9.54 L, 100 base points, Gold 1.25x, 125 estimated points. PAY starts demo payment, submits a pending transaction, then simulates trusted verification through the repository.
4. REFILL VERIFIED: 125 points; balance 2,575; Tank Meter 27.94 L; spend 2,930 rupees. Spend/litres objectives remain incomplete. Payment success or a pending record alone never changes these values.
5. Fuel Points -> 50 rupee Fuel Cashback -> REDEEM -> CONFIRM REDEMPTION -> DONE. Balance becomes 2,075; the ledger records a -500 debit. Cancel leaves the balance unchanged.
6. Pay -> NEW PAYMENT, set 500 rupees, PAY. Verification adds 62 points and 4.771 L. Balance becomes 2,137; spend 3,430 rupees; tank 32.713 L (visual fill capped at 100%). Four objectives complete, Fuel Stamp Unlocked, passport 8/12. Reprocessing cannot add another stamp/credit.
7. Profile / Fuel Points -> VIEW UPGRADE PATH: Gold, eight stamps, current 1.25x, Platinum at twelve, four further stamps, 1.50x. Upgrades are automatic and free.
8. Profile shows the current vehicle, EDIT VEHICLE, REPLACE VEHICLE. Replacement updates the single ownership record. Empty accounts must ADD VEHICLE before payment; the form returns to Pay.
9. LOG OUT -> Login. Protected Pay/station/passport routes are guarded. Re-entering demo restores the initial data. RESET DEMO PROGRESS also restores the account.

## Rules

Exactly four objectives: first partner payment, second partner payment, 3,000 rupees verified spend (300000 paise), 30 L verified quantity (30000 ml). All four unlock one monthly stamp. There is no automatically invented mission voucher.

Gold estimates and demo credits use integer flooring: floor(amountPaise/1000), then floor(base*12500/10000). The same conceptual payment -> pending transaction -> verification -> points/tank/mission/passport flow is shared with production. Production payment remains unavailable and never returns a demo success.

The calendar remains fixed to October 2026. Seven previous stamps, opening balance and 136 rupees historical savings are explicit demonstration fixtures. Only the partner seed records are verified; the other seed records carry zero points and do not count toward stats or missions. The opening ledger adjustment reconciles the point balance. Real Fuel Points history reads the backend ledger, never these fixtures.

See [full restructuring report](FUEL_STAT_RESTRUCTURE.md) for migration guards, validation, file inventory and production TODO. Current authentication setup is in [SUPABASE_AUTH.md](SUPABASE_AUTH.md).
