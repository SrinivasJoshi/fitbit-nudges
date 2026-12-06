# Air Nutrition API (for the iOS app)

Source of truth: the backend repo `fitbit-nudges-backend` (`src/routes/*`). This file describes what the deployed Worker does as of commit `5eca603` (2026-12-06).

- **Base URL:** `https://fitbit-nudges-backend.srinivasjoshi66.workers.dev`
- **Single user.** One password, one live session. Logging in again (from any device) revokes every older token.

## Conventions

| Thing | Rule |
|---|---|
| Auth | Every route except `POST /auth/login` needs `Authorization: Bearer <token>`. Store the token in the Keychain. |
| JSON | camelCase keys (Swift `Codable` defaults). Request bodies are JSON objects unless noted. |
| Dates | `log_date`-style dates are IST calendar dates `"YYYY-MM-DD"`. Send the phone's local IST date, never a UTC timestamp. |
| Timestamps | `createdAt`, `updatedAt`, `archivedAt`, `lastUsedAt` are Unix epoch **milliseconds** (Int). |
| Nutrients | `kcal`, `protein`, `carbs`, `fat` are Doubles. `fibre` is `Double?`: `null` means unknown, never 0. On ingredients they are **per 100 g**; on log entries and items they are **what was eaten** (a snapshot). |
| IDs | UUID strings. Voice-confirmed log entries have ids like `<draftId>-0`. |
| Empty result | A route with nothing to return answers `{ "ok": true }`. |

### Errors

Every error is `{ "error": "<human-readable message>" }`. The message is safe to show as is.

| Status | Meaning | App behaviour |
|---|---|---|
| 400 | Bad input, or an action not allowed in the current state | Show the message |
| 401 | Missing/revoked token (`not logged in`) or `wrong password` | Drop the token, show login |
| 404 | No such id or route | Show the message; refresh the list |
| 413 | Upload too large (image > 4 MiB, audio > 10 MiB) | Compress, then retry |
| 429 | 5 wrong passwords in 15 min | Show the message; disable login for a while |
| 500 | `internal error` (a bug) | Generic error + retry |
| 502 | A model call failed (label scan, transcription, voice parsing) | Offer retry or manual entry |

## Shared models

```swift
enum Category: String, Codable { case breakfast, lunch, snacks, dinner }

struct Nutrients: Codable { var kcal, protein, carbs, fat: Double; var fibre: Double? }
// Totals and sums can be null when there is nothing to add up:
struct NutrientTotals: Codable { var kcal, protein, carbs, fat, fibre: Double? }

struct Ingredient: Codable, Identifiable {
  let id: String
  var name: String
  var brand: String?
  var genericName: String?     // lowercased, e.g. "paneer"
  var isDefault: Bool          // the one picked for the generic word; max one per genericName
  var kcal, protein, carbs, fat: Double   // per 100 g
  var fibre: Double?
  var source: String           // "manual" | "scan"
  var labelScanId: String?
  var archivedAt: Int?
  var createdAt, updatedAt: Int
}

struct Meal: Codable, Identifiable {          // list rows
  let id: String; var name: String; var notes: String?
  var archivedAt: Int?; var createdAt, updatedAt: Int
}
struct MealItem: Codable, Identifiable {
  let id: String; let mealId: String; let ingredientId: String
  var grams: Double; var position: Int
  var ingredient: Ingredient                  // full row, archived ones included
}
struct MealDetail: Codable {                  // Meal fields + these
  let id: String; var name: String; var notes: String?
  var archivedAt: Int?; var createdAt, updatedAt: Int
  var items: [MealItem]
  var totals: NutrientTotals                  // whole raw recipe
  var rawGrams: Double                        // sum of raw ingredient grams
  var per100g: NutrientTotals?                // null when rawGrams is 0
}

struct LogEntryItem: Codable, Identifiable {
  let id: String; let entryId: String; let ingredientId: String
  var grams, kcal, protein, carbs, fat: Double; var fibre: Double?
}
struct LogEntry: Codable, Identifiable {
  let id: String
  var logDate: String
  var category: Category
  var kind: String                // "meal" | "ingredients"
  var mealId: String?
  var displayName: String
  var portionFraction: Double?    // meal entries: 0.5 = half the recipe
  var grams: Double?              // total grams eaten
  var kcal, protein, carbs, fat: Double; var fibre: Double?
  var voiceDraftId: String?
  var createdAt: Int
  var items: [LogEntryItem]       // empty for meal entries
}

struct Target: Codable {
  var effectiveFrom: String       // YYYY-MM-DD
  var kcal, protein, carbs, fat: Double; var fibre: Double?
}
```

## Auth

### `POST /auth/login` (public)
Body `{ "password": String, "deviceLabel": String? }` → `{ "token": String }`.
Revokes all older sessions. 401 `wrong password`; 429 after 5 failures in 15 minutes.
**Never log in from a test script against prod:** it signs the phone out.

### `POST /auth/logout`
Revokes the current token. 200; ignore the body.

## Ingredients

### `GET /ingredients?q=`
→ `[Ingredient]`, not archived, sorted by name. `q` matches name, brand or genericName (substring, case-insensitive for ASCII). Omit `q` for all.

### `POST /ingredients`
```json
{ "name": "Alepa Paneer", "brand": "Alepa", "genericName": "paneer", "isDefault": true,
  "kcal": 265, "protein": 18, "carbs": 3, "fat": 20, "fibre": null,
  "labelScanId": "<scanId from POST /label-scans, optional>" }
```
→ `Ingredient`. Required: `name`, `kcal`, `protein`, `carbs`, `fat` (≥ 0). With `labelScanId` the server sets `source: "scan"`; the scan must have status `extracted` (400 if it already failed or was saved).
`isDefault: true` needs a `genericName` (without one the server currently answers 500, so only offer the toggle when genericName is set).

### `PATCH /ingredients/:id`
Any subset of `name, brand, genericName, kcal, protein, carbs, fat, fibre` → `Ingredient`. Changing `genericName` clears `isDefault`; call make-default again if wanted. Old log entries keep their snapshot numbers.

### `DELETE /ingredients/:id`
Archives it (drops out of search, clears isDefault; meals using it keep working) → the archived `Ingredient`.

### `POST /ingredients/:id/make-default`
Makes it the default for its genericName (unsets the previous one) → `Ingredient`. Needs a genericName (500 otherwise, see above).

## Label scans

### `POST /label-scans`
Raw image body, **not JSON**. Header `Content-Type: image/jpeg | image/png | image/webp`.

**Before upload the app must:** resize to **≤ 2048 px on the long side** (full-size iPhone photos are rejected) and compress to **≤ 4 MiB** (JPEG ~0.8 is plenty).

```json
{
  "scanId": "uuid",
  "basis": "per100g",                 // "per100g" | "derivedFromServing" | null (nothing usable)
  "ingredient": { "name": null, "brand": "Saffola", "kcal": 389, "protein": 12.4, "carbs": 66, "fat": 7.6, "fibre": 9.6 },
  "sugar": 1.2, "saturatedFat": 1.4,  // shown for reference; not stored
  "confidence": { "name": null, "brand": 0.41, "kcal": 0.97, "protein": 0.95, "carbs": 0.93, "fat": 0.96, "fibre": 0.9 },
  "warnings": ["4P + 4C + 9F = 400 kcal but the label says 389 (carbs may include fibre)."]
}
```
Every value can be `null` (not on the label: never guessed). Nothing is saved yet. Show an editable form (highlight fields with confidence < 0.8, show warnings), then `POST /ingredients` with the edited values plus `labelScanId: scanId`. Name is usually `null` (back of pack), so the user types it.

Errors: 400 wrong type/empty/too many pixels (`resize to at most 2048 px`); 413 > 4 MiB; 502 model failed (offer manual entry).

## Meals (saved recipes, raw weights)

- `GET /meals?q=` → `[Meal]` (no items/totals; open a meal for those).
- `POST /meals` `{ "name": String, "notes": String?, "items": [{ "ingredientId": String, "grams": Double }] }` → `MealDetail`.
- `GET /meals/:id` → `MealDetail`.
- `PUT /meals/:id` same body as POST, **replaces** all items → `MealDetail`. Past log entries keep their numbers.
- `DELETE /meals/:id` archives → the archived `Meal`.

Grams are raw ingredient weights. A meal's per-100 g = totals ÷ rawGrams. A meal with no items exists but can't be logged.

## Log

### `POST /log/entries`
Saved meal:
```json
{ "date": "2026-12-06", "category": "lunch", "mealId": "uuid", "portion": { "fraction": 0.5 } }
```
`portion` is `{ "fraction": Double }` (1 = whole recipe) **or** `{ "grams": Double }` of the raw total.

Loose ingredients:
```json
{ "date": "2026-12-06", "category": "snacks", "items": [{ "ingredientId": "uuid", "grams": 120 }], "name": "Banana" }
```
`name` is optional (defaults to the ingredient names joined). → `LogEntry`.

### `PATCH /log/entries/:id`
Any of `{ "date", "category", "name", "portion" }` → `LogEntry`. `portion` only for meal entries (rescales from the entry's own snapshot); ingredient entries: delete and re-add. 400 if nothing to change.

### `DELETE /log/entries/:id`
→ the deleted entry (without items).

### `GET /days/:date` (the dashboard's only call)
```json
{
  "date": "2026-12-06",
  "totals": { "kcal": 1450, "protein": 92, "carbs": 160, "fat": 48, "fibre": null },
  "target": { "effectiveFrom": "2026-12-01", "kcal": 2000, "protein": 140, "carbs": 200, "fat": 60, "fibre": 30 },
  "progress": { "kcal": 0.725, "protein": 0.66, "carbs": 0.8, "fat": 0.8, "fibre": null },
  "categories": { "breakfast": [LogEntry], "lunch": [], "snacks": [], "dinner": [] }
}
```
`totals.kcal/protein/carbs/fat` are 0 on an empty day; `fibre` can be null. `target` and `progress` are `null` when no target is set. Entries are in time order.

### `GET /days?from=YYYY-MM-DD&to=YYYY-MM-DD`
→ `[{ "date": String, "kcal": Double?, "protein": Double?, "carbs": Double?, "fat": Double?, "fibre": Double? }]`, only days with entries, ascending.

## Targets

- `GET /targets?date=YYYY-MM-DD` (date defaults to today IST) → the `Target` in force on that date. **When none is set it answers `{ "ok": true }`**, so decode as optional (treat a body without `kcal` as "no target").
- `PUT /targets` `{ "effectiveFrom": String? (default today), "kcal", "protein", "carbs", "fat": Double, "fibre": Double? }` → `Target`. Same effectiveFrom overwrites; past days keep the target that was in force for them.

## Voice

Flow: **parse → (reply …) → preview → confirm**. Nothing is logged until confirm.

```swift
struct VoiceDraft: Codable {
  let draftId: String
  var status: String            // "pending" (ready to confirm) | "needs_clarification"
  var transcript: String        // includes "\nQ: …\nA: …" lines after replies
  var question: String?         // set when status == "needs_clarification"
  var entries: [EntryPreview]   // computed nutrition; empty while a question is open
}
struct EntryPreview: Codable {  // a LogEntry before it is saved: no id/createdAt; items have no id/entryId
  var logDate: String; var category: Category; var kind: String
  var mealId: String?; var displayName: String
  var portionFraction: Double?; var grams: Double?
  var kcal, protein, carbs, fat: Double; var fibre: Double?
  var items: [PreviewItem]
}
struct PreviewItem: Codable { var ingredientId: String; var grams, kcal, protein, carbs, fat: Double; var fibre: Double? }
```

### `POST /voice/parse`
Either audio or text:
- **Audio:** raw WAV body, `Content-Type: audio/wav`, **16-bit PCM, 16 kHz, mono**, ≤ 10 MiB (~5 min). Date via query: `/voice/parse?date=2026-12-06` (default today IST).
- **Text:** `Content-Type: application/json`, body `{ "transcript": String, "date": String? }`.

→ `VoiceDraft`. **Slow:** 3–25 s (the model reasons before answering). Show progress, and use a request timeout of at least 60 s.

The server never guesses: if the category, an amount, or a food is missing or unknown, `status` is `needs_clarification` and `question` says what's missing (several questions are joined into one string). Grams are only taken when spoken ("120 grams"); "a banana", "a glass" → a grams question. A food not in the catalogue → "I couldn't find …": the user adds the ingredient, then replies.

Errors: 400 empty audio / unsupported type / nothing heard; 413 too large; 502 transcription or parsing failed (offer retry or typing).

### `POST /voice/drafts/:id/reply`
`{ "answer": String }` → `VoiceDraft`. The answer (or any correction, e.g. "make it 150 grams") is appended and the whole thing is re-parsed; earlier matches are kept. Works for `pending` drafts too (to correct before confirming). 400 once the draft is confirmed. Also slow (same model).

### `POST /voice/drafts/:id/confirm`
→ `{ "draftId": String, "status": "confirmed", "entries": [LogEntry] }`. Idempotent: confirming again (e.g. a retry after a timeout) returns the same entries and writes nothing new. 400 while a question is open (`answer the question first`).
