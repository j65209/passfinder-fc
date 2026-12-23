-- 마이그레이션 017 (2026-12-23): 1회 체험 용병 입장
--   - members.is_trial · trial_since: 1회 체험 용병 (is_candidate 도 true 로 둬서 옛 화면에서도 회비 · 참석에 안 섞임)
--   - signup_trial(이름, 연락처): 1회 체험 용병 입장. 이미 있는 번호면 그 사람으로 입장 (번호가 똑같을 때만)
--   - convert_trial(id, PIN): 회원 전환. 가입일 = 전환한 날 → 회비 규정(15일 이후 50%)이 그대로 적용됨
--   - 입장하고 한 달이 지나면 매일 00:05(한국)에 자동으로 지움 (members_public.trial_until = 지워지는 날)
-- 맥미니: ~/server/office-db/scripts/mac-psql.sh < supabase-migration-017.sql
-- 자동 삭제 멈추기: select cron.unschedule('passfinder-trial-cleanup');

set search_path = passfinder;

begin;

alter table members add column if not exists is_trial boolean not null default false;
alter table members add column if not exists trial_since date;

create or replace view members_public as
  select id, name, joined, is_candidate, is_injured, injured_since,
         dominant_foot, skill_level, skill_rating, preferred_positions,
         created_at,
         is_trial, trial_since, (trial_since + interval '1 month')::date as trial_until
  from members;
grant select on members_public to anon, authenticated;

create or replace function signup_trial(p_name text, p_phone text)
returns uuid language plpgsql security definer set search_path = passfinder as $F$
declare
  v_id uuid;
  v_name text := trim(coalesce(p_name, ''));
  v_today date := (now() at time zone 'Asia/Seoul')::date;
begin
  if length(v_name) = 0 or length(v_name) > 30 then raise exception '이름은 1~30자로 입력하세요'; end if;
  select id into v_id from members where phone = p_phone;
  if v_id is not null then return v_id; end if;
  insert into members (name, phone, joined, is_candidate, is_trial, trial_since)
  values (v_name, p_phone, v_today, true, true, v_today)
  returning id into v_id;
  return v_id;
end $F$;

create or replace function convert_trial(p_id uuid, p_pin text)
returns void language plpgsql security definer set search_path = passfinder as $F$
begin
  if not admin_login(p_pin) then raise exception '운영자만 전환할 수 있어요'; end if;
  update members
     set is_trial = false, trial_since = null, is_candidate = false,
         joined = (now() at time zone 'Asia/Seoul')::date
   where id = p_id and is_trial;
  if not found then raise exception '1회 체험 용병 명단에 없어요. 새로고침해 주세요'; end if;
end $F$;

-- 회원 입장: 번호가 비슷하면(2자리 이내) 같은 사람으로 보는 규칙에서 1회 체험 용병은 뺌
create or replace function signup_member(p_name text, p_phone text)
returns uuid language plpgsql security definer set search_path = passfinder, extensions as $F$
declare
  v_id uuid;
  v_dist int;
begin
  select id into v_id from members where phone = p_phone;
  if v_id is not null then return v_id; end if;
  select id, levenshtein(phone, p_phone) into v_id, v_dist
  from members where not is_trial order by levenshtein(phone, p_phone) asc limit 1;
  if v_dist is not null and v_dist <= 2 then return v_id; end if;
  insert into members (name, phone, joined) values (p_name, p_phone, current_date)
  returning id into v_id;
  return v_id;
end $F$;

create or replace function remove_expired_trials()
returns int language plpgsql security definer set search_path = passfinder as $F$
declare n int;
begin
  delete from members
   where is_trial and (trial_since + interval '1 month')::date <= (now() at time zone 'Asia/Seoul')::date;
  get diagnostics n = row_count;
  return n;
end $F$;

revoke all on function signup_trial(text, text), convert_trial(uuid, text), remove_expired_trials() from public, anon, authenticated;
grant execute on function signup_trial(text, text), convert_trial(uuid, text) to anon, authenticated;

commit;

-- 매일 15:05 UTC = 00:05 한국
select cron.schedule('passfinder-trial-cleanup', '5 15 * * *', $$select passfinder.remove_expired_trials()$$);

notify pgrst, 'reload schema';
