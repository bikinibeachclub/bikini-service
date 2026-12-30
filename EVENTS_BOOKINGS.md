# Events & Bookings

Management has one Events & Bookings section with two tabs:

- Events: create/edit events, upload flyers, choose dates, set per-event or per-date Day Pass/bed prices and included admissions, configure door-verified promotions, publish/hide/archive/restore.
- Settings: regular Day Pass defaults, bed/package prices, physical guest capacity, optional included admissions, inventory and the existing management-only test workflows.

All prices are entered amounts in USD; there are no fixed price tiers. Bed prices cover a whole bed/package. Included admissions can be 0 (bed only), a positive count, or blank in an event/date override to inherit its default. A date override takes priority over event settings, then regular defaults. Capacity is separate from admission entitlement.

The website labels bed-only selections “Admission not included. Day Pass sold separately.” A manager test booking with 0 admissions holds a bed, issues no admission QR/wristband, can be recovered with the same reference, and releases the bed when cancelled. Existing bookings retain their saved admission counts and prices.

Public sales/payments remain disabled. Management edits update the website automatically; the public site only lists and previews selections. Conditional promotions still require acknowledgement and verification at the door.

`booking_bed_only_setup.sql` is the repeatable function-only release patch for an existing database. `customer_booking_setup.sql` includes the same behavior for a fresh installation. The patch preserves grants, records, configured prices/inclusions and operational VIP sessions. No production prices or event inclusions are changed by this release.

Validation: `npm test` covers unified navigation, legacy view restoration, access restrictions, default/event/date price and inclusion saves, zero-admission booking/recovery/cancellation, capacity isolation, unchanged photo assets, and the existing menu, map, Day Pass, bed and management regression suite. Entry/scanner tests run in the Entry Site repository; website preview tests run in the beach Site repository.

## Admissions and quantity controls

Every Party Bed, VIP Bed and experience card has Admissions included? with Use default, No (bed only), or Yes (enter count). Settings has the same clear Yes/No choice for regular defaults. The physical guest capacity remains independent.

Quantity available for sale is a total allocation per event date. One unit is one Day Pass guest or one whole bed/package. A date override takes priority over the event allocation. Blank inherits the event limit or physical bed stock; blank Day Pass adds no event cap. Zero makes that option unavailable.

Published previews show the remaining quantity, subtract active test reservations for that format/date, and cap beds at the shared physical stock. VIP beds and VIP experiences share VIP 1–5; Party formats share the Party bed pool. Cancelling a test restores availability. Promotions do not bypass quantity limits. Previews do not hold stock; public sales and payments remain off.

`booking_event_stock_setup.sql` is the function-only catalog update for existing installations. It adds public aggregate stock counters and includes standalone VIP/Party offers even before their regular price is set. Existing prices, admission counts and records are unchanged.
