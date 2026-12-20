# GMSupabase guide

Every function, with what it does and what it gives back. Plain GML: add the scripts `GMSupabase`, `GMSupabase_auth`, `GMSupabase_db`, `GMSupabase_realtime`, `GMSupabase_storage`, `GMSupabase_crypto` and the object `obj_supabase` to your game (or import the local package). Nothing else is needed.

- [Start](#start)
- [Results and errors](#results-and-errors)
- [Players (Auth)](#players-auth)
- [OAuth sign-in](#oauth-sign-in)
- [Database](#database)
- [Realtime](#realtime)
- [Storage](#storage)
- [Edge Functions](#edge-functions)
- [Helpers](#helpers)
- [Setting up your project](#setting-up-your-project)
- [Security](#security)
- [Platform notes](#platform-notes)

## Start

```gml
supabase_init("https://<project>.supabase.co", "sb_publishable_...");
```

| Function | |
|---|---|
| `supabase_init(url, key, [options])` | Connects. `key` is the project's **publishable** key (or the older **anon** key). The secret / service_role key is refused: never put it in a game. http:// works only for this computer and private networks (a local Supabase). Loads the saved session. Returns false on a mistake. |
| `supabase_shutdown()` | Stops requests, Realtime and timers. No callback comes after it. The saved session stays. |
| `supabase_is_ready()` | true after `supabase_init`. |
| `supabase_get_last_error()` | Why the last call returned false (or undefined / "" / -1). |
| `supabase_get_version()` | "1.0.0". |
| `supabase_get_url()` | The project's address. |

`new SupabaseOptions()` fields:

| Field | Default | |
|---|---|---|
| `save_session` | true | Keep the player signed in between runs (file `save_file` in the save area; localStorage on the web). |
| `save_file` | "supabase_session.json" | |
| `auto_refresh` | true | Renew the access token a minute before it runs out, and once when the server says it has run out. |
| `timeout_seconds` | 20 | How long to wait for an answer (uploads and downloads: 6 times as long). |
| `schema` | "public" | The schema for `supabase_from` and `supabase_rpc`. |
| `heartbeat_seconds` | 25 | Realtime heartbeat. |
| `reconnect_seconds` | [1, 2, 5, 10] | Realtime: waits between tries after a lost connection; the last repeats. |
| `debug` | false | `show_debug_message` for each request and Realtime message. |

## Results and errors

Every call that asks the server takes a callback, called **once** with a `SupabaseResult`:

| Field | |
|---|---|
| `ok` | true when it worked. |
| `error` | `SupabaseError.None`, `NotReady`, `BadArgument`, `Network` (no connection), `Timeout`, `Http` (the server said no), `BadAnswer`, `NoSession` (the session ended), `Cancelled`. |
| `status` | HTTP code, 0 without an answer. |
| `code` | The server's own code: PostgREST / Postgres (`"23505"` duplicate, `"42501"` refused by Row Level Security, `"PGRST116"` not one row), Auth (`"invalid_credentials"`, `"user_already_exists"`), Storage. |
| `message` | For your log, not for players. |
| `data` | The answer as structs and arrays. |
| `text` | The answer as text. |
| `count` | Row count (with `.count()`), else -1. |
| `session`, `user` | Auth calls. |
| `url` | Signed URLs. |
| `file` | `supabase_storage_download`: where the file was saved. |

A function returns false when nothing was sent (a wrong argument, no `supabase_init`): then no callback comes, and `supabase_get_last_error()` says why. Callbacks can be `undefined` where you don't need the answer.

## Players (Auth)

| Function | |
|---|---|
| `supabase_auth_sign_in_anonymously(callback, [data])` | A player at once, no e-mail. Turn on anonymous sign-ins in the project. `data` = user_metadata. |
| `supabase_auth_sign_up(email, password, callback, [data], [redirect_to])` | New player. When the project wants e-mails confirmed, `result.session` is undefined until the link is clicked. |
| `supabase_auth_sign_in_with_password(email, password, callback)` | Sign in. A wrong password: `code` "invalid_credentials". |
| `supabase_auth_sign_in_with_otp(email, callback, [create_user], [redirect_to])` | Sends an e-mail with a code and a link. |
| `supabase_auth_verify_otp(email, code, callback, [type])` | Signs in with the code. `type` "email" (default), "signup", "recovery", "email_change", "invite". |
| `supabase_auth_reset_password(email, callback, [redirect_to])` | Sends the e-mail to choose a new password. |
| `supabase_auth_sign_out([callback], [scope])` | Forgets the session here at once. `scope` "local" (default), "global" (every device), "others". |
| `supabase_auth_refresh_session([callback])` | A new access token now (automatic with `auto_refresh`). |
| `supabase_auth_get_user(callback)` | Asks the server for the player (`result.user`); updates the saved one. |
| `supabase_auth_update_user(changes, callback)` | `{ email, password, data, phone }`. An anonymous player who gets an e-mail (and then a password) keeps the account. |
| `supabase_auth_set_session(access_token, refresh_token, callback)` | Use tokens from elsewhere (your own secure storage, another sign-in flow). The refresh token is checked with the server. |
| `supabase_auth_get_session()` | The `SupabaseSession` or undefined: `access_token`, `refresh_token`, `expires_at` (seconds since 1970), `expires_in`, `user`, `provider_token`. |
| `supabase_auth_is_signed_in()` | |
| `supabase_auth_get_user_id()` | The player's UUID, or "". |
| `supabase_auth_is_anonymous()` | |
| `supabase_auth_on_change(callback)` | `callback(event, session)`: "INITIAL_SESSION" (at once), "SIGNED_IN", "SIGNED_OUT", "TOKEN_REFRESHED", "USER_UPDATED". Returns an id. |
| `supabase_auth_off_change(id)` | |

When the refresh token is no longer valid (signed out on another device, too old), the session ends here too: "SIGNED_OUT", and the waiting request is sent again without the player. Without a connection the session is kept and renewal is tried again.

## OAuth sign-in

Google, GitHub, Discord, Apple, Twitch... with PKCE (the code is useless without the verifier this game keeps).

| Function | |
|---|---|
| `supabase_auth_sign_in_with_oauth(provider, callback, [options])` | One call. **Windows, macOS, Linux:** opens the browser and catches its way back on `http://localhost:54400/callback` (add it to the project's Redirect URLs), then signs in. **HTML5:** the page goes to the provider and comes back with `?code=`; call `supabase_auth_handle_redirect` at start. **Android, iOS:** give `redirect_to` a deep link of your game and pass the code to `supabase_auth_exchange_code`. Options: `{ redirect_to, scopes, port, wait_seconds }`. |
| `supabase_auth_oauth_url(provider, redirect_to, [scopes])` | Only the address, to open yourself. |
| `supabase_auth_exchange_code(code, callback)` | Finishes with the `code` from the redirect. |
| `supabase_auth_handle_redirect(callback)` | HTML5: finishes a sign-in when the page came back from the provider. Returns false when it didn't. |

GameMaker has no deep links of its own on phones: use an extension for that, or an e-mail / anonymous sign-in there.

## Database

```gml
supabase_from("scores").select("name,points").eq("level", "forest").order("points", false).limit(10).run(function(_r) {
    if (_r.ok) for (var i = 0; i < array_length(_r.data); i++) show_debug_message(_r.data[i].name);
});
supabase_from("scores").insert({ name: "Ana", points: 120 }).run();
supabase_from("scores").update({ points: 130 }).eq("id", 7).run();
supabase_from("scores").delete_rows().eq("id", 7).run();
supabase_rpc("add_numbers", { a: 2, b: 3 }, function(_r) { show_debug_message(_r.data); });   // 5
```

| Function | |
|---|---|
| `supabase_from(table)` | Starts a query. Chain, then `.run([callback])`. A query runs once. |
| `supabase_rpc(name, args, callback)` | Calls a database function (`args` a struct of arguments by name). |
| `supabase_from_rpc(name, [args])` | A function that returns rows, as a query (filters, order, limit work on its rows). |

What to do (one of): `.select([columns])` (default; after insert/update/upsert/delete it asks for the changed rows back), `.insert(row or array)`, `.upsert(rows, [on_conflict], [ignore_duplicates])`, `.update(changes)`, `.delete_rows()`. Update and delete need a filter (use `.gte("id", 0)` to mean every row).

Filters: `.eq .neq .gt .gte .lt .lte (column, value)`, `.like .ilike (column, pattern)` with `%`, `.is_(column, undefined/true/false)`, `.in_(column, array)`, `.contains .contained_by .overlaps (column, array or struct)`, `.text_search(column, query, [type], [config])`, `.match(struct)`, `.not_(column, operator, value)`, `.or_("points.gt.100,name.eq.Ana")`, `.filter(column, operator, value)`. Columns may be JSON paths (`"data->>hero"`).

Shape: `.order(column, [ascending], [nulls_first])`, `.limit(n)`, `.range(from, to)` (both included, from 0), `.single()` (data is one struct, an error unless exactly one row), `.maybe_single()` (one struct or undefined), `.count([kind], [head])` (`result.count`; head: the count alone), `.schema(name)`.

The names `in_`, `is_`, `not_`, `or_`, `delete_rows` have their odd spelling because `in`, `not`, `or` and `delete` are GML words.

**Numbers:** the library writes JSON itself (`supabase_json_stringify`): GameMaker's `json_stringify` writes whole numbers as `2.0`, which Postgres refuses for integer columns. Ids above 2^53 lose digits in GML: use `bigint` ids below that (identity columns are) or `uuid`.

**Column names on the web:** in GameMaker's HTML5 export a struct field named after a built-in variable (`score`, `health`, `lives`, `x`, `y`, `speed`, `direction`...) reads wrong. Don't give columns those names (the demo uses `points`).

## Realtime

```gml
var ch = supabase_channel("room-1");
supabase_channel_on_broadcast(ch, "move", function(_payload, _event) { ... });
supabase_channel_on_presence(ch, function(_event, _data) { if (_event == "sync") ... });
supabase_channel_on_postgres_changes(ch, "INSERT", "public", "scores", "", function(_change) { ... });
supabase_channel_subscribe(ch, function(_status, _message) { show_debug_message(_status); });
supabase_channel_track(ch, { nick: "Ana" });
supabase_channel_send(ch, "move", { px: 10, py: 20 });
```

| Function | |
|---|---|
| `supabase_channel(name, [options])` | A channel (the same name gives the same channel). `new SupabaseChannelOptions()`: `receive_own` (get own broadcasts), `ack` (the server confirms each send), `presence_key`, `private` (only players the project's Realtime rules allow). |
| `supabase_channel_on_broadcast(ch, event, callback)` | `callback(payload, event)`; event "*" for all. |
| `supabase_channel_on_postgres_changes(ch, event, schema, table, filter, callback)` | `callback(change)`: `{ type, schema, table, record, old_record, commit_timestamp, errors }`. `event` "INSERT", "UPDATE", "DELETE", "*". `filter` "" or one PostgREST filter such as `"level=eq.forest"`. Before subscribe. The table must be in the `supabase_realtime` publication; only rows the player may read arrive. `old_record` has every column only with `replica identity full`. |
| `supabase_channel_on_presence(ch, callback)` | `callback(event, data)`: "sync" (everybody: struct key -> array of states), "join" / "leave" (`{ key, states }`). |
| `supabase_channel_on_status(ch, callback)` | `callback(status, message)`: "SUBSCRIBED", "CHANNEL_ERROR", "TIMED_OUT", "CLOSED". Comes again after every reconnection. |
| `supabase_channel_subscribe(ch, [callback])` | Joins (opens the WebSocket when needed). |
| `supabase_channel_send(ch, event, payload, [callback])` | Broadcast. Joined: over the WebSocket; not joined: over HTTP. |
| `supabase_channel_track(ch, state)` / `supabase_channel_untrack(ch)` | Presence. Track before or after joining; sent again after a reconnection. |
| `supabase_channel_get_presence(ch)` | Everybody now. |
| `supabase_channel_get_state(ch)` | "closed", "joining", "joined", "errored". |
| `supabase_channel_unsubscribe(ch)` | Leaves and forgets it. The last one closes the WebSocket. |
| `supabase_remove_all_channels()` | |
| `supabase_realtime_is_connected()` | |
| `supabase_realtime_get_channels()` | |
| `supabase_realtime_disconnect()` / `supabase_realtime_connect()` | Close the WebSocket now (channels stay) / open it again and join them. |

A lost connection (no heartbeat answer, a closed socket) comes back by itself and joins the channels again. After a sign-in or a new token the channels get the new token, so Row Level Security sees the right player.

## Storage

| Function | |
|---|---|
| `supabase_storage_upload(bucket, path, data, callback, [options])` | `data` a buffer (all of it) or a string. Options `{ content_type, upsert, cache_control }`. An existing file is an error without `upsert: true`. |
| `supabase_storage_upload_file(bucket, path, filename, callback, [options])` | From the save area or included files. |
| `supabase_storage_download(bucket, path, filename, callback, [public])` | Into the save area (`result.file`); read it with `buffer_load`. Private buckets: a signed address for 60 s is made first. |
| `supabase_storage_download_text(bucket, path, callback)` | `result.text`. |
| `supabase_storage_create_signed_url(bucket, path, seconds, callback, [download_name])` | `result.url`, for anybody, for a while. |
| `supabase_storage_create_signed_urls(bucket, paths, seconds, callback)` | `result.data`: array of `{ path, signedURL, error }`. |
| `supabase_storage_get_public_url(bucket, path)` | A public bucket's address (no request). |
| `supabase_storage_list(bucket, folder, callback, [options])` | `{ limit, offset, search, sort_by, ascending }`. Folders have `id` undefined. |
| `supabase_storage_remove(bucket, paths, callback)` | 1 to 100 paths, one request per file (Apple turns a DELETE with a body into a POST). One callback when all are done: `result.data` is what was removed, `ok` only if every file went. |
| `supabase_storage_move(bucket, from, to, callback)` / `supabase_storage_copy(...)` | |

Paths: no leading `/`, no `..`, no empty parts; each part is URL-encoded for you (spaces and accents are fine).

## Edge Functions

| Function | |
|---|---|
| `supabase_functions_invoke(name, body, callback, [method])` | `POST /functions/v1/<name>` with the player's token. `body` a struct/array (JSON), a string, or undefined. |

## Helpers

| Function | |
|---|---|
| `supabase_json_stringify(value)` | JSON with whole numbers as `2`. |
| `supabase_sha256_hex(text)`, `supabase_sha256_bytes(text)` | SHA-256 (UTF-8). |
| `supabase_base64url_encode_bytes(bytes)`, `supabase_base64url_decode_text(text)` | |
| `supabase_pkce_verifier()`, `supabase_pkce_challenge(verifier)` | |

## Setting up your project

`test_server/supabase/migrations/20261220000000_gmsupabase_test.sql` has everything the demo and the tests use: tables with Row Level Security, functions, the Realtime publication, Realtime rules for private channels, and two buckets with Storage policies. Run it in your project's SQL editor, or copy the parts you need. Turn on anonymous sign-ins (Authentication, Sign In / Providers) for "Play as guest".

## Security

- The publishable (or anon) key is public: anyone can read it from your game. **Row Level Security on every table and Storage policies on every bucket** are what protect the data. A table without RLS can be read and changed by anyone.
- Never put the secret / service_role key in a game. `supabase_init` refuses it.
- Players can change any value the game sends: check scores and money in the database (a function, a check constraint, an Edge Function), not in the game.
- The saved session (`save_file`) holds the refresh token in plain text in the game's save area, like a browser's localStorage. Set `save_session` false and keep the tokens yourself (for example in a secure-storage extension) with `supabase_auth_get_session` / `supabase_auth_set_session` if that matters for your game.
- http:// is refused except for this computer and private networks.

## Platform notes

- **Android** blocks plain http (also to a local Supabase); a real project uses https and needs nothing. The test APK allows it (`tools/windows/apk.ps1`).
- **HTML5:** the browser's rules apply: the project must allow your page's origin (Supabase allows all by default). Uploads and downloads go through the browser. `supabase_storage_download` saves into the browser's storage (what GameMaker calls files there) with `buffer_save`: read it back with `buffer_load` on every platform (text: `buffer_read(b, buffer_text)`), not with `file_text_*`, which sees the web copy's encoding.
- **OAuth on desktops** listens on port 54400 (`options.port`) for one sign-in, then stops.
- Apple's systems and Windows report a cut connection differently (see `docs/HANDOFF.md`); the library turns them all into `SupabaseError.Network` or `Timeout`.
