# Air Nutrition iOS: status (2026-12-06)

## Done
- Today page (day summary, entries by meal, swipe to delete, date picker, previous/next day)
- Login
- Add menu (+ on Today). "Add saved meal" and "Add new ingredient" work; Speak and Scan still show a placeholder
- Library tab: Ingredients list (search, swipe to archive, + Enter manually) and Meals list (search, swipe to archive, read-only meal detail)
- Ingredient form (new, edit, archive, default toggle)
- Add entry, meal mode
- Edit entry (portion for meals, category, date, delete); tap an entry on Today opens it
- Settings + targets (new screen; gear on Today opens it; log out; "Nudges settings" opens the old Settings)
- Meal builder (create, edit, archive; + on Meals list, Edit on meal detail); shared ingredient rows with live totals
- Add entry: Meal | Ingredients switch and ingredients mode (optional name)
- Scan label (camera / Photos, resize + JPEG, reading, review form with "Check" marks and warnings, unreadable state); Ingredients list + menu
- Voice (record 16 kHz WAV, type instead, processing, confirm, needs an answer, food not found → add ingredient, failures); Speak in the add menu; hold + (long press, unverified)

## Not done yet
**Pages**
- [x] Voice 1a: hold-to-talk on a custom + (tap opens the add dialog; hold records, let go sends, slide up locks into the sheet, slide left cancels). Overlay checked with `--food-open voice-hold`; gesture and real recording phone-only
- [x] Voice: one-tap answers for the meal question and "half, full" question, ½ / 1 / 1½ pickers on meal rows (sent as replies). Skipped Swap and "which paneer?" cards: the draft carries no candidates
- [x] Scan label: "View photo" link on the review form opens the uploaded JPEG in a sheet (`--food-view-photo` opens it at once)

**Small leftovers on existing pages**
- [x] Tap an empty meal's "Nothing yet" row → Add entry with that meal preselected
- [x] Login lockout: after a 429, "Log in" turns grey until the wait in the server's message ("try again in 15 minutes") is over; not kept across launches. Look checked with `--food-locked`
- [x] Offline: today's last load is kept in Caches/food-day.json and shown (cached = true) when loading that date fails

- [x] Library lists: a 401 goes to login (FoodLibraryScreen already observes FoodSession.shared; checked with a bad --food-token on --tab 1, no change needed)
- [ ] Meals list loads each meal's detail per row (fine now; add totals to GET /meals if the library grows)
- [x] Shared bits deduped: one `FoodMacroRow` for Today, Ingredients, Meals list and Voice rows; Edit/Add entry already share `FoodPortionPicker` (Voice ½/1/1½ chips send replies, so they stay)

**Verification / housekeeping**
- [ ] On the phone: hold + (tap vs hold, slide up/left, KeepAlive after), a real voice recording (the simulator's mic hangs), recording while KeepAlive is on, camera scan
- [ ] On the phone (no tap automation here): swipe-delete/archive, date pickers, arrows, add menu, typing in search and fields, every Save/Archive/Delete/Log out, Today reloading after a sheet closes
- [ ] Nothing is committed yet (show the diff first; use the personal identity)
