<!--
SPDX-FileCopyrightText: 2019-Present Christian Kußowski
SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
SPDX-FileCopyrightText: 2026-Present LJ Longwing

SPDX-License-Identifier: AGPL-3.0-or-later
-->

<p align="center"><img src="assets/logo/legacychat_logo.png" width="260" alt="LegacyChat logo"></p>

# LegacyChat

LegacyChat is a [Matrix](https://matrix.org) chat client for people who use Matrix
as one inbox for all their other networks (SMS, WhatsApp, Telegram, Slack, Facebook
and more, through [mautrix](https://docs.mau.fi/bridges/) bridges). It runs on
Windows, Android and Linux.

It was built as a self-hosted alternative to Beeper: the same idea, one inbox for
all your networks, on a Matrix server you run yourself.

LegacyChat is a fork of [FluffyChat](https://github.com/krille-chan/fluffychat) by
Christian Kußowski and contributors, and is licensed under the same
[GNU AGPL-3.0](LICENSE). It is not affiliated with or endorsed by the FluffyChat
project.

**Using LegacyChat:** see the [help page](docs/HELP.md) (also in the app: Settings → Help).

## What's different from FluffyChat

**Bridged networks**
- Merged contacts: one chat per person across networks, with a reply-via picker and
  an editor to add, remove and rename
- Edit contact for any 1:1 chat: networks, phone number, last message, a synced note
- Sent / delivered / read ticks for bridged messages, with who read it
- Network badges, phone numbers for SMS contacts, iPhone tapbacks as reactions
- Bridge connection problems shown on the chat list
- Old history copied in by bridges doesn't sort chats to the top or notify you

**Inbox**
- Archive and block chats without leaving them; archived chats come back on a new message
- Snooze a chat until later, or set a reminder that keeps it in place and notifies you
  (preset times or any date and time)
- "Waiting on me" filter: chats where the other person spoke last
- Pinned chats as an avatar grid, drag to reorder, custom pictures
- Folders: security-code texts fold into one row, and any tag can fold into one row
- Swipe a chat for Call, Mute, Read, Pin and Archive
- Denser chat list, one filter dropdown, search across inbox and archive
- Optional private search of message contents, encrypted chats included; the server can't
  read your messages (needs the [server add-on](server-addon/README.md))

**Messages**
- Send later (server-side scheduled messages, sent even when your devices are off)
- Message several chats at once, or forward to several
- Incognito mode: read chats without marking them read or sending read receipts
- Saved messages (searchable), and drafts that follow you between devices
- Hide a message just for yourself, on all your devices; bring hidden ones back any time
- Right-click: copy, copy with timestamp, copy link
- Hover for each message's time, reply/react bar with your most-used reactions
- Link previews, search results that jump to the message and highlight the words
- GIFs animate in the chat; GIF search tab (KLIPY) in the emoji panel
- Voice message transcripts (needs the [server add-on](server-addon/README.md))
- Catch me up: a summary of a long chat with suggested replies, and Translate for any
  message, from your own server's AI (Ollama, through the add-on)
- Snippets: type `;name` for a saved reply
- Messages typed while offline are queued and sent when you're back online

**Networks**
- Settings → Networks: connect WhatsApp, Telegram, Google Messages, Messenger and more
  from the app: scan a QR code, type a code, or sign in on the network's own page (Android
  and Windows collect the sign-in cookies for you). No bridge-bot commands, no devtools
  (needs the [server add-on](server-addon/README.md) and mautrix bridges)

**Notifications**
- Push on Android without installing anything else (Firebase, through a relay that sees
  only IDs and counts; see [PRIVACY.md](PRIVACY.md))
- Keyword alerts and per-device quiet hours
- A different sound for each bridged network (WhatsApp, Signal, ...) on Android and Windows
- Reply and mark as read from the notification; one-tap "Copy code" for login codes

**Android**
- Read messages aloud, or have new messages read aloud automatically; tap the mic to dictate
- Choose the app icon color (classic, crimson, forest, midnight or purple)
- Home-screen widget with your pinned chats and the unread count

**Windows**
- Installer with no admin rights needed, or a no-install zip
- Tray icon, single instance, remembers size and monitor
- Clicking a notification brings the window to the front
- Follows the Windows light/dark title bar
- Start with Windows / start minimized, spell check with suggestions
- AI assistant access (MCP, Windows and Linux): Claude and other AI apps on the same
  computer can list, read and search your chats, and send only if you allow it
- Keyboard shortcuts: Ctrl+K search, Alt+Up/Down for the next unread chat
- Pop out: a small always-on-top window with just one chat

**All desktops and Android:** the app tells you when an update is out, and Settings has
Check for updates.

**Fixes** for a number of bugs that are still present in FluffyChat, e.g. call
support detection, double-encoded links, link text for message permalinks, profile
refetch storms and notifications that don't clear.

## Coming from Beeper?

- **Similar:** Beeper is also built on Matrix and the same mautrix bridges, so chats,
  networks and bridge logins work the same way.
- **Included:** features Beeper sells in Plus are free here: send later, reminders,
  incognito mode, merged chats, labels, messaging several chats at once and voice
  message transcripts (transcripts need the server add-on).
- **Different:** you run the homeserver and the bridges, so your messages stay on your
  own hardware and you don't need a Beeper account. Things Beeper's servers provide,
  such as push notifications and message search, come from your own server here (see
  [Server add-on and homeserver settings](#server-add-on-and-homeserver-settings)).
- **What moving involves:** set up a homeserver (e.g. [Synapse](https://element-hq.github.io/synapse/)),
  add the [mautrix bridges](https://docs.mau.fi/bridges/) for your networks, sign each
  network in again through its bridge, and let the bridges pull in recent history. How
  much history comes over depends on the network; there is no import from Beeper itself.

LegacyChat is not affiliated with or endorsed by Beeper.

## Install

Download from [Releases](https://github.com/ljlongwing/legacychat/releases):

- **Windows:** `LegacyChat-Setup-<version>.exe`, an installer that needs no admin
  rights and adds a Start menu entry and an uninstaller. Or the **no-install zip**
  `LegacyChat-windows-x64.zip`: unzip anywhere and run `LegacyChat.exe`. Either way
  your account and chats are stored in your Windows profile, not next to the program,
  so the zip is not a portable app for carrying your account around.
- **Android:** `LegacyChat-android-arm64.apk` (64-bit ARM phones).
- **Linux:** `LegacyChat-linux-x64.tar.gz`. Unpack and run `legacychat`. Needs GTK 3,
  libsecret and WebKitGTK 4.1, which most desktop distributions already have.

- **Web:** no install at all: open **https://ljlongwing.github.io/legacychat/** and
  sign in with any Matrix server. Messages are decrypted in your browser; the page is
  just files served by GitHub. It lacks what needs an installed app (notifications
  while the tab is closed, tray, offline texts, AI assistant access). To host it
  yourself, unpack `LegacyChat-web.tar.gz` from a release onto any web server; an
  optional `config.json` next to `index.html` sets defaults such as your homeserver.
  If your server's name points to a home-network address when you're at home (split
  DNS), Chrome and Edge block the page from reaching it until you allow it: site icon
  left of the address → Site settings → **Local network access** → Allow, then reload.

The app tells you when a new version is out (Settings → Check for updates).

## Build

LegacyChat builds like FluffyChat ([Flutter](https://flutter.dev) 3.x):

```sh
flutter pub get
flutter build windows --release
flutter build apk --release --target-platform android-arm64
flutter build linux --release
```

The Windows build also needs Rust and NASM on the PATH (for the encryption library).

The Android build needs a Firebase project's `android/app/google-services.json`
for push without UnifiedPush; set your own push relay in
`lib/config/setting_keys.dart` (`pushNotificationsGatewayUrl`), see
[push-gateway/](push-gateway/worker.js). The Windows installer is built with
[Inno Setup](https://jrsoftware.org/isinfo.php) from
`windows/installer/legacychat.iss`.

## Server add-on and homeserver settings

LegacyChat works with any Matrix homeserver. A few features need something
extra on the server; without it they are hidden:

| Feature | Needs |
|---|---|
| Private message search (encrypted chats too) | the [LegacyChat server add-on](server-addon/README.md) |
| Voice message Transcribe | the add-on + a Whisper speech-to-text server |
| Catch me up (summary + suggested replies), Translate | the add-on + an Ollama server |
| GIF search without a personal key | the add-on + a KLIPY API key on the server |
| Settings → Networks (connect bridged accounts) | the add-on + mautrix bridges |
| Send later | Synapse: `max_event_delay_duration` set (e.g. `365d`) |
| Unread badge counts messages, not chats | Synapse: `push: { group_unread_count_by_room: false }` |

## GIF search key

The GIFs tab appears when your homeserver's add-on offers GIF search, or when
you enter your own free KLIPY API key:

1. Sign up at [klipy.com/join](https://klipy.com/join), then open the
   [Partner Panel](https://partner.klipy.com/).
2. Click **Add Platform**, fill in a name (e.g. "LegacyChat"), your email and a short
   description, accept the API terms and submit.
3. Under **API Keys**, copy the key.
4. In LegacyChat, open **Settings → Chat → GIF search key (KLIPY)**, paste the key and
   tap OK. Clear the field to stop using your own key.

New keys are test keys with a rate limit, which is plenty for personal use. If you
need more, request production access in the Partner Panel (free).

Translations come from FluffyChat's [Weblate](https://hosted.weblate.org/projects/fluffychat/);
after pulling them in, run `python scripts/rebrand_l10n.py` and `flutter gen-l10n`.

## Privacy

See [PRIVACY.md](PRIVACY.md).

## Thanks

All the hard work underneath is FluffyChat's. If you like the client, consider
supporting [FluffyChat's development](https://github.com/krille-chan/fluffychat).
