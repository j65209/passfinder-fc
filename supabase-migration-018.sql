-- 마이그레이션 018 (2026-12-23): 운영자 [새로고침] → 전체 인원 앱 최신화
--   - request_refresh(PIN): app_config 'app_refresh_at' 에 지금 시각을 적음
--   - 켜져 있는 앱은 20초마다 · 다시 화면을 볼 때 이 값을 보고, 바뀌었으면 스스로 새로고침
--   - 이 줄은 운영자 PIN 함수로만 바꿀 수 있음
-- 맥미니: ~/server/office-db/scripts/mac-psql.sh < supabase-migration-018.sql

set search_path = passfinder;

begin;

create or replace function request_refresh(p_pin text)
returns text language plpgsql security definer set search_path = passfinder as $F$
declare v text := (extract(epoch from clock_timestamp()) * 1000)::bigint::text;
begin
  if not admin_login(p_pin) then raise exception '운영자만 할 수 있어요'; end if;
  insert into app_config(key, value, updated_at) values ('app_refresh_at', v, now())
    on conflict (key) do update set value = excluded.value, updated_at = now();
  return v;
end $F$;
revoke all on function request_refresh(text) from public;
grant execute on function request_refresh(text) to anon, authenticated;

alter policy "Anon write config" on app_config with check (key not in ('admin_pin', 'app_refresh_at'));
alter policy "Anon update config" on app_config
  using (key not in ('admin_pin', 'app_refresh_at')) with check (key not in ('admin_pin', 'app_refresh_at'));

commit;

notify pgrst, 'reload schema';
