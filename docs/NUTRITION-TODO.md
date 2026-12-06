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
- [ ] Voice 1a: hold-to-talk ("let go to send, slide up to lock"); today holding + opens the sheet already recording (1b)
- [ ] Voice: Swap buttons, per-row portion pickers, "which paneer?" choice cards (no API for them; corrections go through the reply text)
- [ ] Scan label: "View photo" link

**Small leftovers on existing pages**
- [ ] Tap an empty meal's "Nothing yet" row → Add entry with that meal preselected
- [ ] Login lockout: grey out "Log in" until the 429 wait is over (today it only shows the server's message)
- [ ] Offline: keep the last loaded day across launches ("Showing what was last loaded")

- [ ] Library lists: a 401 shows the message instead of going to login (FoodSession isn't passed to the Library)
- [ ] Meals list loads each meal's detail per row (fine now; add totals to GET /meals if the library grows)
- [ ] Shared bits to dedupe later: portion chips (Edit entry, Add entry), macro rows (several files)

**Verification / housekeeping**
- [ ] On the phone: hold + (long press on a toolbar Menu may not fire, or may open the menu too; fallback is Menu(primaryAction:)), a real voice recording (the simulator's mic hangs), recording while KeepAlive is on, camera scan
- [ ] On the phone (no tap automation here): swipe-delete/archive, date pickers, arrows, add menu, typing in search and fields, every Save/Archive/Delete/Log out, Today reloading after a sheet closes
- [ ] Nothing is committed yet (show the diff first; use the personal identity)
