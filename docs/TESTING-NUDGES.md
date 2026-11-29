# Installing Pebble on your iPhone and testing Nudges

## 1. One-time Mac setup

1. Install **Xcode** from the Mac App Store, then:
   ```sh
   sudo xcode-select -s /Applications/Xcode.app
   sudo xcodebuild -license accept
   brew install cmake
   ```
2. Open Xcode → **Settings → Accounts** → **+** → sign in with your Apple ID
   (a free account works). Select your Personal Team → **Manage Certificates…**
   → **+** → **Apple Development**. Then read your 10-character team ID
   (the `OU=` value, e.g. `AB12CD34EF`):
   ```sh
   security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject
   ```
3. Fetch the pinned Golden Gate and Mbed TLS sources (public, one-time):
   ```sh
   sh scripts/prepare-native.sh
   ```

## 2. Build and install

```sh
AIR_DEVELOPMENT_TEAM=AB12CD34EF sh scripts/build-ios.sh
```

The bundle ID defaults to `com.pebble.air.<team>`, so it's unique to your
team. Set `AIR_BUNDLE_ID` to choose another one.

Then install it on the phone:

1. Plug the iPhone in by USB, unlock it and tap **Trust**.
2. On the iPhone: **Settings → Privacy & Security → Developer Mode** → on
   (it restarts).
3. `open .private/ios-project/Pebble.xcodeproj`, pick your iPhone as the run
   destination at the top, choose the **Pebble** scheme and press **Run (⌘R)**.
4. The first launch says "Untrusted Developer". On the iPhone go to
   **Settings → General → VPN & Device Management** → your Apple ID → **Trust**,
   then open Pebble again.

If signing fails and the error names a capability (most likely HealthKit),
that's a limit of free teams. Tell Claude the exact error.

With a free Apple ID the app stops opening after **7 days**. Press Run in
Xcode again to re-sign it; your data is kept.

## 3. Without device keys (works today)

- Open the **Nudges** tab. A "Device key needed" banner shows.
- Add entries: pick a time, tap the weekday letters (or Every day / Weekdays /
  Weekends) and choose **Nudge** or **Alarm**. Edit by tapping a row, delete by
  swiping, and turn an entry on or off with its switch.
- Close and reopen the app. Entries persist.
- **Test nudge now** reports that the device key is needed. That's expected.

## 4. With device keys

Import the key file in **Band → Device key**. Pull to refresh on **Alarms** once
to confirm the band connects.

| # | Test | Expected |
|---|---|---|
| 1 | **Test nudge now** | Band buzzes 3 short pulses within about 5 s. "Last: Test nudge delivered" |
| 2 | Add a Nudge for 2 minutes from now, today's weekday ticked, and keep Pebble open | Buzz at that minute (within about 5 s). "Next nudge" updates to the next one |
| 3 | Same as 2 but with today's weekday **un**ticked | No buzz |
| 4 | Turn on **Band → Background → Keep Pebble running**, tap **Test nudge in 1 minute**, then lock the phone | Band buzzes about 1 minute later while locked |
| 5 | Keep Pebble running on, a Nudge 3 minutes out, lock the phone | Buzz while locked |
| 6 | Keep Pebble running **off**, a Nudge 3 minutes out, lock the phone | No buzz (expected). Open the app within 2 minutes of the time and it buzzes then. Later than that, it's skipped |
| 7 | Add an **Alarm** 3 minutes out, then check the **Alarms** tab | The new alarm is listed on the band. At the time it rings on the band until you double-tap, even with the phone off |
| 8 | Delete the Alarm entry in Nudges | It disappears from the band's list (Alarms tab, pull to refresh) |
| 9 | Keep one of your own alarms on the band (set in the Alarms tab), then add, disable and delete custom Alarms, including one at the same time | Your own alarm is never touched. Pebble only removes alarms it created itself |
| 10 | Add 10 Alarm entries | The band holds at most its limit (8) and shows the soonest ones. The Nudges tab warns about rotation |
| 11 | Open Google Health afterwards | It still syncs (Pebble only holds the band for a few seconds) |

## How the two kinds differ

- **Alarm** is written to the band as a native alarm. It's reliable even when
  the phone is off or the app is closed. It uses one of the band's 8 slots.
  With more Alarm entries than free slots, Pebble swaps the soonest ones in
  every 30 minutes, but only while it's running.
- **Nudge** is driven by the phone: at the time, Pebble connects and plays a
  short 3-pulse buzz that stops on its own. There's no limit on how many, but
  the app has to be alive: either open, or with **Keep Pebble running** on
  (a silent audio session, which costs some battery). A nudge more than
  2 minutes late is skipped, never replayed in bursts.
