# 自动报警的测试：python3 -B deploy/server-watch/test_watch.py （约 10 秒，不连外网、不碰系统）
import datetime as D
import http.server
import importlib.machinery
import importlib.util
import io
import json
import os
import stat
import sys
import tempfile
import threading
import time
import unittest
import urllib.parse
from contextlib import redirect_stdout

HERE = os.path.dirname(os.path.abspath(__file__))
TOKEN = '123456789:' + 'A' * 35


class Tele(http.server.BaseHTTPRequestHandler):
    """假的 Telegram。"""
    sent, updates, down, bad = [], [], False, False

    def do_POST(self):
        q = dict(urllib.parse.parse_qsl(self.rfile.read(int(self.headers['Content-Length'])).decode()))
        _, tok, m = self.path.split('/')
        T = Tele
        if T.down:
            return self.reply(502, {})
        if tok != 'bot' + TOKEN or T.bad:
            return self.reply(401, {'ok': False})
        if m == 'getMe':
            return self.reply(200, {'ok': True, 'result': {'username': 'yh_test_bot'}})
        if m == 'getUpdates':
            off = int(q.get('offset', 0))
            return self.reply(200, {'ok': True, 'result': [u for u in T.updates if u['update_id'] >= off]})
        if m == 'sendMessage':
            T.sent.append((q['chat_id'], q['text']))
        return self.reply(200, {'ok': True, 'result': {}})

    def reply(self, code, obj):
        b = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header('Content-Length', str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def log_message(self, *a): pass


def msg(i, chat, text, typ='private'):
    return {'update_id': i, 'message': {'chat': {'id': chat, 'type': typ}, 'text': text}}


class Watch(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.srv = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Tele)
        threading.Thread(target=cls.srv.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.srv.shutdown()
        cls.srv.server_close()

    def setUp(self):
        self.t = tempfile.TemporaryDirectory()
        for d in ('etc', 'var', 'bk'):
            os.mkdir(os.path.join(self.t.name, d))
        os.environ.update(WATCH_ETC=self.t.name + '/etc', WATCH_VAR=self.t.name + '/var', WATCH_BACKUP=self.t.name + '/bk',
                          WATCH_TG='http://127.0.0.1:%d' % self.srv.server_port, WATCH_PSQL='false', no_proxy='127.0.0.1')
        l = importlib.machinery.SourceFileLoader('yuhai_watch', HERE + '/yuhai-watch')
        self.w = importlib.util.module_from_spec(importlib.util.spec_from_loader('yuhai_watch', l))
        l.exec_module(self.w)
        Tele.sent, Tele.updates, Tele.down, Tele.bad = [], [], False, False
        self.res = []
        self.w.checks = lambda s, every=False: list(self.res)
        self.w.db = lambda sql: {'all': 29, 'active': 1, 'users': 2, 'trial': 1, 'paid': 1, 'sum': 6000000, 'ok': 5, 'ng': 1}

    def tearDown(self): self.t.cleanup()

    def link(self): self.put('/etc/watch.env', 'TG_TOKEN=%s\nTG_CHAT=77\n' % TOKEN)

    def put(self, path, text):
        with open(self.t.name + path, 'w') as f:
            f.write(text)

    def get(self, path):
        with open(self.t.name + path) as f:
            return f.read()

    def at(self, text): self.w.NOW = D.datetime.fromisoformat(text).replace(tzinfo=self.w.TZ).timestamp()

    def go(self, *res):
        self.res = list(res)
        f = io.StringIO()
        with redirect_stdout(f):
            self.w.run()
        self.assertNotIn('AAAA', f.getvalue())
        out, Tele.sent = [t for _, t in Tele.sent], []
        return out

    def test_出事到恢复(self):
        self.link()
        bad, ok = ('site', '官网', False, '从外网打不开：连不上', 2), ('site', '官网', True, '', 2)
        self.at('2026-12-28 14:00')
        self.assertEqual(self.go(bad), [])  # 抖一下不报
        self.at('2026-12-28 14:02')
        m = self.go(bad)
        self.assertEqual(len(m), 1)
        self.assertIn('🔴 官网：从外网打不开：连不上', m[0])
        self.at('2026-12-28 14:04')
        self.assertEqual(self.go(bad), [])  # 不刷屏
        self.at('2026-12-28 20:03')
        self.assertIn('还没好', self.go(bad)[0])  # 六小时提醒一次
        self.at('2026-12-28 20:30')
        m = self.go(ok)
        self.assertEqual(len(m), 1)
        self.assertIn('✅ 官网 好了（前后约 6 小时）', m[0])
        self.at('2026-12-28 20:32')
        self.assertEqual(self.go(ok), [])
        self.at('2026-12-28 21:00')
        self.assertEqual(self.go(bad), [])  # 好过以后重新数

    def test_一次就报的和没查的(self):
        self.link()
        self.at('2026-12-28 14:00')
        m = self.go(('exc', '付款对不上订单', False, '有 1 笔', 1), ('disk', '硬盘', False, '快满了', 1))
        self.assertEqual(len(m), 1)  # 同时出的事合成一条
        self.assertEqual(m[0].count('🔴'), 2)
        self.at('2026-12-28 14:02')
        self.assertEqual(self.go(('exc', '付款对不上订单', None, '', 1)), [])
        self.at('2026-12-28 14:04')
        self.assertIn('✅ 付款对不上订单', self.go(('exc', '付款对不上订单', True, '', 1))[0])

    def test_发不出去先留着(self):
        self.link()
        Tele.down = True
        self.at('2026-12-28 14:00')
        self.go(('disk', '硬盘', False, '快满了', 1))
        self.at('2026-12-28 14:02')
        self.go(('disk', '硬盘', True, '', 1))
        Tele.down = False
        self.at('2026-12-28 14:04')
        m = self.go(('disk', '硬盘', True, '', 1))
        self.assertEqual([('报警' in x, '恢复' in x) for x in m], [(True, False), (False, True)])
        self.assertNotIn('AAAA', self.get('/var/state.json'))

    def test_没接的时候只检查(self):
        self.at('2026-12-28 14:00')
        self.assertEqual(self.go(('disk', '硬盘', False, '快满了', 1)), [])
        self.link()
        self.at('2026-12-28 14:02')
        self.assertEqual(len(self.go(('disk', '硬盘', False, '快满了', 1))), 1)

    def test_每天早上报平安(self):
        self.link()
        self.at('2026-12-28 14:00')
        self.assertEqual(self.go(), [])  # 下午才装上，当天不补发
        self.at('2026-12-29 08:59')
        self.assertEqual(self.go(), [])
        self.at('2026-12-29 09:01')
        m = self.go()
        self.assertEqual(len(m), 1)
        self.assertIn('一切正常', m[0])
        self.assertIn('昨天：新用户 2，领试用 1，付款 1 笔共 6 U，连接成功 5 次、失败 1 次', m[0])
        self.at('2026-12-29 09:03')
        self.assertEqual(self.go(), [])
        self.at('2026-12-30 10:30')  # 九点那会儿关着机，晚点也补
        self.go(('disk', '硬盘', False, '快满了', 1))
        s = json.loads(self.get('/var/state.json'))
        self.assertEqual(s['daily'], '2026-12-30')

    def test_重启过会说(self):
        self.link()
        self.at('2026-12-28 14:00')
        self.go()
        s = json.loads(self.get('/var/state.json'))
        s['boot'] = 'old'
        self.put('/var/state.json', json.dumps(s))
        self.at('2026-12-28 14:02')
        self.assertIn('重启过一次。各项都正常', self.go()[0])

    def test_问状态只理自己人(self):
        self.link()
        self.at('2026-12-28 14:00')
        Tele.updates = [msg(5, 88, '状态'), msg(6, 77, '你好')]
        self.assertEqual(self.go(), [])
        Tele.updates.append(msg(7, 77, ' 状态 '))
        self.at('2026-12-28 14:02')
        m = self.go()
        self.assertEqual(len(m), 1)
        self.assertIn('一切正常', m[0])
        self.at('2026-12-28 14:04')
        self.assertEqual(self.go(), [])

    def test_接上机器人(self):
        out = io.StringIO()

        def click():
            for _ in range(200):
                time.sleep(.02)
                t = out.getvalue()
                if 'start=' in t:
                    code = t.split('start=')[1].split()[0]
                    Tele.updates += [msg(1, 5, '/start 瞎猜'), msg(2, 6, '/start ' + code, 'group'), msg(3, 77, '/start ' + code)]
                    return
        threading.Thread(target=click, daemon=True).start()
        sys.stdin, old = io.StringIO(TOKEN + '\n'), sys.stdin
        try:
            with redirect_stdout(out):
                self.assertEqual(self.w.setup(), 0)
        finally:
            sys.stdin = old
        p = self.t.name + '/etc/watch.env'
        self.assertEqual(stat.S_IMODE(os.stat(p).st_mode), 0o600)
        self.assertEqual(self.w.env('watch.env'), {'TG_TOKEN': TOKEN, 'TG_CHAT': '77'})
        self.assertEqual([c for c, _ in Tele.sent], ['77'])
        self.assertIn('接好了', Tele.sent[0][1])
        self.assertNotIn('AAAA', out.getvalue())

    def test_口令不对(self):
        for tok, word in (('hello', '不像机器人口令'), ('987654321:' + 'B' * 35, '不认这个口令')):
            sys.stdin, old = io.StringIO(tok + '\n'), sys.stdin
            f = io.StringIO()
            try:
                with redirect_stdout(f):
                    self.assertEqual(self.w.setup(), 2)
            finally:
                sys.stdin = old
            self.assertIn(word, f.getvalue())
            self.assertFalse(os.path.exists(self.t.name + '/etc/watch.env'))


if __name__ == '__main__':
    unittest.main(verbosity=1)
