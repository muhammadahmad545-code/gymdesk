<p align="center"><img src="assets/logo.png" width="112" alt="Gymdesk icon"></p>

<h1 align="center">Gymdesk</h1>

<p align="center"><b>Run a whole gym from one Android phone. No account, no server, no monthly bill.</b><br>
Members, attendance, fees, reminders and profit, all stored on the phone and working without internet.</p>

<p align="center">
<a href="https://github.com/muhammadahmad545-code/gymdesk/releases/latest"><img src="https://img.shields.io/github/v/release/muhammadahmad545-code/gymdesk?label=Download%20APK&style=for-the-badge&color=4d7c0f" alt="Download the latest APK"></a>
<a href="https://github.com/muhammadahmad545-code/gymdesk/actions/workflows/build.yml"><img src="https://img.shields.io/github/actions/workflow/status/muhammadahmad545-code/gymdesk/build.yml?branch=main&style=for-the-badge&label=build%20and%20tests" alt="Build and test status"></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-4d7c0f?style=for-the-badge" alt="MIT licence"></a>
</p>

<p align="center">
<img src="docs/screenshots/home.png" width="24%" alt="Home: check-ins, fees due, overdue fees and revenue">
<img src="docs/screenshots/member.png" width="24%" alt="A member's profile with plan, due date and payments">
<img src="docs/screenshots/reminders.png" width="24%" alt="Everyone who needs a fee reminder today">
<img src="docs/screenshots/analytics-dark.png" width="24%" alt="Analytics with profit and revenue by month, in the dark theme">
</p>
<p align="center"><sub>Real screens from an Android emulator, filled with a made-up gym.</sub></p>

## Why it is interesting

- **Built for a gym owner, around the front desk.** Check a member in with one tap, see at once if their fee is overdue, and work through the day's reminders from one list.
- **Fee dates that stay right.** Calendar months (31 Jan → 28 Feb → 31 Mar), freezes that move the due date, and a payment undo that restores the old date exactly. All of it is covered by unit tests.
- **Reminders people read.** English, Roman Urdu or Urdu, by WhatsApp or straight from the SIM. English names and amounts stay in the right place inside right-to-left Urdu text.
- **Safe to rely on.** Password-protected AES-256-GCM backups that are checked before they replace anything, an optional PIN lock, and a tested upgrade path for data from the old 1.x versions.
- **Tested like an owner would use it.** Every code change runs 44 unit and widget tests, then installs the app on an emulator and walks through setup, members, payments, attendance, expenses, the PIN lock, SMS reminders and a real update download.

## Install

1. Download **`gymdesk-<version>-arm64-v8a.apk`** from the [latest release](https://github.com/muhammadahmad545-code/gymdesk/releases/latest). It fits almost every phone from the last several years; `armeabi-v7a` is for older 32-bit phones.
2. Open it and allow the install.
3. Enter your gym's name and monthly fee, then add your first member.

New versions are offered inside the app. See the [changelog](CHANGELOG.md) for what changed.

## Features

- **Dashboard**: today's check-ins, fees due this week, overdue fees and revenue this month, with
  quick lists of who is overdue, who is due soon, birthdays this week and today's check-ins.
- **Mark attendance**: a front-desk screen to search a member and check them in with one tap (once per
  day, with undo). It warns when the member's fee is overdue or the membership is frozen.
- **Members**: a fast list with search by name, phone or member number and filters (All, Active, Due, Overdue, Frozen,
  Inactive).
- **Member profile**: plan and fee, next due date, payment log, attendance history (visits this month,
  last visit, recent check-ins), notes, WhatsApp and call buttons.
- **Fees and payments**: "Record payment" for 1 to 36 months, starting from the due date or from
  today for someone returning after a long gap. Calendar months are used (31 Jan → 28 Feb → 31 Mar).
  The latest payment can be undone. Receipts can be sent over WhatsApp.
- **Membership plans**: Monthly, Quarterly, Half-yearly and Yearly are created from your monthly fee;
  add, edit or delete plans in Settings.
- **Freeze** a membership while a member is away: no fees are counted, and unfreezing moves the due date
  on by the frozen days. Members who leave can be marked inactive (history is kept) or deleted.
- **Reminders**: everyone who needs a message today, in one list. WhatsApp opens with the text ready (you press Send), or
  Gymdesk sends them all by SMS from your SIM. Messages in English, Roman Urdu or Urdu, and you can edit every one.
- **Members at risk**: people who stopped coming or barely visit before their fee is due, with a "We miss you" message.
- **Receipts and birthday wishes** over WhatsApp.
  Local numbers such as 0300 1234567 are converted with the country code set in Settings (default +92).
- **Daily notifications**: at a time you choose, a notification lists fees due today and overdue fees,
  plus a backup reminder when the last backup is over a week old. They are scheduled with Android's
  alarm service for the next 30 days, so they arrive even when the app is closed; they are re-planned
  whenever data changes or the app opens, and restored after a reboot.
- **Expenses and analytics**: profit this month, revenue for the last 6 months, check-ins for the last 14 days, and
  member counts. Export members, payments or expenses as CSV through the share sheet.
- **Optional PIN lock** (off by default): 4–8 digits, locks again after a chosen time in the
  background, with increasing waits after wrong attempts.
- **Encrypted backups**: a consistent snapshot of the database encrypted with AES-256-GCM and a
  password you choose (PBKDF2-SHA256), shared to Drive, WhatsApp or Files. Restoring checks the file
  first and leaves your data untouched if anything fails. Backups from Mr. Gym 1.x can be restored.
- Light, dark or system theme.

The database itself is a normal SQLite file inside the app's private storage (it is not encrypted on
the phone). It is left out of Android's cloud backup, and Gymdesk's own backups are always encrypted.

## Stack

Flutter, Drift (SQLite), the shared `basalt` package (design system and updater),
flutter_local_notifications, share_plus, file_picker and url_launcher.

## Updates

The app checks this repository's GitHub Releases each time it opens (and again after 15 minutes in the
background). When a newer version exists it offers to download the APK for the phone's processor,
verifies its size and SHA-256, and opens Android's installer. Settings → Updates checks on demand.

## Build

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # Drift code generation
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

CI (`.github/workflows/build.yml`) runs analysis and tests, builds the APKs, and runs an emulator smoke
test with end-to-end checks (`scripts/smoke.sh`, `scripts/e2e.sh`). Tagged builds are signed with the
suite's release key from repository secrets and published as a GitHub Release.

Gymdesk was called **Mr. Gym** before 2.1, and its package name is still `dev.basalt.mrgym`. Version 2.0 uses a new package name, so it installs next to 1.x; move
your data across with a 1.x encrypted backup and "Restore from a backup".

## Part of Basalt

Gymdesk belongs to **Basalt**, a family of offline Android apps that share one design and one update system:
[Relay](https://github.com/muhammadahmad545-code/relay) ·
[Autopilot](https://github.com/muhammadahmad545-code/autopilot) ·
[Notivault](https://github.com/muhammadahmad545-code/notivault) ·
[Scanly](https://github.com/muhammadahmad545-code/scanly) ·
[Clocked](https://github.com/muhammadahmad545-code/clocked) ·
[Plania](https://github.com/muhammadahmad545-code/plania) ·
[Nearchat](https://github.com/muhammadahmad545-code/nearchat)

## Licence

[MIT](LICENSE)
