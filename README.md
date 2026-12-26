# GMSupabase

[Supabase](https://supabase.com) for GameMaker, on every platform GameMaker exports to. Functions start with `supabase_`.

- **Players:** e-mail and password, anonymous guests, e-mail codes, OAuth (Google, GitHub, Discord, Apple...) with PKCE. Sessions are renewed before they run out and saved between runs.
- **Database:** select with filters, order, pages and counts; insert, upsert, update, delete; database functions (RPC). Through PostgREST, with Row Level Security deciding what each player may do.
- **Realtime:** channels with broadcast messages, presence (who is here) and database changes as they happen. One WebSocket that reconnects by itself.
- **Storage:** upload and download files, signed and public addresses, list, move, copy, remove.
- **Edge Functions:** call them with the player's token.
- **Plain GML.** No native library, nothing to build: GameMaker's own `http_request` and WebSockets (`network_socket_ws` / `wss`).

```gml
supabase_init("https://<project>.supabase.co", "sb_publishable_...");
supabase_auth_sign_in_anonymously(function(_r) {
    supabase_from("scores").insert({ name: "Ana", points: 120 }).run();
});
supabase_from("scores").select("name,points").order("points", false).limit(10).run(function(_r) {
    if (_r.ok) show_debug_message(_r.data);
});
```

[Guide](docs/GUIDE.md) with every function, the project setup and the security rules. [Hand-over notes](docs/HANDOFF.md). [Local test server](test_server/README.md).

## When to use it

**A good choice for:**

- Player accounts, cloud saves and live leaderboards without writing a server, on all six platforms and in plain GML.
- Rules in the database that decide what each player may read and change, with guest players and e-mail logins.

**Better with something else:**

- Saves that stay on one device: ini files, buffers or GMSQLite need no account and no internet.
- Fast action between players: use GameMaker's network functions or GMRollback. Its live messages go through a web service.
- Games already built on Google's services: YoYo has Firebase extensions. This one has only been tested on a local Supabase.

## Try it

1. Make a project on supabase.com (free), or run a local one with the Supabase CLI ([test_server/README.md](test_server/README.md)).
2. Run `test_server/supabase/migrations/20261220000000_gmsupabase_test.sql` in the project's SQL editor and turn on anonymous sign-ins.
3. Put the project's address and publishable key in `DEMO_URL` / `DEMO_KEY` (`scripts/scr_demo`) and run `source/GMSupabase_gml/GMSupabase.yyp`.

The demo: play as a guest or with an e-mail account, add scores to a live leaderboard (database + database changes), wave to everybody (broadcast), see who is online (presence), save to and load from the cloud (Storage).

## Tests

The self-test (`-autotest`, `GMSUPABASE_AUTOTEST=1`, `?autotest=1`) runs offline checks (SHA-256 and PKCE test vectors, JSON, addresses, wrong arguments) and then every function against a **local Supabase** made by the official CLI 3.7.0 (Auth, PostgREST, Realtime, Storage), including Row Level Security, refused requests, a damaged token, a lost Realtime connection, no server at all, and shutting down in the middle of requests.

| Where | Result (2026-12-20, runtime 2024.14.4.268, VM) |
|---|---|
| Windows 11 | 387 passed, 0 failed |
| macOS (Mac mini, Apple silicon) | 387 passed, 0 failed |
| Linux (Ubuntu 24.04 VM) | 387 passed, 0 failed |
| HTML5 (headless Edge) | 377 passed, 0 failed |
| Android emulator (arm64, Android 15) | 377 passed, 0 failed |
| iOS simulator | 377 passed, 0 failed |

HTML5, Android and iOS skip the desktop OAuth catcher on localhost (they use a page or a deep link instead), so they count fewer checks. Windows, Linux and HTML5 ran the final code. macOS, the iOS simulator and Android ran one build earlier, without the last line (an upload moves its buffer's write position to the end, which only the web runner reads).

Pictures of the demo on Windows: [as it starts](docs/pictures/demo_start.png) and [after its buttons were pressed](docs/pictures/demo_after.png) (a score added live, a wave, a cloud save and load, a signed link). The other leaderboard rows are the self-test's.

**Never tried:** a real Supabase project on supabase.com (no account was made; the local CLI runs the same services, but the cloud adds its gateway, rate limits and settings); a real OAuth provider (the local project has none; the URL, PKCE, the catch on localhost and the code exchange were tested up to the server's "unknown code" answer); e-mail codes and confirmation e-mails (the local mail catcher was off); phone sign-in; Edge Functions that exist (the local Edge runtime was off: only the error path was tested); real phones; YYC builds.

## Pure GML or native code?

Pure GML on every platform. Supabase is HTTP plus one WebSocket, and GameMaker has both built in:

- `http_request` sends any method, any header and a buffer body on all six platforms, and the browser's own `fetch` does it on HTML5. Supabase's servers do the heavy work (Postgres, JWT checks, file storage); the game only sends and reads JSON.
- GameMaker 2024's `network_socket_ws` / `wss` with `network_send_raw(..., network_send_text)` speaks WebSocket text frames, which Realtime's Phoenix protocol needs, also in browsers.
- SHA-256 for PKCE is 100 lines of GML (checked against the official test vectors on every platform).
- Native code would add six builds, a WASM build for the web, code signing and store reviews, for no speed gain: the time goes to the network, not to the game.

Native would only be needed for things GML can't do: deep links on phones (for OAuth there), the system's secure key storage, and Apple / Google sign-in sheets. Those are left to other extensions; GMSupabase takes their tokens with `supabase_auth_set_session` or `supabase_auth_exchange_code`.

## Research (2026-12-20)

- **YoYo Games** publishes no Supabase extension: no YoYoGames repository on GitHub mentions Supabase, and web searches of the Marketplace found none. YoYo's Firebase extensions are the nearest thing.
- **Supabase** documents client libraries for JavaScript, Flutter, Swift, Python, C# and Kotlin; none for GameMaker, and its architecture page names none either.
- **Community:** nothing for GameMaker found in web searches, on GitHub or under itch.io's "supabase" tag (8 tools there, for Godot, Unity and web apps). On GitHub, GML code that mentions Supabase is one game project with a single hand-written REST insert. The nearest GameMaker libraries are database or Firebase helpers that don't talk to Supabase.
- **Name and brand:** Supabase's brand page asks for "Supabase" written as one word with a capital S, logos used only to refer to Supabase and never changed, and notes that "Supabase" and its logo are Supabase Inc.'s trademarks. It says nothing about product names that contain "Supabase"; many community libraries do (supabase-dart, supabase-csharp, supabase-godot...). This project uses the name only to say what it works with, uses no Supabase logo, and says in the README, the code and the licence notes that it isn't made or approved by Supabase. Whether "GMSupabase" is fine as a public name is the owner's call (ask Supabase if in doubt).

## Support

GMSupabase is free, also in games that you sell (see the licence). If it helps your game, you can support Kaguva Games
on Ko-fi: https://ko-fi.com/kaguva. Tips pay for new extensions and test devices. They are never required.

## Licence

Free to use, also in games you sell: put "Uses GMSupabase by Kaguva Games" in the credits. See [LICENSE](LICENSE) and [LICENSE-THIRD-PARTY.txt](LICENSE-THIRD-PARTY.txt).

Supabase and the Supabase logo are trademarks of Supabase Inc. This project isn't made or approved by Supabase.
