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
Windows and Android.

LegacyChat is a fork of [FluffyChat](https://github.com/krille-chan/fluffychat) by
Christian Kußowski and contributors, and is licensed under the same
[GNU AGPL-3.0](LICENSE). It is not affiliated with or endorsed by the FluffyChat
project.

## What's different from FluffyChat

**Bridged networks**
- Merged contacts: one chat per person across networks, with a reply-via picker
- Sent / delivered / read ticks for bridged messages, with who read it
- Network badges, phone numbers for SMS contacts, iPhone tapbacks as reactions
- Bridge connection problems shown on the chat list
- Old history copied in by bridges doesn't sort chats to the top or notify you

**Inbox**
- Archive and block chats without leaving them; archived chats come back on a new message
- Pinned chats as an avatar grid, drag to reorder, custom pictures
- Denser chat list, one filter dropdown, search across inbox and archive
- Optional full-text search of message contents (needs a server-side index)

**Messages**
- Right-click: copy, copy with timestamp, copy link
- Send later (server-side scheduled messages)
- Hover for each message's time, reply/react bar with your most-used reactions
- Search results jump to the message and highlight the words
- GIFs animate in the chat; GIF search tab (KLIPY) in the emoji panel

**Windows**
- Tray icon, single instance, remembers size and monitor
- Clicking a notification brings the window to the front
- Follows the Windows light/dark title bar
- Start with Windows / start minimized, spell check with suggestions

**Fixes** for a number of bugs that are still present in FluffyChat, e.g. call
support detection, double-encoded links, link text for message permalinks, profile
refetch storms and notifications that don't clear.

## Install

Download the latest Windows zip or Android APK from
[Releases](https://github.com/ljlongwing/legacychat/releases).

## Build

LegacyChat builds like FluffyChat ([Flutter](https://flutter.dev) 3.x):

```sh
flutter pub get
flutter build windows --release
flutter build apk --release --target-platform android-arm64
```

The Windows build also needs Rust and NASM on the PATH (for the encryption library).

GIF search uses [KLIPY](https://klipy.com/). Bake a key into your build with
`--dart-define=KLIPY_API_KEY=<key>`, or let each user paste their own (see
[GIF search key](#gif-search-key)). Without a key the GIFs tab is hidden.

## GIF search key

The GIFs tab in the emoji panel needs a free KLIPY API key. If your copy of
LegacyChat came with one built in, you don't need to do anything. To use your own:

1. Sign up at [klipy.com/join](https://klipy.com/join), then open the
   [Partner Panel](https://partner.klipy.com/).
2. Click **Add Platform**, fill in a name (e.g. "LegacyChat"), your email and a short
   description, accept the API terms and submit.
3. Under **API Keys**, copy the key.
4. In LegacyChat, open **Settings → Chat → GIF search key (KLIPY)**, paste the key and
   tap OK. Clear the field to go back to the built-in key.

New keys are test keys with a rate limit, which is plenty for personal use. If you
need more, request production access in the Partner Panel (free).

Translations come from FluffyChat's [Weblate](https://hosted.weblate.org/projects/fluffychat/);
after pulling them in, run `python scripts/rebrand_l10n.py` and `flutter gen-l10n`.

## Privacy

See [PRIVACY.md](PRIVACY.md).

## Thanks

All the hard work underneath is FluffyChat's. If you like the client, consider
supporting [FluffyChat's development](https://github.com/krille-chan/fluffychat).
