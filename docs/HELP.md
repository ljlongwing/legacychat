<!--
SPDX-FileCopyrightText: 2026-Present LJ Longwing

SPDX-License-Identifier: AGPL-3.0-or-later
-->

# LegacyChat help

LegacyChat puts all your chats in one inbox: texts, WhatsApp, Messenger, Signal,
Telegram, Slack and more. This page explains what each feature does and where to
find it. In the app, it opens from **Settings → Help** *(2026.12.11)*.

**Versions.** A number like *(2026.12.16)* is the version that added that feature. No
number means it has been there since the first release, 2026.12.0. Something here that
you don't have? Your version is in Settings → About; get the newest one with
Settings → Check for updates.

Found a problem or have an idea? Use **Settings → Report a problem or idea** *(2026.12.11)*, or
[open an issue](https://github.com/ljlongwing/legacychat/issues/new).

- [The chat list](#the-chat-list)
- [Folders: security codes, unknown senders and your own tags](#folders-security-codes-unknown-senders-and-your-own-tags)
- [Inside a chat](#inside-a-chat)
- [Merged contacts](#merged-contacts)
- [Networks](#networks)
- [Android home-screen widget](#android-home-screen-widget)
- [Texts (SMS) on Android](#texts-sms-on-android)
- [Notifications](#notifications)
- [Settings, page by page](#settings-page-by-page)
- [Windows](#windows)
- [Troubleshooting](#troubleshooting)

## The chat list

**Filter menu.** The pill at the top (it says *All chats*) switches between All
chats, Unread, Waiting on me (chats where the other person spoke last), Groups and
Individual (one-to-one; called Messages before 2026.12.28). Your own tags appear here too.

**Search.** Searches chat names in your inbox and archive. A person's name also finds the
group chats they are in, listed after the chats with that name *(2026.12.34)*. With private message
search turned on (Settings → Chat) *(2026.12.3)*, it also finds words inside messages. Narrow
the message results with the chips above them: **Has link**, **When** (past week,
month or year), **Network** and **From** (who sent it) *(2026.12.16)*.

**Recent searches** *(2026.12.33)*. Tap the empty search box (Ctrl+K on a computer) to see your
last 8 searches, and tap one to run it again. A search is kept once you open a result or press
Enter. **✕** removes one, **Clear all** removes them all. They stay on this device, and signing
out clears them.

**Pinned chats** show as a row of pictures at the top. Drag to reorder. A new
message shows as a bubble over the picture (turn that off in Settings → Appearance *(2026.12.12)*).

**A red (!) before the preview** *(2026.12.25)* means your newest message in that chat was not
sent: either it never left this device, or the network refused it (e.g. "Your
message was not bridged"). It stays, even after others reply, until a newer message
of yours goes out or the network delivers it after all. You also get a **Not sent**
notification (not while that chat is open on screen). Open the chat to send it again:
- **Retry** sends it again on the same network.
- **Send on Slack** (or their other network) *(2026.12.28)* shows for a merged contact, to get
  it to them another way.

**Sharing your location** (+ → Share location) goes as a map link on networks that can't carry a
location, such as texts, Slack and Messenger *(2026.12.34)*.

**Swipe a chat** (on phones) *(2026.12.9)*:
- Swipe right: **Call** (when the contact has a phone number), **Mute/Unmute**,
  **Read/Unread**.
- Swipe left: **Pin/Unpin**, **Archive/Unarchive**.

**Long-press a chat** (right-click on a computer) for everything else. Since
*(2026.12.27)* the menu is shorter, with four submenus (marked **›**). The same
submenus are in the ⋮ menu inside a chat.
- **Pin**, **Mark as unread**
- **Archive**: hides the chat until a new message arrives
- **Read unread aloud** (Android, when something is unread)
- **Edit contact…**: see [Merged contacts](#merged-contacts)
- **Notifications ›**
  - **Mute**
  - **Always notify** *(2026.12.27)*: this person or chat gets through Do Not Disturb,
    quiet hours and *Only pinned chats*, on all your devices
    (see [Notifications](#notifications))
  - **Notification sound…** *(2026.12.27)*: their own sound, on this device (Android
    and Windows)
  - **Auto-read this chat aloud** (Android): reads new messages as they arrive
- **Remind or snooze ›**
  - **Remind me…**: keeps the chat where it is and notifies you at a time you pick *(2026.12.4)*
  - **Snooze…**: archives it until a time you pick, then brings it back as unread
- **Organize ›**
  - **Add tag / Remove tag**: your own labels, e.g. "Banks" or "Family"
  - **Set low priority**
  - **Add to space**: Matrix spaces, shown on the left rail
  - **Merge with…**: see [Merged contacts](#merged-contacts)
  - **Choose image… / Reset image**: your own picture for that chat
- **Block or leave ›**
  - **Block** just this chat, or on the network *(2026.12.6)*
  - **Block & report spam** and **Delete on <network>** *(2026.12.6)*, where the network
    allows it
  - **Leave**

**Archived and Blocked chats** are on the left rail, just under Chats.

**Profile picture menu** (top left): Incognito, Saved messages, Pause read aloud, your accounts.
- **Incognito** *(2026.12.4)*: opening chats no longer marks them read or sends read receipts.
- **Saved messages**: messages you saved, searchable *(2026.12.4)*.
- **Pause read aloud…** (Android, when read aloud is on) *(2026.12.29)*: for an hour, until
  tomorrow, or a time you pick. Tap it again to resume early.

**Message several chats** *(2026.12.4)*: from the new-chat (pencil) button, write once and send to
several chats.

**Left rail**: Chats, Archived, Blocked, one icon per connected network (tap it for just that network's chats, newest first, with the same long-press menu *(2026.12.25)*), your other spaces, and **+** to connect a network *(2026.12.10)*.

**Zoom**: pinch the chat list (or Ctrl + mouse wheel) to make text bigger or
smaller. Profile picture size *(2026.12.7)* is in Settings → Appearance.

## Folders: security codes, unknown senders and your own tags

Folders fold several chats into one row, so the main list stays short. Each folder
sits where its newest message would. It shows how many chats it holds and how many
are unread. Tap it to see its chats.
- Archive a whole folder *(2026.12.18)*: swipe it left → **Archive**, or long-press (right-click
  on a PC) → **Archive all**. A new message brings a chat back, as usual.
- Archive one chat inside the codes or unknown senders folder *(2026.12.18)*: open the folder,
  long-press the chat → **Archive**. **Block**, and **Block & report spam** where the
  network allows it, are there too *(2026.12.29)*.

**Security codes** *(2026.12.10)*. Texts with a login or verification code from short-code
numbers (like 72975) go into one *Security codes* row. The copy button copies the
newest code.
- Something in there that isn't a code sender? Open the folder, long-press it and
  choose **Not a code sender**.
- Turn the folder off in Settings → Chat → **Security codes folder**.
- Codes older than a day leave the list until the sender's next code *(2026.12.16)*. Search
  still finds them. Turn this off in Settings → Chat → **Hide codes after a day**.

**Unknown senders** *(2026.12.16)*. Chats from numbers that aren't in your contacts (the chat is
named by its number) go into one *Unknown senders* row. Reply to one and it moves
to the main list for good. Or open the folder, long-press it and choose **Known**.
Merged, tagged and pinned chats never go in. Turn it off in Settings → Chat →
**Unknown senders folder**.

**Promotions** *(2026.12.19)*. Texts from short-code numbers that aren't security codes (store
sales, delivery and bank alerts) go into one *Promotions* row. Something in there
you want in the main list? Open the folder, long-press it and choose **Not a
promotion**. Turn it off in Settings → Chat → **Promotions folder**.

**Your own tags.** Any tag can become a folder *(2026.12.11)*:
1. Long-press each chat → **Organize** → **Add tag** → e.g. "Banks".
2. Open the filter menu at the top and tap the folder icon next to "Banks".
   The tagged chats now show as one *Banks* row in All chats.
3. To undo, tap the folder icon again, or long-press the *Banks* row →
   **Show these chats in All chats**.

Tag folders are saved to your account, so all your devices show the same ones. The other
folders are switched on or off on each device.

## Inside a chat

- **Reply / react**: hover a message (or swipe it) for the reply and reaction bar.
  On a phone, long-press it for the reaction bar. Both offer your five most used
  reactions, the same on every device; press one again to take it back. The smiley
  button opens the full emoji list *(2026.12.29)*.
  Double-tap reacts, if turned on in Settings → Chat.
- **Reaction animations** *(2026.12.17)*: a reaction that just arrived (yours or theirs) pops on
  the message, with a few copies floating up. Turn it off in Settings → Chat →
  **Reaction animations**. Phones set to remove animations never show it.
- **Right-click or long-press a message**: copy, copy with timestamp, copy link,
  forward (to several chats at once *(2026.12.4)*), save, **Hide for me** *(2026.12.4)*
  (hidden on all your devices; bring them back from the chat menu).
- **Phone numbers** in messages are links *(2026.12.34)*: tap one to open it in your dialer.
- **Web links** open whole, including ones with parentheses or commas, and leave out the
  punctuation of the sentence around them *(2026.12.35)*.
- **Send later**: long-press the send button and pick a time. Your server sends it,
  even if your devices are off. In a chat with only you in it, it works as a reminder: you get
  a notification with your note when it arrives *(2026.12.33)*.
- **Drafts** follow you between devices.
- **Encryption**: a lock on a chat means only its members can read it. Set up
  **Chat backup** in Settings so a new device can read old messages.
- **Stickers**: add your own in Settings → Chat → **Custom emojis and stickers**,
  then send them from the emoji button in any chat.
- **Snippets** *(2026.12.16)*: saved replies. Add them in Settings → Chat → **Snippets**, e.g.
  `addr` = your address. Then type `;addr` and a space in any chat and it turns
  into the saved text. Snippets sync between your devices.
- **Offline**: messages typed without a connection are sent when you're back.
- **Voice messages**: hold the mic to record. Tap **Transcribe** to read one.
- **Photos, files and links** (⋮ → **Search**): tabs for messages, photos and
  videos, files, and links *(2026.12.16)*. In a merged contact they cover all of that person's
  networks *(2026.12.16)*.
- **Catch me up** (⋮ menu) *(2026.12.16)*: a short summary of what you missed (the unread
  messages, or the last 40), plus suggested replies. Tap one to put it in the box,
  then edit or send it.
- **Translate** *(2026.12.16)*: long-press a message → ⋮ → **Translate** into your phone's or
  PC's language.
- Catch me up and Translate use your server's AI (needs the
  [server add-on](../server-addon/README.md) with Ollama). The messages go to your
  server for that, decrypted; nothing is kept. You're asked once before the first use.
  The first answer after a while can take up to a minute while the AI starts up.
- **GIFs**: the GIF tab in the emoji panel.
- **Links** are recognized even without "http" *(2026.12.9)*, and show a preview card.
- **Spoiler** *(2026.12.20)*: send a picture or video blurred until it's tapped.
- **Ticks**: sent, delivered and read, for networks that report it. Tap for who read it.
- **Call** *(2026.12.9)*: in a one-to-one chat with a phone number, the phone icon at the top
  calls them with your phone's normal dialer.
- **Network pill**: in a merged chat, the pill at the top shows which network your
  reply goes out on. Tap to choose another. When they write to you on a different
  network, the pill switches to it by itself *(2026.12.28)*, but not while you have
  something typed or are replying to a message. Opening the chat also starts on the
  network they last wrote on, even from another network's view *(2026.12.29)*.

## Merged contacts

One person often reaches you on several networks. Merging shows them as one chat.

- Long-press a chat → **Organize** → **Merge with…** and pick their other chats, or a network contact
  you have no chat with yet *(2026.12.8)*.
- **Possible merges** *(2026.12.16)*: when the same name or phone number shows up on two
  networks (say texts and Facebook), a *Possible merges* row appears above the
  chat list. Tap it, then **Merge**, or **Not the same** to stop suggesting that pair.
- Messages from all of them appear in one timeline. Replies go out on the network in
  the pill at the top of the chat.
- **Edit contact…** (long-press the chat, or the ⋮ menu inside it) shows their networks, phone number, last message and a note, and a **Pronounce as** spelling that read aloud uses for their name *(2026.12.22)*.
  The note and spelling sync between your devices. Edit the merge from there (add, remove, rename).
  In the ⋮ menu since *(2026.12.13)*.
- Only merge chats with the same person. To group different people (banks,
  stores…), use a [tag folder](#folders-security-codes-unknown-senders-and-your-own-tags).

## Networks

**Settings → Networks** *(2026.12.6)* connects your other accounts: WhatsApp, Google Messages,
Messenger, Instagram, Signal, Telegram, Discord, Slack, LinkedIn, X, Bluesky and more
(whatever your server has bridges for).

- Tap a network → **Connect**, then follow the steps: scan a QR code, type a code,
  or sign in on the network's own page.
- If the network sends you a code and it arrives in LegacyChat, a **Use code** button
  appears on the sign-in page, so you don't have to leave it *(2026.12.29)*. WhatsApp only
  shows its security codes in the WhatsApp app, so pick a text message or email instead.
- Tap a connected network to see its status, sign it out, or open its help.
- Connection problems show as a warning on the chat list.
- When a network signs you out, a notification with a **Reconnect** button takes you to
  Settings → Networks *(2026.12.29)*. It waits for quiet hours to end, and needs LegacyChat
  running (in the background is fine).
- When a network first connects, it copies in recent history. Old messages don't
  notify you or jump chats to the top.

**Group chats on a network** *(2026.12.35)*: New chat → **Create group**, then pick people from one
network. Pick text contacts and it is a group text.

- Works on Google Messages, WhatsApp, Signal, Telegram, Facebook, Instagram, LinkedIn, Slack,
  Discord and Google Voice (type the numbers there; it has no contact list). Signal, Telegram and
  LinkedIn groups need a name.
- **Add people** to a group text: open the chat's details → **Add people**. SMS groups can't gain
  people, so this starts a new group with everyone in it. The old chat stays, and each links to
  the other.
- Your server needs the LegacyChat add-on from the same version or newer.

## Android home-screen widget

Long-press your home screen → **Widgets** → LegacyChat. There are two:

- **LegacyChat pinned pictures** *(2026.12.17)*: your pinned chats' profile pictures in a row, a
  blue dot on unread ones. Make it wider for more pictures, taller for more rows.
- **LegacyChat pinned chats** *(2026.12.16)*: a list of names (unread ones bold with a dot) and how
  many chats are unread. Tap the title to open LegacyChat.

Tap a chat to open it. Both update whenever LegacyChat syncs. If one says "Open
LegacyChat once", do that.

## Texts (SMS) on Android

**Texts** (in Settings → Networks) *(2026.12.6)* relays the texts on your Android phone into
LegacyChat, so you can read and answer them on your computer too.
- If your phone's texting app is Google Messages, LegacyChat suggests connecting **Google Messages** instead: it keeps RCS (typing dots, read receipts, full-size photos). You can still continue with Texts. *(2026.12.23)*
- Give it permission for SMS, contacts and phone when asked.
- Names come from your phone's contacts.
- **Blocked numbers** shows and edits your phone's block list.

**Make LegacyChat this phone's texting app** *(2026.12.9)* (optional, in the Texts network's
menu). LegacyChat then receives and sends texts and picture messages itself,
instead of another texting app.
- RCS (chat features from Google Messages) is off while LegacyChat is the texting app.
- Texts you read in LegacyChat, on any device, are marked read on the phone too *(2026.12.15)*.
  Texts read in another texting app on the phone are marked read in LegacyChat.
- To switch back, choose **Choose another texting app** in the same menu. Your
  texts stay on the phone.

**"Your phone isn't sending texts"** *(2026.12.28)*: your phone took a text from LegacyChat
but never said it went out. Turn airplane mode on and off, or restart the phone; the
message goes away once a text is sent. If the phone sends the stuck text after all,
its *Not sent* changes to sent, so **Retry** asks first: they could get it twice.

**Offline texts** (Settings → Chat): with no data connection, shows and sends texts
straight from the phone. Their notifications clear once you read the chat
*(2026.12.29)*.

## Notifications

- Android push works without installing anything else *(2026.12.1)*.
- "New message in LegacyChat" instead of the text means the message's key hadn't reached
  the phone yet; the alert now waits up to 4 seconds for it *(2026.12.29)*.
- A picture or file sent with a message shows that message in the alert, not just
  "sent a picture" *(2026.12.29)*.
- **Reply** and **Mark as read** right from the notification. Login codes get a
  **Copy code** button.
- **Quick-reply popup** *(2026.12.6)*: new messages pop up over other apps.
- **Read new messages aloud** (Android), for every chat or just the ones you pick.
  - **Say who sent it** *(2026.12.21)*: turn off to hear just the message.
  - **Say the chat name** *(2026.12.21)*: turn off to hear only the sender's name in group
    chats, without "in <chat name>".
  - Names *(2026.12.22)*: read aloud uses **Pronounce as** from Edit contact, else the
    **Phonetic name** of the matching phone contact (Samsung Contacts: edit the
    contact, tap the arrow next to the name).
    Reactions and "sent a picture" use it too, and don't repeat a name that was just
    said *(2026.12.29)*.
  - Web links are read as just the website ("link to facebook dot com") *(2026.12.24)*,
    with the dots said out loud *(2026.12.30)*.
  - Pictures and files with a caption are read as just the caption, without the icon's
    name ("framed picture") *(2026.12.30)*.
  - **Stop reading** *(2026.12.29)*, on the message's notification, silences it and anything
    waiting behind it. Opening that chat, tapping **Mark as read** or dismissing the
    notification (on your watch too) stops that chat only.
    It takes the place of **Mute** there; mute the chat from its menu instead.
  - **Only with headphones connected** *(2026.12.29)*: never reads out loud on the phone's
    speaker. Hearing aids, earbuds, a car and Bluetooth speakers count as headphones; a watch
    doesn't. Taking your headphones off mid-message always stops the reading.
  - **Pause read aloud** *(2026.12.29)*: for a while, here or from your profile picture menu.
  - Music and audiobooks pause while a message is read, then carry on *(2026.12.29)*. Press
    play on your headphones or hearing aids to skip the message and go back to them.
  - New messages are not read aloud while the phone is in **Do Not Disturb** *(2026.12.25)*,
    unless **Read aloud during Do Not Disturb** is on. Chats you mark **Priority** are
    still read in Do Not Disturb's priority mode: long-press one of the chat's
    notifications → **Priority**.
- **Sound per network** *(2026.12.4)*: a different sound for WhatsApp, texts, Slack, and so on.
- **Always notify** *(2026.12.27)*: for people you never want to miss. Long-press their
  chat → **Notifications** → **Always notify**. It covers every network of a merged contact and all your
  devices.
  - On Android, the first time, allow LegacyChat under Do Not Disturb access. Each
    phone needs that once. Do Not Disturb set to total silence still blocks everything.
  - On Windows, Windows may ask whether LegacyChat can send important notifications.
  - New messages from them are also read aloud during Do Not Disturb, if you have
    their messages read aloud.
  - Muted chats stay muted, and **Notifications on this device** still turns off
    everything.
  - See, add or remove everyone at once in Settings → Notifications → **Always
    notify** *(2026.12.28)*. On Android it also warns you when a phone hasn't allowed
    Do Not Disturb access yet.
- **Notification sound…** *(2026.12.27)*: long-press a chat → **Notifications** →
  **Notification sound…** to give that person their own sound. Without one, they use their network's sound.
- **The chat you have open** doesn't notify you, and is marked read when you are scrolled
  to the bottom. On a computer that needs LegacyChat to be the window you are working in,
  with keyboard or mouse use in the last 2 minutes. Otherwise you get the notification
  and the chat stays unread until you click into it. *(2026.12.28; before that, an open
  chat was also marked read while you worked in another window)*
- **Keyword alerts**: be notified when a word appears in any chat.
- **Quiet hours on this device**.
- **Only pinned chats on this device** *(2026.12.16)*: only your pinned chats make a sound;
  everything else waits silently in the list. Mentions and keyword alerts still
  come through.
- **Notifications on this device**: turn them off here without affecting your
  other devices.
- **Notifications for old messages** *(2026.12.1)*: how old a message can be and still notify.
  Bridges copy in history as new messages; this keeps them quiet.
  Before 2026.12.26 this was in Settings → Chat.

Always notify, keyword alerts and the rules below them apply to all your devices. Everything else on
the Notifications page is for this device only.

## Settings, page by page

Each group of settings says where it applies *(2026.12.26)*:
- **This device**: only the phone or computer you are holding. Set it again on your
  other devices if you want the same there.
- **All your devices**: saved to your account, so it changes everywhere you are signed in.

**Networks**: see [Networks](#networks). All your devices.

**Notifications**: see [Notifications](#notifications).

**Appearance** (called *Change your style* before 2026.12.26)
- *This device*: light/dark/system theme, **App icon** color (Android) *(2026.12.4)*, font size, the color of
  your messages, and the received-message and chat background colors *(2026.12.6)*.
- *All your devices*: **Wallpaper**, with its opacity and blur.
- *This device*, chat list:
  - **Line between chats** *(2026.12.12)*: a thin line between rows in the chat list (on by default)
  - **Shade every other chat** *(2026.12.12)*: alternate row backgrounds (off by default)
  - **Message preview on pinned chats** *(2026.12.12)*: the bubble with the newest message over a
    pinned chat; turn it off to see just a bold name and a dot
  - **Profile picture size** *(2026.12.7)*: makes the pictures bigger or smaller everywhere in the
    chat list: rows, pinned chats, folders and the network icons on the left rail

**Chat**
- *This device*, chat list: **Show unread message counts** (off shows a bold dot
  instead), **Security codes folder** *(2026.12.10)*, **Hide codes after a day** *(2026.12.16)*,
  **Unknown senders folder** *(2026.12.16)* and **Promotions folder** *(2026.12.19)*
  (see [Folders](#folders-security-codes-unknown-senders-and-your-own-tags))
- *This device*, messages: **Link previews** *(2026.12.1)*, **formatted messages**, **thumbnails**,
  **autoplay images**, **Reaction animations** *(2026.12.17)*, **hide deleted messages**, **hide
  unknown message formats**
- *This device*, writing and gestures: **Send on Enter**, **swipe to reply**,
  **double-tap to react**
- *All your devices*, saved on your account:
  - **Snippets** *(2026.12.16)*: your saved replies (see [Inside a chat](#inside-a-chat))
  - **Custom emojis and stickers**
  - **Private message search** *(2026.12.3)*: your devices build a search index; the server only
    stores scrambled tokens and can't read your messages.
- *This device*, sync and privacy:
  - **Stay up to date in the background** (phones, on by default) *(2026.12.18)*: the chat
    list is current the moment you open it. Android only lets LegacyChat update when a
    notification comes in, so that's when it catches up *(2026.12.30)*; muted chats and
    messages you sent from another device can still take a second. Turn it off to save a
    little battery and data. On Android 13 and newer, LegacyChat's card in recent apps is
    blank, so you never see an old chat list on opening *(2026.12.31)*.
  - **Offline texts** (Android)
  - **Keep drafts, saved text and notes on the server** *(2026.12.1)*: they sync between devices,
    but are stored unencrypted.
  - **Trust bridge bots automatically** *(2026.12.1)*: skips the key check for your server's bridge bots
- *This device*, desktop app: **Start with Windows**, **Start minimized**, **Close
  button hides to tray** *(2026.12.1)*, **AI assistant access (MCP)** *(2026.12.5)*
- *This device*, advanced: **GIF search key (KLIPY)**, only needed if your server
  doesn't provide GIF search

**Security**
- *This device*: typing notifications, read receipts, crash reports, app lock (PIN, pattern or
  fingerprint), which devices to share keys with.
  - **App lock** (phones): turn on **Use app lock** and choose a 6-digit PIN or a pattern
    *(2026.12.33)*, then **Unlock with biometric authentication** to use your fingerprint. The
    app locks each time you leave it.
    - With the lock on, notifications only say *New message in LegacyChat*: no name, text,
      picture or **Reply** button, and no quick-reply popup *(2026.12.33)*. That goes for a
      watch too.
    - Still shown: who is calling, and the names on the home-screen widgets if you added one.
      Reading aloud still reads messages if you turned it on.
    - There is no way to reset a forgotten PIN or pattern: you'd have to clear the app's data
      and sign in again, so keep your recovery key (**Chat backup**) somewhere safe.
- *All your devices*: blocked users, your public key, password.

**Devices**: your signed-in devices; sign out ones you don't use.

**Chat backup**: keeps your encrypted messages readable on new devices. Keep the
recovery key somewhere safe.

**Clear cache and resync**: fixes stale chat previews on this device. You stay signed in.

**Check for updates** *(2026.12.1)*: the app also tells you when a new version is out.

## Windows

- Lives in the tray; closing the window keeps it running (if set).
- Read a message on your phone or another computer, and its notification disappears here
  too *(2026.12.31)*.
- Click a notification after LegacyChat was closed, and it starts again *(2026.12.31)*.
- **Ctrl+Enter** always sends, even with **Send on Enter** off *(2026.12.31)*.
- **Ctrl+K** searches, **Alt+Up / Alt+Down** jumps to the next unread chat.
- Spell check with suggestions (right-click the misspelled word).
- **Pop out** (⋮ menu in a chat) *(2026.12.16)*: LegacyChat shrinks to a small window with just
  that chat, kept on top of other windows in the corner where it was. **Back to
  full size** in the same menu puts it back.

## Troubleshooting

- **A chat shows an old preview or a missing message**: Settings → Clear cache and
  resync.
- **"Unable to decrypt"**: make sure Chat backup is set up; messages usually fix
  themselves once your other device shares keys.
- **A network stopped working**: Settings → Networks shows its status; reconnect it.
- **Texts aren't coming in**: check the Texts network is connected and the app's SMS
  permission is still allowed in Android settings.
- Still stuck? **Settings → Report a problem or idea**.
