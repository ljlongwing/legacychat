# LegacyChat server add-on

Optional extras a Matrix homeserver can offer [LegacyChat](../README.md) users.
LegacyChat asks the server what it offers (`GET /_lj/status`) and hides
everything that isn't there, so the add-on is never required.

| Feature | What users get | Needs |
|---|---|---|
| **Private message search** | Search the text of all their messages, encrypted chats included | Postgres |
| **Transcribe** | A Transcribe button on voice messages | a [Wyoming faster-whisper](https://github.com/rhasspy/wyoming-faster-whisper) server (`WHISPER_ADDR`) |
| **Catch me up, Translate** | A chat summary with suggested replies; translate a message | an [Ollama](https://ollama.com) server (`OLLAMA_URL`, optional `OLLAMA_MODEL`, default `qwen3.5:9b`) |
| **GIF search** | The GIFs tab without each user getting a key | a [KLIPY](https://klipy.com/) API key (`KLIPY_API_KEY`) |
| **Networks** | Settings → Networks: connect WhatsApp, Telegram, Google Messages… with QR codes, codes and a built-in sign-in page instead of chatting with a bridge bot | [mautrix](https://github.com/mautrix) bridges (bridgev2) with `provisioning.allow_matrix_auth: true` (`BRIDGES`) |
| **Sign-in browser** | Web version only: networks that sign in with a web page (LinkedIn, Slack, Google…) open it in a browser on the server, streamed into LegacyChat (the apps have their own) | the `signin-browser` and `signin-socat` containers (`SIGNIN_VIEW`, `SIGNIN_CDP`); WebSockets through your reverse proxy on `/_lj/` |

Any user of the homeserver can use it: every request carries the user's own
Matrix access token, which the add-on checks with the homeserver.

### Optional: signed-out warnings and contact numbers

The add-on can't see these two, so a small script sends them to LegacyChat:

- a red dot on a network that got signed out
- the phone numbers of Google Messages and Google Voice contacts

[extras/bridge_info.py](extras/bridge_info.py) runs from cron on the Docker host of
your bridges. Its settings are described at the top of the file. Try it with
`--dry-run` first: that only prints what it would send.

### Optional: modified bridges

LegacyChat works with the original mautrix bridges. Muting a Google Messages chat,
marking it unread, resending a failed text and the list of blocked numbers need
[our version of that bridge](https://github.com/ljlongwing/mautrix-gmessages/tree/legacychat).

## How private search keeps messages private

Encrypted messages can't be searched on the server, because the server can't
read them, and the add-on never gets the keys to do so. Instead:

1. Each user's devices derive a **search key** from the user's key-backup
   secret, which their verified devices have and the server never does.
2. When a device decrypts a message, it splits the text into words, word starts
   and 3-letter pieces (so "milk" also finds "milkshake"), turns each piece into
   a token with a keyed hash (HMAC-SHA256 with the search key), and sends only
   the tokens and the message ID to the add-on.
3. A search sends the tokens of its words; the add-on returns the IDs of
   messages that have all of them. The device fetches and decrypts those
   messages and checks they really contain the words.

The add-on stores tokens and message IDs, kept separate per user, plus a
fingerprint telling which key an index was built with. Without the key a
token can't be turned back into a word, and the same word gives different
tokens for different users.

**What the operator can still learn:** which of a user's messages share words,
how often each (scrambled) word appears, and when the user searches. With
enough messages, frequency analysis could let someone guess very common words.
LegacyChat tells users this in Settings.

**Transcribe is not private in the same way:** the voice message's audio is
sent to the add-on and the Whisper server, so the operator could listen to it.
The same goes for **Catch me up** and **Translate**: the messages go to the
Ollama server. Nothing is stored, and LegacyChat asks before the first use.

**Building the index:** desktop apps (Windows, Linux) work through each chat's
history, newest chats first, and share their position through the add-on, so
another device carries on where one stopped. Phones only index new messages.
Storage is about 6 KB per indexed message.

## Setup

1. **Database.** Create a database and role, e.g. in your homeserver's Postgres:

   ```sql
   CREATE ROLE legacychat LOGIN PASSWORD '...';
   CREATE DATABASE legacychat OWNER legacychat;
   ```

   The add-on creates its tables on start.

2. **Build and run** (Docker):

   ```sh
   docker build -t legacychat-addon server-addon/
   ```

   then use [docker-compose.example.yml](docker-compose.example.yml), setting
   `HOMESERVER_URL`, `DATABASE_URL` and, if wanted, `WHISPER_ADDR`, `OLLAMA_URL`,
   `KLIPY_API_KEY` and `BRIDGES` (`name=http://bridge:port`, comma-separated:
   each bridge's appservice address as the add-on reaches it). Without Docker: `go build` (Go 1.26+) and install `ffmpeg`
   for Transcribe.

3. **Reverse proxy.** Route `/_lj/` on your homeserver's client hostname (the
   one users sign in to) to the add-on, before the homeserver. Allow request
   bodies of a few MB (voice messages, index uploads). nginx:

   ```nginx
   location /_lj/ {
       proxy_pass http://127.0.0.1:8089;
       client_max_body_size 32m;
   }
   ```

   Caddy: `handle /_lj/* { reverse_proxy 127.0.0.1:8089 }` before the
   homeserver's `reverse_proxy`.

4. **Check it.** With any user's access token:

   ```sh
   curl -H "Authorization: Bearer $TOKEN" https://matrix.example.org/_lj/status
   # {"features":["bindex","transcribe","gifs"]}
   ```

   Users get the new features the next time LegacyChat starts. Settings →
   Chat → LegacyChat shows how far each device's search index is.

## Homeserver settings LegacyChat can use

Not part of the add-on, plain Synapse configuration (`homeserver.yaml`):

```yaml
# "Send later": the server holds scheduled messages (MSC4140), here up to a year.
max_event_delay_duration: 365d

# App badge counts unread messages, not chats with unread messages.
push:
  group_unread_count_by_room: false
```

## API

See the comment at the top of [bindex.go](bindex.go) for the search endpoints,
[transcribe.go](transcribe.go), [gifs.go](gifs.go) and [bridges.go](bridges.go) for the others.
