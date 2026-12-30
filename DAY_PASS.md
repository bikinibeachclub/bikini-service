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
5. Add an authenticated, idempotent server-to-server admission issuance/import contract in the existing entry app. Issue one admission per guest only after confirmed payment; never invent a QR format or call cashier/security scan routes to create tickets.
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
