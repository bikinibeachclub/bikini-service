# VIP Beds, Party Beds and Bikini Experience — testing release

Management → **Beds & packages** configures dated bed offers and packages. All ticket and bed sales stay **OFF**. Initial templates start blank. Management has since supplied the $250 Ultimate, $175 Bikini Experience and $95 Party Bed drafts; the customer-shaped TEST flow and individual admission QRs are described in [CUSTOMER_BOOKING.md](CUSTOMER_BOOKING.md).

## Management workflow

1. Open **Manage beds & packages** with an active owner or manager login.
2. Select VIP Bed, Party Bed, Bikini Experience · VIP, Bikini Experience · Party, or create another VIP/Party package.
3. Enter the final price **per whole bed/package per booking**, maximum guests, included admissions (zero if none), bilingual inclusions and terms. Choose regular weekdays and enable the offer for internal testing. An enabled offer still cannot be purchased publicly.
4. In **Event prices**, choose an offer and Panama visit date, then set the event price/name or close the offer on that date. An empty event price inherits its regular price. An explicitly open event date permits a date outside regular weekdays. Packages with no regular weekdays are event-only.
5. In **Availability**, set optional capacity overrides and availability for the 13 existing beds. Block or unblock an individual bed on a date. These controls belong to sales testing and do not disable operational service beds.
6. In **Test reservation**, choose the offer, date, bed and guest count. Check the server quote, then reserve in TEST only. No payment is taken. In **Test bookings**, cancel a reservation to release its bed/date for another test; history is retained.

The six operational VIP beds include Playa. Online package testing uses only Camas 1–5, shared between both VIP packages, with first-come on-site assignment and no specific bed promised. Cama 6 Playa remains operational but is excluded from package inventory. The seven existing Party beds retain their original identities. No bed, menu, staff or service-session record is recreated.

## Availability and retry behavior

The server checks offer status, bed type, guest/admission limits, weekday/event availability, prices, date blocks, existing test bookings and active real VIP service sessions. Two packages cannot reserve the same test bed/date. A preview is not a hold; availability and quote versions are checked again when saving.

Each test reservation has a stable request UUID. If the connection drops after saving, **Recover pending test** retrieves that same request rather than creating another booking. A cancelled request stays cancelled. Cancelling preserves the saved price/package snapshot and audit history. Pending references are scoped to the management actor; expired or switched sessions cannot save.

The original management Test reservation tab does not issue QRs. Use **Customer booking & test admissions** for package reservations with one TEST QR per included guest and coordinated cancellation. Both flows reserve only shared test inventory, open no VIP service sessions and charge nothing. Live inventory holds, payment-confirmed bookings, paid customer delivery and refunds remain pending. Existing operational VIP workflows stay unchanged.

## Database and access

`bed_sales_setup.sql` is an additive migration, applied as `bikini_bed_sales_management_test_bookings`. Its five tables have RLS enabled and no direct grants to anonymous or authenticated clients. Management RPCs check the current active owner/manager role from `staff_profiles` on every call; anonymous execution is revoked. SECURITY DEFINER functions use an empty search path and qualified objects. The Supabase advisories for intentionally protected RLS tables without client policies and authenticated SECURITY DEFINER RPCs were reviewed against these grants and guards.

Prices use integer cents. Version checks prevent silently overwriting another manager's edits. A partial unique bed/date index and row locks prevent duplicate test reservations. Test reserve/cancel writes an audit entry in the same transaction. The new RPCs always return sales disabled, and no public purchase RPC exists.

## Validation

`npm test` includes all ten regression suites, including existing management/menu/map and Day Pass checks. The new database suite executes the actual migration in PGlite and covers role restrictions, blank templates, event rates, guest limits, closures, existing-session checks, quote versions, duplicate protection, idempotency, cancellation and access grants. The UI suite executes the actual app script and covers navigation, unsaved bed edits, cents prices, event rates, escaped text, disabled payments, retry recovery and session cleanup.

A hosted transaction also exercised save-offer → quote → test reserve → retry → cancel, then rolled back all smoke data. Draft offers remain disabled for ordinary management quotes, all 13 operational beds remain, and smoke data is rolled back. Customer-shaped testing explicitly permits configured draft simulation without enabling sales. Real card/Yappy payments and physical guest-entry tests are outside this release's completed checks.

`bed-sales-ui.js` is the readable source embedded identically into both HTML entry points; the UI test checks that they remain synchronized.
