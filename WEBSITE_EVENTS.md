# Events & promotions

Open BIKINI SERVICE management → Events & promotions → Manage events & promotions. Select or create an event, upload a JPG/PNG/WebP flyer (up to 8 MB), choose the dates, set Day Pass and bed package prices, and Save & update website. Use the Published status to display it.

Blank prices inherit the existing regular rates; 0 means free. Event-wide prices may be overridden by date. For free admission use a 100% promotion. Choose its target, guest limit and conditions. Enable Verify eligibility at entry for women, birthdays or other conditional offers. Customers select the offer and acknowledge that every guest qualifies; the summary flags the door check. Promotions do not stack. General offers can apply automatically.

Hidden pauses an event. Remove event from website archives it, preserving its settings. View archived and save with Published to restore. Expired dates disappear from the public list automatically. Published changes appear on new visits immediately and in an open gallery within 30 seconds. Booking dialogs recheck current prices on each preview request.

Sales/payments/reservations remain OFF. No ticket is issued by the website previews. Regular Day Pass prices remain unset until management enters them; existing bed rates, menu photos, staff and training controls are preserved.

The entry service stores event records, flyers and an audit history, verifies the existing manager identity, and calculates prices. The public website reads that catalog; it has no management write gateway. Existing scanner/operational tables and Supabase schema are unchanged. The entry service adds only its own website-event tables and an upload bucket.

Validation: node website-events-ui.test.cjs, node management-workspace.test.cjs and node customer-booking-ui.test.cjs. Server-side event tests cover authorization, image fidelity, optimistic versions, archives, drafts, prices, free offers, conditions and guest limits. Existing package admission tests pass.
