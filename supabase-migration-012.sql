-- 마이그레이션 012 (2026-12-01):
--   실력 = 1~10 레벨, 운영자만 정함 (팀 자동 분할에 씀)
--   - members.skill_rating smallint (1~10)
--   - 옛 skill_level 옮김: 초급 3 · 중급 5 · 상급 8 (옛 칸은 기록으로 남김)
--   - set_member_skill RPC (프론트 운영자 PIN 게이트, 다른 RPC 와 같은 방식)
--   - update_member_profile 은 실력을 더 이상 건드리지 않음 (회원은 주발 · 포지션만)
-- 맥미니: ~/server/office-db/scripts/mac-psql.sh < supabase-migration-012.sql

set search_path = passfinder;

alter table members add column if not exists skill_rating smallint
  check (skill_rating is null or skill_rating between 1 and 10);

update members set skill_rating = case skill_level
  when 'beginner' then 3 when 'intermediate' then 5 when 'advanced' then 8 end
where skill_rating is null and skill_level is not null;

drop view if exists members_public;
create view members_public as
  select id, name, phone, joined, is_candidate, is_injured,
         dominant_foot, skill_level, skill_rating, preferred_positions,
         created_at
  from members;
grant select on members_public to anon, authenticated;

create or replace function set_member_skill(p_id uuid, p_rating int)
returns void language plpgsql security definer set search_path = passfinder as $SMS$
begin
  if p_rating is not null and (p_rating < 1 or p_rating > 10) then
    raise exception '레벨은 1~10 이에요';
  end if;
  update members set skill_rating = p_rating where id = p_id;
end;
$SMS$;
grant execute on function set_member_skill(uuid, int) to anon, authenticated;

create or replace function update_member_profile(
  p_id uuid, p_foot text, p_level text, p_positions text[]
) returns void language plpgsql security definer set search_path = passfinder as $UMP$
declare v_pos text;
begin
  if p_foot is not null and p_foot not in ('right','left','both') then
    raise exception 'invalid foot value: %', p_foot;
  end if;
  if p_positions is not null then
    foreach v_pos in array p_positions loop
      if v_pos not in ('gk','def','fwd') then
        raise exception 'invalid position value: %', v_pos;
      end if;
    end loop;
  end if;
  update members set dominant_foot = p_foot, preferred_positions = p_positions where id = p_id;
end;
$UMP$;
grant execute on function update_member_profile(uuid, text, text, text[]) to anon, authenticated;
