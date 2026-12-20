# A local Supabase for the self-test

The self-test and the demo talk to a Supabase on your own computer, made by the official Supabase CLI with Docker. No account is needed, and nothing goes to the internet.

1. Install Docker and the [Supabase CLI](https://supabase.com/docs/guides/local-development/cli/getting-started) (tested with CLI 3.7.0 and Docker 29 on Ubuntu 24.04).
2. In this folder (`test_server`):

   ```
   supabase start -x studio,imgproxy,logflare,vector,edge-runtime,supavisor,postgres-meta,mailpit
   ```

   `supabase/migrations` holds the tables, rules, functions and buckets the tests use. Without `-x ...` it also starts the Studio web page and the other helpers (more memory). The six services the tests need use about 600 MB.
3. In `supabase/config.jsonc` (or `config.toml` with older CLIs) turn on `enable_anonymous_sign_ins`, and raise `rate_limit.anonymous_users`, `rate_limit.sign_in_sign_ups` and `rate_limit.token_refresh` (the self-test signs in many times; 5000 each is fine). Then `supabase stop` and start again.
4. `supabase status` shows the API address (`http://127.0.0.1:54321`) and the **publishable key**. Give the key to the tests in the environment variable `GMSUPABASE_KEY` (the scripts in `tools` put it into their copy of the project as `datafiles/gmsupabase_test_key.txt`; it is never written to the repo).
5. When Supabase runs on another computer, forward the port to the one that runs the game: `ssh -N -L 54321:127.0.0.1:54321 <that computer>`. For the Android emulator: `adb reverse tcp:54321 tcp:54321`.

`supabase db reset` puts the database back to the start (all test rows gone). `supabase stop` ends it.

The keys of a local Supabase are the CLI's public defaults: they are not secrets, but they only fit the local project. A real project has its own keys on its dashboard.
