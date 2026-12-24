# Changelog

The main changes in each version of Gymdesk, newest first. Signed APKs are on the [releases page](https://github.com/muhammadahmad545-code/gymdesk/releases).

## 2.5.3

- **Simpler icon:** the app icon, splash screen and logo now show only the dumbbell, without the tick badge.

## 2.5.2

- **More private:** members, phone numbers and payments are now left out of Android's own cloud backup, which could copy them to the phone's Google account. Gymdesk's password-protected backups are the way to keep a copy. Moving to a new phone by cable or Wi-Fi still brings the data along on Android 12 and newer.
- **Analytics:** last month's total is no longer cut off, and amounts stay on one line.

## 2.5.1

- **New icon:** a dumbbell with a tick, drawn for Gymdesk in the same style as the other Basalt apps. Your data stays as it is.
- **Cleaner screen edges:** no more grey strip behind the clock or black strip at the bottom on Android 14 and older; both now match the app's theme.

## 2.5

- **Member numbers:** every member gets a short number (#1, #2, …), shown next to their name everywhere. Search by number (`12` or `#12`) at the front desk, so two members called Ali Khan are never mixed up. Adding someone whose name already exists asks first. Existing members are numbered oldest first.
- **No more "paid until yesterday" for new members:** a member who has not paid yet shows *No payment yet · first fee due today* and an *Unpaid* badge.
- **Send all by SMS:** *Send reminders* can now send every reminder automatically by SMS from your SIM, one after another, with a progress bar and a list of anything that failed. WhatsApp still opens chat by chat (WhatsApp does not let any app send by itself); after each one a clear dialog in the middle of the screen asks whether it was sent.
- **Messages use the full name and member number** (`{name}`, `{id}`). **Urdu messages read correctly:** English names, amounts and the gym name stay in place inside the Urdu sentence, and dates use Urdu month names.
- **Undo messages leave by themselves** after 5 seconds and can be swiped away left or right.
- **Payments for any number of months** (1 to 36), not only 1, 3, 6 or 12. Receipts show the member number.

## 2.4

- **Today's report:** Home → *Today's report* shows active members, expired memberships, fees due today, expiring this week, pending payments, money collected today and this month, check-ins and new members. **Share report** sends it to WhatsApp or any app. The daily notification now carries the same counts and opens the report when tapped.
- **Send reminders in a few minutes:** Home → *Send reminders* lists everyone who needs a fee reminder today (overdue first). **Send all** opens WhatsApp with the message ready, one member after another; after each one you confirm it was sent. Gymdesk remembers who was reminded, so nobody gets the same reminder twice: one before the due date (1 to 7 days, your choice), one on the day, and every few days while overdue.
- **Your own messages in English, Roman Urdu or Urdu:** Settings → *Reminder messages*. Edit any text; `{first}`, `{amount}`, `{due}`, `{days}` and others are filled in for each member.
- **Members at risk:** members who stopped coming (no visit for 10+ days), joined but never came, or barely visit with their fee due this week, each with a one-tap "We miss you" message.
- Everything stays on the phone and travels with your backups; messages are only sent when you press Send in WhatsApp.

## 2.3

- **Updates keep going in the background:** after you tap Update you can leave the app or let the phone sleep; the download continues (with progress in the notification shade) and the app shows **Install update** when you come back. A notification says when it is ready.
- **Simpler Updates section:** *Check for updates* shows your version and the app's size, with a proper Check button. The update card shows short release notes before you download and a clear Ready to install step.

## 2.2

- **Appearance, your way:** Settings → Appearance. Theme (system, light, dark), 12 accent colours or any colour from the picker, background tone (neutral, warm, cool, tinted, pure black), font (Inter, Manrope, Space Grotesk, Lora or the system font), text size and bold text, density, corner shape, depth (flat, soft shadows or glass), navigation bar style and animations.
- **Live preview:** the screen redraws itself with your choices before you press Apply; Reset to default is one tap away. Custom colours are adjusted just enough to stay readable in both themes.

## 2.1

- **New name:** Mr. Gym is now **Gymdesk**, a name that fits any gym. Your own gym's name is still set inside the app and shown on every screen.
- **Expenses and profit:** log rent, electricity, salaries, equipment, maintenance and supplies. Analytics shows *profit this month* (fees collected minus expenses), with month-by-month browsing and a CSV export.
- **Home-screen widget:** today's check-ins, fees due this week and overdue, money collected this month, and a **Check in** button.
- **Shortcuts on the app icon:** long-press for *Mark attendance* and *Add member*.
