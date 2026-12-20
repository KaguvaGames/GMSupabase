-- Tables, rules and buckets for the GMSupabase self-test (a local Supabase only).

-- A public leaderboard (the column is "points": a struct field named "score" reads undefined in GameMaker's web build): everyone reads, a player writes only their own rows.
create table public.scores (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 40),
  points integer not null default 0,
  level text,
  data jsonb,
  created_at timestamptz not null default now()
);
alter table public.scores enable row level security;
create policy "scores readable by all" on public.scores for select using (true);
create policy "scores insert own" on public.scores for insert to authenticated with check (user_id = auth.uid());
create policy "scores update own" on public.scores for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "scores delete own" on public.scores for delete to authenticated using (user_id = auth.uid());

-- Private notes: only the owner sees them.
create table public.notes (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  body text not null,
  created_at timestamptz not null default now()
);
alter table public.notes enable row level security;
create policy "notes own" on public.notes for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Database changes are sent to Realtime for these tables.
alter publication supabase_realtime add table public.scores;
alter publication supabase_realtime add table public.notes;
alter table public.scores replica identity full;

-- Functions to call with supabase_rpc.
create function public.add_numbers(a integer, b integer) returns integer language sql immutable as $$ select a + b $$;
create function public.whoami() returns text language sql stable as $$ select coalesce(auth.uid()::text, 'anon') $$;
create function public.top_scores(n integer default 3) returns setof public.scores language sql stable as $$
  select * from public.scores order by points desc, id limit n $$;
create function public.fail_on_purpose() returns void language plpgsql as $$ begin raise exception 'gmsupabase test error' using errcode = 'P0001'; end $$;

-- Private Realtime channels: only signed-in players may join topics that start with "private-".
create policy "private broadcast for signed in" on realtime.messages for select to authenticated using (realtime.topic() like 'private-%');
create policy "private send for signed in" on realtime.messages for insert to authenticated with check (realtime.topic() like 'private-%');

-- Storage: a public bucket and a private one where each player has a folder named after their id.
insert into storage.buckets (id, name, public, file_size_limit) values ('public-files', 'public-files', true, 1048576), ('player-files', 'player-files', false, 1048576);
create policy "public-files read" on storage.objects for select using (bucket_id = 'public-files');
create policy "public-files write signed in" on storage.objects for insert to authenticated with check (bucket_id = 'public-files' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "public-files update own" on storage.objects for update to authenticated using (bucket_id = 'public-files' and owner_id = auth.uid()::text);
create policy "public-files delete own" on storage.objects for delete to authenticated using (bucket_id = 'public-files' and owner_id = auth.uid()::text);
create policy "player-files own" on storage.objects for all to authenticated
  using (bucket_id = 'player-files' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'player-files' and (storage.foldername(name))[1] = auth.uid()::text);
