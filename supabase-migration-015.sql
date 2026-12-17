-- 015: 매주 수요일 정기 경기 자동 추가 (끊기지 않게 항상 12주 앞까지)
-- 매일 09:10(한국) 에 돌며, 모자란 수요일 경기만 채운다.
--   - 제목 · 시간: 최근 수요일 경기 8개에서 가장 많이 쓴 값 / 장소: 장소가 적힌 가장 최근 경기
--   - 어디까지 만들었는지 app_config 'match_auto_until' 에 적어 둔다
--     → 쉬는 주라 지운 경기는 다시 생기지 않는다
--   - 그 날짜에 이미 경기가 있으면 건너뛴다
-- 멈추기: select cron.unschedule('passfinder-weekly-match');
create or replace function passfinder.add_weekly_matches(p_weeks int default 12)
returns text language plpgsql security definer set search_path = passfinder, public as $$
declare
  today date := (now() at time zone 'Asia/Seoul')::date;
  until_d date := today + p_weeks * 7;
  from_d date;
  saved text;
  t_title text;
  t_time time;
  t_loc text;
  cnt int;
begin
  perform pg_advisory_xact_lock(hashtext('passfinder.add_weekly_matches'));

  select value into saved from app_config where key = 'match_auto_until';
  from_d := today;
  if saved ~ '^\d{4}-\d{2}-\d{2}$' then
    from_d := greatest(today, saved::date + 1);
  end if;
  if from_d > until_d then return 'skip'; end if;

  with recent as (
    select title, match_time from matches
     where extract(isodow from match_date) = 3 and match_date <= today
     order by match_date desc limit 8)
  select mode() within group (order by title), mode() within group (order by match_time)
    into t_title, t_time from recent;
  select location into t_loc from matches
   where extract(isodow from match_date) = 3 and match_date <= today
     and coalesce(btrim(location), '') <> ''
   order by match_date desc limit 1;

  insert into matches(title, match_date, match_time, location)
  select coalesce(t_title, '정기 내전'), d::date, coalesce(t_time, time '22:00'), t_loc
    from generate_series(from_d::timestamp, until_d::timestamp, interval '1 day') d
   where extract(isodow from d) = 3
     and not exists (select 1 from matches m where m.match_date = d::date);
  get diagnostics cnt = row_count;

  insert into app_config(key, value, updated_at)
  values ('match_auto_until', to_char(until_d, 'YYYY-MM-DD'), now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  return 'added ' || cnt || ' until ' || until_d;
end $$;
revoke all on function passfinder.add_weekly_matches(int) from public, anon, authenticated;

-- 매일 00:10 UTC = 09:10 한국
select cron.schedule('passfinder-weekly-match', '10 0 * * *', $$select passfinder.add_weekly_matches()$$);
