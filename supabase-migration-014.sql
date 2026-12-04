-- 014: 매달 대관료 자동 추가 (수요일 개수 × 1회 대관료)
-- 매월 1일 09:00(한국) 에 "다음 달" 대관료를 회비 사용내역(fee_usage)에 넣는다.
-- 1회 대관료는 app_config 'rental_per_wed' (기본 120000).
insert into passfinder.app_config(key, value, updated_at)
values ('rental_per_wed', '120000', now())
on conflict (key) do nothing;

create or replace function passfinder.add_monthly_rental(p_month date default (date_trunc('month', (now() at time zone 'Asia/Seoul')) + interval '1 month')::date)
returns text language plpgsql security definer set search_path = passfinder, public as $$
declare
  m_start date := date_trunc('month', p_month)::date;
  m_end   date := (date_trunc('month', p_month) + interval '1 month - 1 day')::date;
  mnum int := extract(month from m_start);
  days text;
  cnt int;
  per int;
  arr jsonb;
  rid text := 'rent-' || to_char(m_start, 'YYYY-MM');
  entry jsonb;
begin
  perform 1 from app_config where key = 'fee_usage' for update;
  select coalesce(nullif(value,'')::jsonb, '[]'::jsonb) into arr from app_config where key = 'fee_usage';
  arr := coalesce(arr, '[]'::jsonb);
  -- 이미 있으면 그만: 같은 id, 또는 손으로 넣은 "N월 ... 대관" (지난 30~70일 안 날짜)
  if exists (select 1 from jsonb_array_elements(arr) e
             where e->>'id' = rid
                or ((e->>'content') ~ ('^' || mnum || '월.*대관')
                    and (e->>'date')::date between m_start - 70 and m_end)) then
    return 'skip ' || to_char(m_start, 'YYYY-MM');
  end if;
  select string_agg(extract(day from d)::int::text, ',' order by d), count(*)
    into days, cnt
    from generate_series(m_start, m_end, interval '1 day') d
   where extract(isodow from d) = 3;
  select coalesce(nullif(value,'')::int, 120000) into per from app_config where key = 'rental_per_wed';
  per := coalesce(per, 120000);
  entry := jsonb_build_object(
    'id', rid,
    'date', to_char((m_start - interval '1 month')::date, 'YYYY-MM-DD'),
    'content', mnum || '월 ' || days || ' 대관 (수요일 ' || cnt || '번)',
    'amount', cnt * per,
    'created_at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
    'auto', true);
  insert into app_config(key, value, updated_at) values ('fee_usage', (arr || entry)::text, now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  return 'added ' || (entry->>'content') || ' ' || (cnt * per);
end $$;
revoke all on function passfinder.add_monthly_rental(date) from public, anon, authenticated;

-- 매월 1일 00:00 UTC = 09:00 한국
select cron.schedule('passfinder-monthly-rental', '0 0 1 * *', $$select passfinder.add_monthly_rental()$$);
