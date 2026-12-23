-- 마이그레이션 016 (2026-12-23):
--   부상 시작 날짜 기록 → "N일째 부상중" 표시
--   - members.injured_since date 추가
--   - set_injured 가 부상 처리 때 날짜 찍고, 해제 때 지움
--   - members_public 뷰에 injured_since 노출
--   - 전부터 부상이던 팀원은 바뀐 날을 모르므로 비워 둠 (화면엔 날짜 없이 "부상 이월")
-- 맥미니: ~/server/office-db/scripts/mac-psql.sh < supabase-migration-016.sql

set search_path = passfinder;

begin;

alter table members add column if not exists injured_since date;

drop view if exists members_public;
create view members_public as
  select id, name, joined, is_candidate, is_injured, injured_since,
         dominant_foot, skill_level, skill_rating, preferred_positions,
         created_at
  from members;
grant select on members_public to anon, authenticated;

create or replace function set_injured(p_id uuid, p_is_injured boolean)
returns void language plpgsql security definer set search_path = passfinder as $SET_INJ$
begin
  update members
     set is_injured = p_is_injured,
         injured_since = case
           when p_is_injured and injured_since is null then (now() at time zone 'Asia/Seoul')::date
           when p_is_injured then injured_since
           else null
         end
   where id = p_id;
end;
$SET_INJ$;
grant execute on function set_injured(uuid, boolean) to anon, authenticated;

commit;

notify pgrst, 'reload schema';
