<!--
SPDX-FileCopyrightText: 2019-Present Christian Kußowski
SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
SPDX-FileCopyrightText: 2026-Present LJ Longwing

SPDX-License-Identifier: AGPL-3.0-or-later
-->

# Privacy

LegacyChat collects nothing. The only service it runs itself is a small relay
for Android notifications, which stores nothing.

- It talks to the Matrix homeserver you sign in to. Your messages, contacts and
  keys are handled by that server and stored on your device.
- **Push notifications on Android:** if a [UnifiedPush](https://unifiedpush.org)
  app (e.g. [ntfy](https://ntfy.sh)) is installed, your homeserver sends its
  wake-ups there. Otherwise LegacyChat uses Google's Firebase Cloud Messaging:
  your homeserver sends the wake-up to the LegacyChat push relay
  (`push.mylegacy.tech`, a Cloudflare Worker), which passes it to Google, which
  wakes your phone. A wake-up holds only IDs (message, chat, device) and your
  unread count, never message text, names or contacts; the app then fetches
  the message from your homeserver itself. The relay keeps no record.
- **Update check:** once a day the app asks GitHub for the latest LegacyChat
  release (also when you tap Settings → Check for updates).
- **Maps:** location messages load map tiles from OpenStreetMap.
- **Link previews** are fetched by your homeserver (you can turn them off).
- **GIF search** sends your search words to [KLIPY](https://klipy.com/), either
  directly (if you entered your own key) or through your homeserver's add-on.

## Optional server add-on

If your homeserver runs the [LegacyChat server add-on](server-addon/README.md):

- **Private message search:** your devices index your messages themselves and
  send the server only scrambled tokens made with a key the server never has.
  The server can match searches but can't read your messages or your searches.
  It can see patterns: which of your messages share words, how often, and when
  you search.
- **Transcribe:** a voice message you choose to transcribe is sent to the
  server as audio, so the server operator could listen to it.
