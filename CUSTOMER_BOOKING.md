# Customer booking and package admission QR tests

Open `https://bikinibeachclub.github.io/bikini-service/?book=1`, or select **Customer booking & test admissions** under Management → Beds & packages. This is the customer-shaped flow for Day Pass, VIP experiences and Party Beds. Public visitors can browse and request a server-priced preview. All purchases remain locked. Only an active BIKINI SERVICE owner/manager can confirm a TEST reservation, recover admissions or cancel a test.

## Packages and availability

Management's supplied packages are the Ultimate Experience ($250, four admissions, premium pool bed, premium bottle, tapas and VIP entry), Bikini Experience ($175, four admissions, VIP pool bed, sparkling wine and VIP entry), and Party Bed ($95, two admissions). All remain editable drafts. The previous Tickea stock limits and $15 pre-sale were not treated as new event settings.

Both VIP packages share Camas 1–5, with a combined five-bed limit per visit date. Cama 6 Playa is excluded by the new booking allocator even if someone changes its testing inventory flag. No particular bed is promised to the customer: internal allocation only accounts for stock; on-site assignment is first come, first served. The seven Party Beds keep their separate inventory. Old management bed tests and new customer-shaped tests share the same reservation table and duplicate-bed constraint.

Read-only previews use management's event-date override or regular price, and reject closed dates. A preview is not a hold. The server checks availability again under stable pool locks when confirming. Draft packages can be simulated internally even while their enabled flag, calendar or physical capacity still need confirmation. The screen identifies this as **Draft simulation**. Included admissions determine the test group's ticket count; they do not invent a physical bed capacity. These draft exceptions never authorize a public purchase.

Day Pass price is still unset. The Day Pass card remains visible with **Price to be configured**; management must set a regular/event price before the customer-shaped Day Pass flow can be confirmed. Existing standalone training tickets remain available through the Day Pass management tool.

## Confirming and recovering a test

1. Select the Panama visit date, package (or configured Day Pass), and quantity. A bed package is one per reservation; its included admissions are fixed by the saved package. Day Pass allows 1–20 guests.
2. Check the server total and included admissions. Management sees **Confirm TEST · no payment**. The public Buy button is always disabled.
3. Confirmation reserves test stock in Postgres, then issues one distinct dated QR for each guest in the existing entry system. No payment, fiscal entry, food order or operational VIP service session is created.
4. If the connection fails, recover the same request reference. Postgres and D1 both enforce idempotency. A saved test bed remains held while ticket issuance is pending; a retry creates no duplicate reservation or ticket batch. Management can also recover from server-backed test history across devices.
5. The confirmation shows the scanner event and each ticket's print link. Tickets and receipts are explicitly marked TEST, not valid for real admission.

## Entry and bracelets

Select **TEST · Bikini Day Pass · [visit date]** in the existing entry scanner. For each included guest, scan their admission QR, put an unused registered preprinted bracelet on them, then scan its QR. The existing atomic linker admits that guest once. Afterward use the bracelet for verification, exit and re-entry. A different included guest needs their own QR and their own bracelet. Original ticket replay, wrong-date admission and use in real events remain blocked. Real bracelet stock is unchanged during TEST linkage.

## Cancelling safely

Use the customer booking screen to cancel. D1 first atomically voids unused admissions; only afterward does Postgres release the test bed. A cancellation tombstone prevents late or retried issuance when ticket creation had not yet finished. If releasing the bed fails, retry the same cancellation; admissions stay void while recovery finishes. If any included guest has already redeemed their ticket, automatic cancellation is refused and management must review the test. Print pages stop displaying usable QRs after cancellation.

The original management bed-cancel RPC rejects customer-shaped reservations, directing the user to this coordinated cancellation path. Existing management booking history opens the customer booking receipt for these rows. History and audit records are retained.

## Access, storage and verification

`customer_booking_setup.sql` adds the protected test-request table and RPCs. Anonymous clients receive only bounded catalog/preview metadata; no actor, private notes, credential or allocated-bed identity. Mutation RPCs check the current active owner/manager role and anonymous execution is revoked. The Entry worker verifies the management bearer server-to-server on every privileged request and accepts only its own origin or the existing GitHub Pages origin. D1 issuance counts, titles, dates and package snapshots come from the verified Postgres reservation, never client-supplied prices or admission counts.

The generated D1 migration appends cancellation/source columns to the existing batch table. It preserves issued Day Pass tickets, bracelet links, staff accounts and event history.

Regression coverage includes shared VIP stock, sold out/cancel/retry, Playa exclusion, event prices and closures, role and grant denial, customer UI/XSS/session checks, interrupted issuance and cancellation, unique per-guest QRs, registered bracelet admission and refusal to auto-cancel redeemed tickets. Existing management, Day Pass and entry regression suites remain part of validation. Browser checks cover the actual customer UI; physical multi-phone/printed-bracelet practice is still a staff test. Live payment checkout, paid-ticket issuance, email delivery, fiscal treatment and real inventory/arrival assignment still need integration before sales can open.
