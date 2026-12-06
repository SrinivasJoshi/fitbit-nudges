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

## Not done yet
**Pages**
- [ ] Ingredients list add menu: Scan label / Choose from Photos (with the scan page)
- [ ] Meals list: + button and Edit (with the Meal builder)
- [ ] Meal builder: create, edit, archive
- [ ] Add entry: the Meal | Ingredients switch (with ingredients mode)
- [ ] Add entry, ingredients mode (ingredient rows with grams, live totals, optional name)
- [ ] Scan label: camera/photos, resize to 2048 px or less and JPEG 4 MiB or less, "Reading the label…", review form, unreadable state. Info.plist NSCameraUsageDescription
- [ ] Voice: 1a hold, 1b locked, 2 processing, 3 confirm, 4 needs an answer, 5a food not found, 5b failures. 16 kHz mono WAV, 60 s timeout, NSMicrophoneUsageDescription

**Small leftovers on existing pages**
- [ ] Wire Speak and Scan new label in the add menu (placeholders)
- [ ] Hold + to speak; then switch to the design's copy ("Or just hold +", the empty-day text)
- [ ] Tap an empty meal's "Nothing yet" row → Add entry with that meal preselected
- [ ] Login lockout: grey out "Log in" until the 429 wait is over (today it only shows the server's message)
- [ ] Offline: keep the last loaded day across launches ("Showing what was last loaded")

- [ ] Library lists: a 401 shows the message instead of going to login (FoodSession isn't passed to the Library)
- [ ] Meals list loads each meal's detail per row (fine now; add totals to GET /meals if the library grows)
- [ ] Shared bits to dedupe later: portion chips (Edit entry, Add entry), macro rows (several files)

**Verification / housekeeping**
- [ ] On the phone (no tap automation here): swipe-delete/archive, date pickers, arrows, add menu, typing in search and fields, every Save/Archive/Delete/Log out, Today reloading after a sheet closes
- [ ] Nothing is committed yet (show the diff first; use the personal identity)
