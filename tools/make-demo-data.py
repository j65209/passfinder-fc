#!/usr/bin/env python3
"""구경용(demo) 자료 만들기 — 실제 저장소를 읽어 이름 · 연락처 · 계좌를 가짜로 바꾼 사본을 demo-data.json 에 쓴다.
돌리기: python3 tools/make-demo-data.py   (맥미니에서, ~/server/office-db/scripts/mac-psql.sh 사용)
"""
import json, os, random, re, subprocess

PSQL = os.path.expanduser('~/server/office-db/scripts/mac-psql.sh')
OUT = os.path.join(os.path.dirname(__file__), '..', 'demo-data.json')

def q(table, order=''):
    sql = f"select coalesce(json_agg(t {order}), '[]') from passfinder.{table} t"
    r = subprocess.run([PSQL, '-At', '-c', sql], capture_output=True, text=True, check=True)
    return json.loads(r.stdout.strip())

SUR = list('김이박최정강조윤장임한오서신권황안송류홍')
GIV = ['민준','서준','도윤','예준','시우','하준','주원','지호','지후','준서','준우','현우','도현','건우','우진',
       '선우','서진','민재','현준','연우','유준','정우','승우','승현','시윤','준혁','은우','지환','승민','지우',
       '유찬','윤우','민성','준영','시후','진우','지원','수호','재윤','시현','동현','태윤','민우','재원','한결']
rnd = random.Random(20261201)
pool = [s + g for s in SUR for g in GIV]
rnd.shuffle(pool)
used = iter(pool)

members = [m for m in q('members', 'order by t.joined, t.id') if not m.get('is_trial')]
name_of = {}
for m in members:
    name_of[m['id']] = next(used)
out_members = [{
    'id': m['id'], 'name': name_of[m['id']], 'phone': None,
    'joined': m['joined'], 'is_candidate': m['is_candidate'], 'is_injured': m['is_injured'],
    'dominant_foot': m.get('dominant_foot'), 'skill_level': m.get('skill_level'),
    'skill_rating': m.get('skill_rating'), 'preferred_positions': m.get('preferred_positions'),
    'created_at': m['created_at'],
} for m in members]

guests = q('match_guests', 'order by t.created_at')
gname = {}
out_guests = []
for g in guests:
    key = g['name']
    if key not in gname:
        gname[key] = f'용병 {len(gname) + 1}'
    out_guests.append({**g, 'name': gname[key],
                       'added_by_name': name_of.get(g.get('added_by_member_id'), '팀원') if g.get('added_by_name') else None})

payments = [{**p, 'tx_id': None} for p in q('payments')]

cfg = {c['key']: c['value'] for c in q('app_config')}
usage = json.loads(cfg.get('fee_usage') or '[]')
for u in usage:
    u['content'] = re.sub(r'\(([^)]*?)구매\)', '(팀원 구매)', u.get('content') or '')
    u['amount'] = None  # 회비 사용 금액은 구경용에 내보내지 않음 (화면엔 •••)
config = [
    {'key': 'monthly_fee', 'value': cfg.get('monthly_fee', '30000')},
    {'key': 'bank_name', 'value': '예시은행'},
    {'key': 'bank_account_number', 'value': '0000-00-0000000'},
    {'key': 'bank_account_holder', 'value': '패스파인더'},
    {'key': 'fee_notice', 'value': cfg.get('fee_notice', '')},
    {'key': 'fee_usage', 'value': json.dumps(usage, ensure_ascii=False)},
]

data = {
    'members': out_members,
    'matches': q('matches', 'order by t.match_date'),
    'attendance': q('attendance'),
    'payments': payments,
    'guests': out_guests,
    'config': config,
}

# 마지막 확인: 실제 이름 · 연락처가 한 글자라도 남았으면 멈춘다
blob = json.dumps(data, ensure_ascii=False)
real = {m['name'] for m in members if m.get('name')} | {g['name'] for g in guests} | \
       {g['added_by_name'] for g in guests if g.get('added_by_name')}
phones = {re.sub(r'\D', '', m.get('phone') or '') for m in members} - {''}
left = [x for x in real if len(x) >= 2 and x in blob and x not in pool and x not in ('용병', '팀원', '손님')] + [p for p in phones if p in re.sub(r'\D', '', blob)]
if left:
    raise SystemExit(f'실제 개인정보 {len(left)}개가 남아 멈춤')
if cfg.get('bank_account_number') and re.sub(r'\D', '', cfg['bank_account_number']) in re.sub(r'\D', '', blob):
    raise SystemExit('계좌번호가 남아 멈춤')

with open(OUT, 'w') as f:
    json.dump(data, f, ensure_ascii=False, separators=(',', ':'))
print('demo-data.json:', {k: len(v) for k, v in data.items()})
