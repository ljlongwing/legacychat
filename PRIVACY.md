<!--
SPDX-FileCopyrightText: 2019-Present Christian Kußowski
SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
SPDX-FileCopyrightText: 2026-Present LJ Longwing

SPDX-License-Identifier: AGPL-3.0-or-later
-->

# Privacy

LegacyChat has no servers of its own and collects nothing.

- It talks only to the Matrix homeserver you sign in to. Your messages, contacts
  and keys are handled by that server and stored on your device.
- **Push notifications on Android** use [UnifiedPush](https://unifiedpush.org):
  your homeserver sends a wake-up (event ID only, no message content) to the
  UnifiedPush distributor you install, e.g. your own [ntfy](https://ntfy.sh)
  server. LegacyChat contains no Google Firebase.
- **Update check:** once a day the Windows app asks GitHub for the latest
  LegacyChat release.
- **Maps:** location messages load map tiles from OpenStreetMap.
