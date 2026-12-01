-- 마이그레이션 013 (2026-12-01): 연락처 · 운영자 PIN 을 밖에서 못 읽게
--   - members_public 에서 phone 뺌 (공개 접속 키로 전 팀원 연락처를 읽을 수 있던 구멍)
--   - app_config 의 admin_pin 줄은 읽기 · 쓰기 막음 → PIN 확인은 함수로만
--   - 운영자 화면의 연락처는 member_phones(PIN) 으로만
-- 맥미니: ~/server/office-db/scripts/mac-psql.sh < supabase-migration-013.sql

set search_path = passfinder;

begin;

drop view if exists members_public;
create view members_public as
  select id, name, joined, is_candidate, is_injured,
         dominant_foot, skill_level, skill_rating, preferred_positions,
         created_at
  from members;
grant select on members_public to anon, authenticated;

drop policy if exists "Public read config" on app_config;
drop policy if exists "Anon write config" on app_config;
drop policy if exists "Anon update config" on app_config;
create policy "Public read config" on app_config for select
  using (key <> 'admin_pin');
create policy "Anon write config" on app_config for insert to anon, authenticated
  with check (key <> 'admin_pin');
create policy "Anon update config" on app_config for update to anon, authenticated
  using (key <> 'admin_pin') with check (key <> 'admin_pin');

create or replace function admin_pin_exists()
returns boolean language sql security definer set search_path = passfinder as $F$
  select exists(select 1 from app_config where key = 'admin_pin' and coalesce(value, '') <> '');
$F$;

create or replace function admin_login(p_pin text)
returns boolean language sql security definer set search_path = passfinder as $F$
  select exists(select 1 from app_config where key = 'admin_pin' and value = p_pin and coalesce(p_pin, '') <> '');
$F$;

-- PIN 이 아직 없을 때만 처음 설정
create or replace function admin_setup(p_pin text)
returns boolean language plpgsql security definer set search_path = passfinder as $F$
begin
  if p_pin !~ '^[0-9]{4,8}$' then raise exception 'PIN은 4~8자리 숫자여야 해요'; end if;
  if exists(select 1 from app_config where key = 'admin_pin' and coalesce(value, '') <> '') then
    return false;
  end if;
  insert into app_config(key, value, updated_at) values ('admin_pin', p_pin, now())
    on conflict (key) do update set value = excluded.value, updated_at = now();
  return true;
end $F$;

create or replace function member_phones(p_pin text)
returns table(id uuid, phone text) language plpgsql security definer set search_path = passfinder as $F$
begin
  if not admin_login(p_pin) then raise exception '운영자만 볼 수 있어요'; end if;
  return query select m.id, m.phone from members m;
end $F$;

revoke all on function admin_pin_exists(), admin_login(text), admin_setup(text), member_phones(text) from public;
grant execute on function admin_pin_exists(), admin_login(text), admin_setup(text), member_phones(text) to anon, authenticated;

commit;

notify pgrst, 'reload schema';
