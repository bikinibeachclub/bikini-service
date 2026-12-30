# Bikini Day Pass — draft foundation

Management > Day Pass now provides shared, server-validated configuration and a customer checkout preview. Real ticket sales remain disabled independently of BIKINI SERVICE food ordering.

## Implemented

- Regular final price per person in integer USD cents; unset by default.
- Regular available weekdays, editable by management.
- Date-specific event names, prices and inclusions in Spanish/English.
- Closed-date overrides; an explicitly saved open date can open a non-regular weekday.
- Special price takes precedence; a blank override inherits the regular price.
- Terms and inclusions; no unconfirmed inclusions or admission prices are prefilled.
- Server quote validates the Panama visit date, weekday/date rule and 1–20 guests.
- Settings/date version checks prevent overwriting another manager's edits.
- Owner/manager-only RPCs; no direct anonymous/staff table access; RLS enabled.
- Preview is conspicuously invalid for admission, cannot accept payments and issues no QR.

Prices in this stage are final configured amounts multiplied by quantity. Fiscal allocation and receipts have not been implemented. No inventory is reserved by a preview.

## Next: payments and existing entry app

The existing entry application is the public Site `appgprj_6abfdae18ba881919c1d63768803b8ec` at https://entry.bikinibeachpty.com (version 22 when inspected). The public client lists `/api/control`, `/api/staff/scan` and `/api/security/scan`; that does not establish a paid-ticket issuance contract. Existing scanner, staff access, wristbands, exit and re-entry behavior were not modified.

Before enabling sales:

1. Confirm normal admission price, inclusions, fiscal treatment, visit hours, cancellation/refund policy and date capacity.
2. Add inventory, atomic capacity holds and expiry before starting hosted payment checkout.
3. Connect the approved BAC/Yappy merchant integration using its actual documentation and server-held credentials. Keep Clau's merchant integration separate.
4. Verify provider confirmations server-side, including order reference, captured/settled state, amount and USD currency; deduplicate payment events. A browser success URL never marks an order paid.
5. Connect verified payment confirmations to a production issuer in the entry app. The tested management-only, idempotent test issuer already creates one dated native scanner credential per guest. Production issuance still requires payment verification, capacity reservation and revocation on refunds. Do not let browser fields or return URLs assert payment.
6. Bind the admission to its visit date and existing exit/re-entry rules, deliver customer tickets, and reconcile cancellations/refunds with revocation.
7. Complete payment sandbox, retry, duplicate notification, stock-race, refund and physical scanner tests. Separately approve public ticket sales.

## Source and verification

- `day_pass_setup.sql`: draft-only schema/RPC setup, applied through Supabase migration tooling.
- `day-pass-db.test.cjs`: database authorization, pricing/date rules, concurrency and draft-only gates.
- `day-pass-ui.test.cjs`: management UI, preview, no-payment/no-QR gates and session checks.
- `npm ci && npm test`: full management/map/Day Pass regression checks.

Regular price and inclusions were deliberately left blank. Test data is confined to local fixtures.

## Access review

The Supabase advisor notes RLS tables with no direct policies and authenticated SECURITY DEFINER RPCs. This is intentional here: all direct table privileges are revoked, anonymous RPC execution is revoked, and each management RPC independently checks an active owner/manager from staff_profiles. Denial tests cover anonymous, inactive and ordinary staff access. Functions use an empty search_path. These are privileged management endpoints, not public customer endpoints. See https://supabase.com/docs/guides/database/database-linter?lint=0029_authenticated_security_definer_function_executable for the advisor rationale.

## Dated QR tickets — test stage

Management → Day Pass → Configure & test Day Pass → Test tickets now issues one unique QR per person through the existing entry server at https://entry.bikinibeachpty.com. Each ticket has its visit date, event title and individual ticket reference, with an Open / print ticket link (browser printing supports Save PDF). Labels clearly say TEST / no real admission. No real payment is recorded. Prices and special-date settings remain as configured by management.

The entry system stores native credentials and an atomic issuance batch in its D1 database. Test events are named `TEST · Bikini Day Pass · YYYY-MM-DD`, with isolated occupancy and activity. Test tickets are rejected in real events. Select the matching TEST event in the staff scanner, scan Entry, confirm the wristband, then practice duplicate rejection, verification, exit and re-entry. Admission, confirmation and re-entry are blocked on the wrong Panama date; late exits remain subject to the existing missed-exit review rules. Existing BKT/BKW tickets and staff permissions are preserved.

The issuer validates active owner/manager access on the server via the existing Supabase authorization RPC and Auth service. Native entry management may also issue test batches. It accepts only test requests; public checkout responds `TICKET_SALES_OFF`. Exact-origin CORS allows the existing management app, without sharing entry cookies. A request UUID makes retries idempotent; the management tab retains it during the browser session. Choose New batch only when intentionally creating additional test tickets.

Validation: existing six management/pricing/map/UI suites, the entry app's eight existing regression suites plus the new Day Pass route suite, TypeScript checking, ZXing QR decoding, and browser layout checks of the test workspace and rendered ticket. Physical phone-camera/printed-ticket scans and real payment sandbox tests are still required before launch. The browser layout fixtures were local only and removed before publication.

**Sales remain OFF.** The current flow is for management test tickets. Customer checkout, payment-provider confirmation, email delivery, capacity inventory and refunds are not connected in this stage. No test turns public sales on.

## Preprinted bracelet linking

First entry now uses two guided scans: Day Pass → place and scan an unused registered preprinted bracelet. The app links them and confirms one admission automatically. After that, the bracelet is used for verification, exit and re-entry; the redeemed Day Pass cannot perform those actions or collect another bracelet. There is no QR printing at the cashier and no manual code matching.

Cashiers/management can link; security and food roles cannot. Test links are isolated within the dated TEST event and leave real preprinted stock records unchanged. Duplicate ticket/bracelet assignments, simultaneous cashiers, rollback, session/role changes, Panama midnight and capacity are checked server-side. Cancel before the bracelet scan to leave the ticket unused.

To test: issue a fresh dated test Day Pass, select its TEST event in the entry scanner, scan the Day Pass followed by an unused registered preprinted bracelet, wait for green, then use the bracelet for exit/re-entry. A used Day Pass should show redeemed. Ticket sales and public food ordering stay OFF.
