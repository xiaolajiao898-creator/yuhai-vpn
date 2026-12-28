#!/usr/bin/env python3
"""把一套刚装好的程序从头到尾用一遍：注册、登录、看账户、看套餐、报价、领试用、退出。
只用在试跑的临时库上，不要对着线上的端口跑：它会真的注册一个账户。
用法：python3 smoke.py 接口端口 后台端口        全部通过退出码 0，只用 Python 自带的库。"""
import hashlib, http.client, json, os, re, sys

API, ADMIN = int(sys.argv[1]), int(sys.argv[2])
assert API not in (18080,) and ADMIN not in (18081,), '这是线上的端口，不能在这里跑'
ORIGIN = 'https://yhvpn.io'
bad = []


def call(method, path, body=None, cookie=None, port=API, headers=None):
    c = http.client.HTTPConnection('127.0.0.1', port, timeout=20)
    h = {'Origin': ORIGIN, 'Content-Type': 'application/json'} if port == API else {}
    if cookie:
        h['Cookie'] = cookie
    h.update(headers or {})
    c.request(method, path, None if body is None else json.dumps(body), h)
    r = c.getresponse()
    raw = r.read()
    try:
        data = json.loads(raw)
    except ValueError:
        data = {}
    return r.status, data, r.getheader('Set-Cookie') or '', r.getheader('Location') or ''


def check(name, ok, got=''):
    print(('  好  ' if ok else '  不对 ') + name + ('' if ok else f'（{got}）'))
    if not ok:
        bad.append(name)


def address():
    """一个格式正确、谁也没有私钥的 TRON 地址。"""
    raw = b'\x41' + os.urandom(20)
    raw += hashlib.sha256(hashlib.sha256(raw).digest()).digest()[:4]
    n, s = int.from_bytes(raw, 'big'), ''
    while n:
        n, m = divmod(n, 58)
        s = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz'[m] + s
    return s


def solve():
    st, d, _, _ = call('POST', '/v1/auth/web/challenge', {})
    if st != 200:
        raise SystemExit(f'  不对 人机验证拿不到（{st}）')
    ch, i = d['data'], 0
    pre = f"{ch['challenge_id']}:{ch['nonce']}:".encode()
    while True:
        h = int.from_bytes(hashlib.sha256(pre + str(i).encode()).digest(), 'big')
        if h >> (256 - ch['difficulty']) == 0:
            return {'challenge_id': ch['challenge_id'], 'counter': i}
        i += 1


for port, deps in ((API, ('db', 'redis')), (ADMIN, ('db',))):
    st, _, _, _ = call('GET', '/healthz', port=port)
    check(f'{port} 活着', st == 200, st)
    st, d, _, _ = call('GET', '/readyz', port=port)
    check(f'{port} 数据库和缓存都通', st == 200 and all(d.get('checks', {}).get(k) == 'ok' for k in deps), f'{st} {d}')

for p in ('android', 'windows'):
    st, d, _, _ = call('GET', '/v1/app/latest?platform=' + p)
    check(f'{p} 最新版本号读得到', st == 200 and d.get('data', {}).get('build', 0) > 0, st)
    st, _, _, to = call('GET', '/v1/app/download/' + p)
    check(f'{p} 下载会转到安装包', st == 302 and to.startswith('http'), f'{st} {to[:60]}')

for path in ('/v1/me', '/v1/egress', '/v1/worldvpn/lines', '/v1/plans', '/v1/auth/web/account'):
    st, _, _, _ = call('GET', path)
    check(f'没登录看 {path} 会被拦', st in (400, 401, 403), st)
for path in ('/admin/v1/dashboard', '/admin/v1/users', '/admin/v1/connect-diagnostics', '/admin/v1/orders'):
    st, _, _, _ = call('GET', path, port=ADMIN)
    check(f'没登录看后台 {path} 会被拦', st in (401, 403), st)

who, pw = address(), 'Try' + os.urandom(6).hex() + '9'
st, d, _, _ = call('POST', '/v1/auth/web/register', dict(solve(), address=who, password=pw, invite_code='', yh_hp=''))
check('注册', st == 201, f"{st} {d.get('error')}")
st, d, _, _ = call('POST', '/v1/auth/web/login', dict(solve(), address=who, password=pw + 'x'))
check('密码不对登不上', st == 401, st)
st, d, ck, _ = call('POST', '/v1/auth/web/login', dict(solve(), address=who, password=pw))
check('登录', st == 200 and bool(ck), f"{st} {d.get('error')}")
ck = ck.split(';')[0]
st, d, _, _ = call('GET', '/v1/auth/web/account', cookie=ck)
check('看得到自己的账户，还没领过试用', st == 200 and d['data']['account'].startswith('T') and d['data']['trial_eligible'], f'{st} {d}')
st, d, _, _ = call('GET', '/v1/auth/web/plans', cookie=ck)
plans = d.get('data', {}).get('items') or d.get('data', {}).get('plans') or d.get('data') or []
check('套餐列得出来', st == 200 and len(plans) >= 3, f'{st} {d}')
if plans:
    code = plans[0].get('plan_code') or plans[0].get('code')
    st, d, _, _ = call('POST', '/v1/auth/web/quotes', {'plan_code': code}, cookie=ck)
    check('能报价', st in (200, 201), f"{st} {d.get('error')}")
st, d, _, _ = call('POST', '/v1/auth/web/trial', {}, cookie=ck)
check('领到 24 小时试用', st in (200, 201), f"{st} {d.get('error')}")
st, d, _, _ = call('GET', '/v1/auth/web/account', cookie=ck)
check('试用生效', st == 200 and d['data']['active'] and not d['data']['trial_eligible'], f'{st} {d}')
st, _, _, _ = call('POST', '/v1/auth/web/logout', {}, cookie=ck)
st2, _, _, _ = call('GET', '/v1/auth/web/account', cookie=ck)
check('退出后就看不到账户了', st == 200 and st2 == 401, f'{st} {st2}')

print(f'  共 {len(bad)} 项不对' if bad else '  全部通过')
sys.exit(1 if bad else 0)
