-- ============================================================
-- Migraine Tracker — MEMBERS, CODES AND THE LOAD CALL
--
-- Everything here is mt_ prefixed: this Supabase project is
-- shared with other apps (app-kit/prefixes.txt). Never touch theirs.
--
-- The repo and the anon key are public, so anon gets NO table access:
-- RLS on, no policies, grants revoked. Every read and write goes through
-- a security-definer function that checks the caller's four-digit code
-- first (mt_pin_ok). New tables follow the same pattern.
--
-- Sign-in is the code alone, unique per person. Not real
-- authentication: any code that fits someone gets in, so a guesser gets
-- in about N times sooner with N people. Every miss costs a second and
-- guesses queue behind a lock.
--
-- The baseline: run once. Later changes are snippets (HANDOFF §5).
-- ============================================================
begin;

create table if not exists mt_members (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  pin        text not null,
  is_admin   boolean not null default false,
  created_at timestamptz not null default now()
);
create unique index if not exists mt_members_name on mt_members (lower(name));
create unique index if not exists mt_members_pin on mt_members (pin);

alter table mt_members enable row level security;
revoke all on mt_members from anon, authenticated;


-- ---------- Checking a code ----------
-- The advisory lock queues guesses at one member's code behind each
-- other; a miss holds the queue for a second.
create or replace function mt_pin_ok(p_member uuid, p_pin text, p_admin boolean default false)
returns boolean
language plpgsql security definer set search_path = public as $fn$
begin
  perform pg_advisory_xact_lock(hashtext('mt_pin'), hashtext(coalesce(p_member::text, '')));
  if exists (select 1 from mt_members m
              where m.id = p_member and m.pin = trim(p_pin)
                and (m.is_admin or not p_admin)) then
    return true;
  end if;
  perform pg_sleep(1);
  return false;
end;
$fn$;

revoke all on function mt_pin_ok(uuid, text, boolean) from public, anon, authenticated;


-- ---------- A code no one has ----------
create or replace function mt_new_pin()
returns text
language plpgsql security definer set search_path = public as $fn$
declare
  v_pin text;
begin
  for i in 1..200 loop
    v_pin := lpad((floor(random() * 10000))::int::text, 4, '0');
    if not exists (select 1 from mt_members m where m.pin = v_pin) then
      return v_pin;
    end if;
  end loop;
  raise exception 'No free codes left.' using errcode = 'P0004';
end;
$fn$;

revoke all on function mt_new_pin() from public, anon, authenticated;


-- ---------- Bootstrap: the first admin ----------
-- SQL editor only. Works once, while there are no members, and
-- generates the code so no code is ever written in this public file.
create or replace function mt_first_admin(p_name text)
returns table (name text, pin text)
language plpgsql security definer set search_path = public as $fn$
declare
  v_pin text;
begin
  if exists (select 1 from mt_members) then
    raise exception 'members already exist: add people from the app' using errcode = 'P0004';
  end if;
  v_pin := mt_new_pin();
  return query
    insert into mt_members (name, pin, is_admin)
    values (trim(p_name), v_pin, true)
    returning mt_members.name, mt_members.pin;
end;
$fn$;

revoke all on function mt_first_admin(text) from public, anon, authenticated;


-- ---------- Sign in: the code alone ----------
-- One lock for every sign-in, so guesses queue; a miss costs a second.
create or replace function mt_login(p_pin text)
returns table (id uuid, name text, is_admin boolean)
language plpgsql security definer set search_path = public as $fn$
begin
  perform pg_advisory_xact_lock(hashtext('mt_login'));
  if not exists (select 1 from mt_members m where m.pin = trim(coalesce(p_pin, ''))) then
    perform pg_sleep(1);
    return;
  end if;
  return query
    select m.id, m.name, m.is_admin from mt_members m where m.pin = trim(p_pin);
end;
$fn$;


-- ---------- Everything the app shows, in one call ----------
-- Add each new tab's data here as another key.
create or replace function mt_load(p_member uuid, p_pin text)
returns jsonb
language plpgsql security definer set search_path = public as $fn$
begin
  if not mt_pin_ok(p_member, p_pin) then
    raise exception 'wrong code' using errcode = 'P0003';
  end if;

  return jsonb_build_object(
    'me', (select jsonb_build_object('id', m.id, 'name', m.name, 'is_admin', m.is_admin)
             from mt_members m where m.id = p_member),
    'members', coalesce((select jsonb_agg(m.name order by m.name) from mt_members m), '[]'::jsonb)
  );
end;
$fn$;


-- ---------- Admin: add someone, read the codes ----------
create or replace function mt_create_member(p_member uuid, p_pin text, p_name text)
returns table (name text, pin text)
language plpgsql security definer set search_path = public as $fn$
declare
  v_name text := trim(coalesce(p_name, ''));
  v_pin  text;
begin
  if not mt_pin_ok(p_member, p_pin, true) then
    raise exception 'not an admin' using errcode = 'P0003';
  end if;
  if v_name = '' or length(v_name) > 40 then
    raise exception 'Name needed (40 characters at most).' using errcode = 'P0004';
  end if;
  if exists (select 1 from mt_members m where lower(m.name) = lower(v_name)) then
    raise exception 'That name is taken.' using errcode = 'P0004';
  end if;
  v_pin := mt_new_pin();
  return query
    insert into mt_members (name, pin, is_admin)
    values (v_name, v_pin, false)
    returning mt_members.name, mt_members.pin;
end;
$fn$;

create or replace function mt_roster(p_member uuid, p_pin text)
returns table (name text, pin text, is_admin boolean)
language plpgsql security definer set search_path = public as $fn$
begin
  if not mt_pin_ok(p_member, p_pin, true) then
    raise exception 'not an admin' using errcode = 'P0003';
  end if;
  return query select m.name, m.pin, m.is_admin from mt_members m order by m.name;
end;
$fn$;


-- ---------- Who can call what ----------
-- Supabase grants execute on new functions to anon directly, so revoke
-- from anon as well as public before granting back the callable ones.
revoke all on function mt_login(text)                      from public, anon, authenticated;
revoke all on function mt_load(uuid, text)                 from public, anon, authenticated;
revoke all on function mt_create_member(uuid, text, text)  from public, anon, authenticated;
revoke all on function mt_roster(uuid, text)               from public, anon, authenticated;

grant execute on function mt_login(text)                     to anon, authenticated;
grant execute on function mt_load(uuid, text)                to anon, authenticated;
grant execute on function mt_create_member(uuid, text, text) to anon, authenticated;
grant execute on function mt_roster(uuid, text)              to anon, authenticated;

commit;
