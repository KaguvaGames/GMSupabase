# Hand-over notes

## Layout

- `source/GMSupabase_gml/scripts/GMSupabase*` and `objects/obj_supabase` are the whole library, in GML. Everything else in the project is the demo (`scr_demo`, `obj_demo`, `rm_start`), the self-test (`scr_test`, `obj_test`, `rm_test`) and the demo's UI helpers (`scr_ui`, `fnt_ui`).
  - `GMSupabase`: init, options, results, the HTTP layer (`__supabase_request` / `__supabase_send` / `__supabase_http_async`), the 10-per-second tick (time limits, token renewal, Realtime), the JSON writer, files.
  - `GMSupabase_auth`: sessions, renewal, saving, events, OAuth with PKCE and the localhost catcher for desktops.
  - `GMSupabase_db`: `SupabaseQuery` (a constructor with static methods for chaining) and RPC.
  - `GMSupabase_realtime`: the Phoenix protocol (vsn 1.0.0, JSON objects) over `network_socket_ws(s)`; channels, presence merging, reconnection.
  - `GMSupabase_storage`: Storage REST; downloads go through a signed URL and `http_get_file`.
  - `GMSupabase_crypto`: SHA-256, base64url, PKCE.
- `obj_supabase` only passes on the Async HTTP and Async Networking events. The library makes it, brings it back after a room change or `instance_deactivate_all`, and removes it at shutdown.
- Project files are written by `tools/gen_project.py` (never by hand, never by `gm-cli resourcetool`). Add a script or object, then run it.
- `test_server/` is a Supabase CLI project: config and the one migration with the tables, rules, functions and buckets the tests and the demo use.

## How it works

- One request list. Each request has a time limit of its own (Apple's systems retry a cut GET forever without telling the game). A request whose token runs out within 10 s waits for the renewal; a 401 that says the token expired renews it once and sends the request again.
- A failed renewal: a 4xx answer (refresh token revoked, used twice, too old) ends the session ("SIGNED_OUT") and waiting requests go out as anon; no connection keeps the session and tries again 2, 4, 6... s later.
- The tokens' end is kept twice: `expires_at` from the server (for a saved session) and `__local_end` on this run's timer (for renewal, so a wrong device clock doesn't matter).
- The publishable key (`sb_publishable_...`) goes only in the `apikey` header; the old anon key (a JWT) also as `Authorization: Bearer` when nobody is signed in, as supabase-js does.
- Realtime: the join's ref is its join_ref. The join reply lists an id per postgres_changes binding in the same order; changes come with `ids`. Heartbeat every 25 s; no reply by the next beat = dead connection. After a new token, joined channels get an `access_token` message; after a sign-out (no token) they leave and join again as anon.
- `supabase_realtime_disconnect` closes the socket but keeps the channels' wish to be joined, so `supabase_realtime_connect` joins them again.

## Traps found while building it

- **`json_stringify` writes whole numbers as `2.0`.** Postgres refuses `"2.0"` for an integer column (22P02). The library writes its own JSON (`supabase_json_stringify`).
- **Buffers are `ref` values in GameMaker 2024**, not numbers: `is_real(buffer)` is false. Check with `buffer_exists` inside try/catch.
- **PostgREST bulk insert needs the same keys in every row** unless `columns=` names them all (with `Prefer: missing=default`).
- `self` can't be a key in a struct literal, and on HTML5 a field set by name (`_s[$ "self"]`) doesn't reach the JSON either: Realtime's `broadcast.self` is written as `self__gms` and renamed in the join text (`__supabase_rt_push`).
- `all` is a GML word (every instance): a closure field called `all` (`all.left--`) doesn't compile ("Variable left ... UNKNOWN"). `supabase_storage_remove` calls it `batch`.
- **Apple's `http_request` sends a DELETE that has a body as a POST.** Storage's "remove many" is a DELETE with a JSON body, so `supabase_storage_remove` sends one DELETE per file, without a body.
- **HTML5's `http_get_file` stores one character per byte** in localStorage, which `buffer_load` can't read back (0 bytes) and text reads see as Latin-1. On the web the library asks with `http_request` and an empty buffer as the body (the web runner fills it), then saves with `buffer_save`: read the file with `buffer_load`.
- **HTML5's `http_request` with a buffer body sends only up to the buffer's write position** (`buffer_tell`), and a buffer at position 0 becomes the place for the answer instead. `buffer_copy` doesn't move the position: the upload seeks to the end after copying, or the web uploads an empty file.
- A struct field named after a built-in variable (`score`...) reads undefined in the HTML5 export: the test table uses `points`.
- `is_callable(5)` is true (numbers are script indexes): a callback check can't catch a number.
- Lost connections look like answers in Async HTTP: Windows 200 without text and status < 0, Android 404 with status -1. The library turns them into `SupabaseError.Network`.
- The Windows runner's `-debugoutput` file gets none of `show_debug_message`: `tools/windows/run_windows.ps1` reads the game's stdout instead.

## Tests

- Start the local Supabase (`test_server/README.md`), set `GMSUPABASE_KEY` to its publishable key, forward port 54321 to the machine that runs the game.
- `tools/windows/run_windows.ps1`, `tools/web/run_web.ps1`, `tools/mac/run_mac.sh`, `tools/mac/run_ios_sim.sh`, `tools/windows/apk.ps1 -Autotest` (then `adb reverse tcp:54321 tcp:54321` and run it), Linux: compile with the asset compiler and run with `GMSUPABASE_AUTOTEST=1 GMSUPABASE_KEY=...`.
- The test signs in many times: raise the local project's rate limits (see `test_server/README.md`). Rows it adds stay; `supabase db reset` clears them.
- `run_windows.ps1 -Shots` makes the demo's pictures (it presses its own buttons).

## Open

- A real project on supabase.com, a real OAuth provider, e-mail codes, Edge Functions that exist, real phones.
- Realtime's binary broadcast frames (vsn 2.0.0) and broadcast replay are not used: vsn 1.0.0 JSON is enough for games and works everywhere.
- Phone sign-in (SMS), MFA, the admin API (never in a game), Storage's resumable uploads (TUS) and image transforms are not wrapped.
