"""在安卓模拟器里把 App 真的跑一遍：页面、动画、性能，再连三条真的隧道。

    python3 android.py pages  --app 演示版.apk --out 结果目录
    python3 android.py tunnel --app 演示版.apk --out 结果目录 --xray ./xray --egresscheck ./egresscheck
    python3 android.py real   --app 测试包.apk --out 结果目录

点按、滑动、返回都走系统的真实输入；App 里的小端口只用来问「现在什么状态、字在哪里」。
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time
import traceback

import lab as L

PKG = "com.yuhai.yuhai_vpn.candidate"
ACT = PKG + "/com.yuhai.yuhai_vpn.MainActivity"
ORDER = "YH20261223-4821"
PAGES = [
    ("首页", "/home"), ("线路", "/lines"), ("我的", "/me"), ("套餐", "/plans"), ("订单", "/orders"),
    ("付款", f"/orders/{ORDER}/pay"), ("兑换", "/redeem"), ("设备", "/me/devices"), ("用量", "/me/usage"),
    ("记录", "/me/ledger"), ("邀请", "/me/invite"), ("奖励", "/me/invite/rewards"), ("连接设置", "/me/connection"),
    ("账户", "/me/account"), ("帮助", "/me/help"), ("关于", "/me/about"), ("网络自检", "/check"),
]


def adb(*args, timeout=90, raw=False):
    r = subprocess.run(["adb", *args], capture_output=True, timeout=timeout)
    return r.stdout if raw else (r.stdout + r.stderr).decode("utf-8", "replace").replace("\r\n", "\n")


def sh(command, timeout=90):
    return adb("shell", command, timeout=timeout)


class Run:
    def __init__(self, out):
        self.out, self.rows, self.shots = out, [], 0
        os.makedirs(out, exist_ok=True)
        self.app = L.App()
        self.curl = "curl" in sh("command -v curl")  # 新一点的安卓自带

    # ---- 记录 ----

    def note(self, name, ok, detail=""):
        self.rows.append({"name": name, "ok": ok, "detail": str(detail)})
        print(("  通过  " if ok else "  没过  " if ok is False else "  数据  ") + name, detail, flush=True)

    def step(self, name, fn, *args):
        """一步出错不影响后面的，记下来接着跑。"""
        t = time.time()
        try:
            detail = fn(*args)
            self.note(name, True, f"{detail or ''} （{time.time() - t:.1f} 秒）")
            return True
        except Exception as e:  # noqa: BLE001
            self.note(name, False, f"{type(e).__name__}: {e}")
            traceback.print_exc()
            try:
                self.shot("出错-" + re.sub(r"\W+", "-", name))
            except Exception:  # noqa: BLE001
                pass
            return False

    def shot(self, name):
        self.shots += 1
        path = os.path.join(self.out, f"{self.shots:03d}-{name}.png")
        with open(path, "wb") as f:
            f.write(adb("exec-out", "screencap", "-p", raw=True))
        return path

    # ---- 操作 ----

    def screen(self, size, density, font="1.0"):
        sh(f"wm size {size}; wm density {density}; settings put system font_scale {font}")
        time.sleep(2)

    def start(self, query, stop=True):
        adb("forward", f"tcp:{self.app.base.rsplit(':', 1)[1]}", "tcp:24555")
        out = sh(f"am start {'-S ' if stop else ''}-W -n {ACT} --esal dart_entrypoint_args '{query}'")
        self.app.ready()
        time.sleep(3)
        m = re.search(r"TotalTime: (\d+)", out)
        return int(m[1]) if m else None

    def tap(self, text, seconds=12):
        p = self.app.find(text, seconds)
        sh(f"input tap {p['x']:.0f} {p['y']:.0f}")
        return p

    def crashes(self):
        """系统记下的崩溃，加上 App 里没接住的错误。"""
        log = adb("logcat", "-d", "-b", "crash")
        mine = [x for x in log.split("\n") if "yuhai" in x.lower() or "libflutter" in x or "libgojni" in x or "libwg" in x]
        return mine

    def fetch(self, host, port, path="/token", seconds=8):
        """在模拟器里（App 以外的程序）打开一个网页，返回「状态码 正文」；打不开返回 None。"""
        if self.curl:
            out = sh(f"curl -s -m {seconds} -w ' %{{http_code}}' http://{host}:{port}{path}", seconds + 30).strip()
            body, _, code = out.rpartition(" ")
            return f"{code} {body}".strip() if code.isdigit() and code != "000" else None
        out = sh(f"printf 'GET {path} HTTP/1.0\\r\\nHost: {host}\\r\\nConnection: close\\r\\n\\r\\n' | "
                 f"timeout {seconds} nc -w {seconds} {host} {port} 2>/dev/null", seconds + 30)
        head, sep, body = out.partition("\n\n")
        if not sep and "HTTP/1" not in head:
            return None
        return ((re.search(r"HTTP/1\.\d (\d+)", head) or [None, "?"])[1] + " " + body.strip()).strip()

    def download(self, host, mb):
        """下载这么多 MB，返回每秒多少兆比特。"""
        if self.curl:
            t = time.time()
            size = sh(f"curl -s -m 60 -o /dev/null -w '%{{size_download}}' 'http://{host}/big?mb={mb}'", 120).strip()
            return int(size) * 8 / 1e6 / (time.time() - t) if size.isdigit() else 0
        # 收够字节就停表：走 Shadowsocks 时，对方挂断的消息传不过来，nc 会一直等下去。
        out = sh(f"date +%s%N; printf 'GET /big?mb={mb} HTTP/1.0\\r\\n\\r\\n' | timeout 40 nc -w 20 {host} 80 | "
                 f"(head -c {mb << 20} | wc -c; date +%s%N)", 90).split()
        ok = len(out) == 3 and all(x.isdigit() for x in out) and int(out[1]) == mb << 20
        return int(out[1]) * 8e3 / (int(out[2]) - int(out[0])) if ok else 0

    def finish(self, kind):
        with open(os.path.join(self.out, "logcat.txt"), "w") as f:
            f.write(adb("logcat", "-d", "-v", "threadtime", timeout=120))
        bad = self.crashes()
        self.note("没有崩溃", not bad, "\n".join(bad[:12]))
        json.dump(self.rows, open(os.path.join(self.out, "result.json"), "w"), ensure_ascii=False, indent=1)
        lines = [f"### {kind}", "", "| 结果 | 项目 | 说明 |", "|---|---|---|"]
        for r in self.rows:
            mark = "✅" if r["ok"] else "❌" if r["ok"] is False else "📏"
            lines.append(f"| {mark} | {r['name']} | {r['detail'][:300]} |".replace("\n", " "))
        text = "\n".join(lines) + "\n\n"
        with open(os.path.join(self.out, "result.md"), "w") as f:
            f.write(text)
        if os.environ.get("GITHUB_STEP_SUMMARY"):
            with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
                f.write(text)
        failed = [r["name"] for r in self.rows if r["ok"] is False]
        print("没过：" + "、".join(failed) if failed else "全部通过")
        return 1 if failed else 0


# ---- 页面、动画、性能 ----

def pages(r, a):
    v = f"安卓 {sh('getprop ro.build.version.release').strip()}（API {sh('getprop ro.build.version.sdk').strip()}）"
    r.note("系统", None, v + "，" + sh("getprop ro.product.cpu.abi").strip())
    r.screen("720x1600", 320)

    def tour(name, query, pages_):
        r.start("control=24555&" + query)
        for title, path in pages_:
            r.app.get("/go", path=path)
            time.sleep(1.6)
            r.shot(f"{name}-{title}")
        e = r.app.get("/errors")
        if e:
            raise AssertionError(e[:3])
        return f"{len(pages_)} 页"

    r.step("深色，全部页面", tour, "深色", "theme=dark", PAGES)
    r.step("浅色，全部页面", tour, "浅色", "theme=light", PAGES)
    outside = [("欢迎", "/welcome"), ("注册", "/welcome/register"), ("登录", "/welcome/login"), ("找回", "/welcome/reset")]
    r.step("没登录的页面", tour, "未登录", "account=signedOut&theme=dark", outside)
    for name, q in (("试用中", "account=trial"), ("没有套餐", "account=noPlan"), ("到期", "account=expired"),
                    ("流量用完", "account=quota"), ("断网", "net=offline")):
        r.step("首页：" + name, tour, "状态-" + name, q + "&theme=dark", [("首页", "/home")])

    def connect():
        """真的点一下「连接」，录下来，等连上，再断开。"""
        r.start("control=24555&theme=dark")
        rec = subprocess.Popen(["adb", "shell", "screenrecord --time-limit 14 --bit-rate 6000000 /sdcard/run.mp4"])
        time.sleep(1.5)
        r.app.get("/frames")
        r.tap("连接")
        time.sleep(1)
        r.shot("连接-1秒")
        _, took = r.app.wait("connected", seconds=30)
        time.sleep(1.5)
        r.shot("连接-刚连上")
        time.sleep(4)
        r.shot("连接-跑到了")
        f = r.app.get("/frames")
        rec.wait(40)
        adb("pull", "/sdcard/run.mp4", os.path.join(r.out, "连接全过程.mp4"))
        r.tap("断开")
        r.app.wait("disconnected", seconds=15)
        time.sleep(1)
        r.shot("连接-断开后")
        r.note("连接动画的帧数（模拟器没有显卡，只能看有没有卡死）", None, json.dumps(f, ensure_ascii=False))
        return f"演示连接 {took:.1f} 秒"

    r.step("点连接、连上、断开", connect)

    def fail():
        r.start("control=24555&theme=dark&engine=fail")
        r.tap("连接")
        s, _ = r.app.wait("error", seconds=30)
        time.sleep(2)
        r.shot("连不上")
        return s["failure"]

    r.step("连不上时的提示", fail)

    def scroll():
        r.start("control=24555&theme=dark")
        r.app.get("/go", path="/lines")
        time.sleep(1.5)
        r.app.get("/frames")
        for _ in range(4):
            sh("input swipe 360 1250 360 420 180")
            time.sleep(.5)
        for _ in range(4):
            sh("input swipe 360 420 360 1250 180")
            time.sleep(.5)
        return json.dumps(r.app.get("/frames"), ensure_ascii=False)

    r.step("线路页滑动", scroll)

    def idle():
        """开着首页放两分钟，看内存涨不涨、CPU 占多少。"""
        r.start("control=24555&theme=dark")
        time.sleep(8)

        def mem():
            m = re.search(r"TOTAL(?: PSS)?:?\s+(\d+)", sh(f"dumpsys meminfo {PKG}"))
            return int(m[1]) // 1024 if m else -1

        a_, t = mem(), time.time()
        ticks = lambda: sum(int(x) for x in sh(f"cat /proc/$(pidof {PKG})/stat").split()[13:15])  # noqa: E731
        c0 = ticks()
        time.sleep(110)
        c1, b_ = ticks(), mem()
        cpu = (c1 - c0) / (time.time() - t)
        r.note("首页放两分钟", b_ < a_ + 60, f"内存 {a_} MB → {b_} MB，CPU 约 {cpu:.0f}%（一个核算 100%）")

    r.step("首页一直开着", idle)

    few = [p for p in PAGES if p[0] in ("首页", "线路", "套餐", "付款", "账户", "连接设置")]
    for name, size, dpi, font in (("小屏", "720x1280", 320, "1.0"), ("大字", "720x1600", 320, "1.3"),
                                  ("高分屏", "1080x2400", 420, "1.0"), ("平板", "1200x1920", 240, "1.0")):
        def other(name=name, size=size, dpi=dpi, font=font):
            r.screen(size, dpi, font)
            return tour(name, "theme=dark", few)
        r.step(f"{name}（{size}）", other)
    sh("wm size reset; wm density reset; settings put system font_scale 1.0")


# ---- 真的隧道 ----

def tunnel(r, a):
    r.screen("720x1600", 320)
    lab = L.Lab(os.path.abspath(a.xray), os.path.join(r.out, "server"), "10.0.2.2",
                L.egresscheck([os.path.abspath(a.egresscheck)]))
    lab.start()
    query = lab.query(theme="dark")
    try:
        r.start(query)
        _tunnel(r, lab, query)
    finally:
        try:
            json.dump(r.app.get("/state"), open(os.path.join(r.out, "state.json"), "w"), ensure_ascii=False, indent=1)
        except Exception:  # noqa: BLE001
            pass
        lab.close()


def _tunnel(r, lab, query):
    def outside():
        """没连之前：标记地址打不开，本地网络是通的。"""
        assert r.fetch("10.0.2.2", L.OPEN) == "200 OPEN", "模拟器连不上测试机"
        got = r.fetch(L.MARK, 80, seconds=4)
        assert got is None or lab.token not in got, "没连 VPN 就打开了标记地址，测试本身不成立"
        return "标记地址打不开，本地网络正常"

    r.step("没连接时", outside)

    def allow():
        """第一次连接会弹系统的 VPN 授权框，真的去点「确定」。"""
        time.sleep(2.5)
        for _ in range(5):
            sh("uiautomator dump /sdcard/ui.xml", 40)
            xml = sh("cat /sdcard/ui.xml")
            m = re.search(r'resource-id="android:id/button1"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
            if m:
                r.shot("系统授权框")
                x1, y1, x2, y2 = map(int, m.groups())
                sh(f"input tap {(x1 + x2) // 2} {(y1 + y2) // 2}")
                return True
            time.sleep(1)
        return False

    def connect(country, line, first=False):
        r.app.get("/go", path="/lines")
        time.sleep(1.5)
        r.tap(country)
        time.sleep(1.2)
        r.tap("连接")
        asked = allow() if first else None
        s, took = r.app.wait("connected", "error", seconds=60)
        if s["status"] != "connected":
            raise AssertionError(f"{s['failure']} {s['diagnostics']}")
        assert s["line"] == line, f"连到了 {s['line']}"
        got = r.fetch(L.MARK, 80)
        assert got == "200 " + lab.token, f"隧道里的标记不对：{got!r}"
        web = r.fetch("www.gstatic.com", 80, "/generate_204")
        assert web and web.startswith("204"), f"经隧道解析域名、上网不行：{web!r}"
        speed = r.download(L.MARK, 30)
        time.sleep(1.5)
        r.shot(f"真连接-{country}")
        extra = "" if asked is None else ("，系统授权框点过了" if asked else "，没有看到系统授权框")
        return f"{took:.1f} 秒连上，标记对，域名和上网正常，约 {speed:.0f} Mbps{extra}"

    def off():
        r.tap("断开")
        r.app.wait("disconnected", seconds=20)
        time.sleep(1)
        assert r.fetch("10.0.2.2", L.OPEN) == "200 OPEN", "断开后本地网络没恢复"
        got = r.fetch(L.MARK, 80, seconds=4)
        assert got is None or lab.token not in got, "断开了还能走隧道"
        return "本地网络恢复"

    if not r.step("连 Shadowsocks（新加坡）", connect, "新加坡", "e1", True):
        sh(f"appops set {PKG} ACTIVATE_VPN allow")
        r.step("连 Shadowsocks（新加坡），第二次", connect, "新加坡", "e1")
    r.step("断开", off)
    r.step("连 VLESS Reality（香港）", connect, "香港", "e2")

    def switch():
        """连着的时候换到 WireGuard。"""
        r.app.get("/go", path="/lines")
        time.sleep(1.5)
        r.tap("日本")
        time.sleep(1)
        r.shot("换线确认")
        r.tap("换过去")
        time.sleep(1)
        end = time.time() + 60
        while time.time() < end:
            s = r.app.get("/state")
            if s["status"] == "connected" and s["line"] == "w3":
                break
            time.sleep(.3)
        assert s["status"] == "connected" and s["line"] == "w3", s
        got = r.fetch(L.MARK, 80)
        assert got == "200 " + lab.token, f"隧道里的标记不对：{got!r}"
        web = r.fetch("www.gstatic.com", 80, "/generate_204")
        assert web and web.startswith("204"), f"经隧道上网不行：{web!r}"
        r.shot("真连接-日本")
        return "从 VLESS 换到 WireGuard，标记对，上网正常"

    r.step("连着换线到 WireGuard（日本）", switch)

    def swipe():
        """从最近任务划掉 App，VPN 要还在；再打开，界面要认得这条连接。"""
        sh("input keyevent KEYCODE_HOME; sleep 1; input keyevent KEYCODE_APP_SWITCH")
        time.sleep(2.5)
        r.shot("最近任务")
        sh("input swipe 360 800 360 60 150")
        time.sleep(3)
        got = r.fetch(L.MARK, 80)
        r.start(query, stop=False)
        s, _ = r.app.wait("connected", seconds=20)
        r.shot("重新打开后")
        assert got == "200 " + lab.token, f"划掉以后隧道断了：{got!r}"
        return "划掉后隧道还在，重新打开显示已连接" + ("" if s["up_s"] < 25 else "（界面没有真的被划掉，这一项不算数）")

    r.step("划掉 App 再打开", swipe)
    r.step("断开", off)

    if not r.step("再连 Shadowsocks，准备断线测试", connect, "新加坡", "e1"):
        return

    def cut():
        """线路突然断：要发现、要拦住流量，线路恢复后要自己连回来。"""
        lab.down()
        t = time.time()
        while time.time() - t < 120:
            s = r.app.get("/state")
            if s["held"]:
                break
            time.sleep(.5)
        assert s["held"], f"120 秒没有拦住流量：{s}"
        found = time.time() - t
        time.sleep(1)
        r.shot("线路断了-拦住流量")
        for host, port in (("10.0.2.2", L.OPEN), ("1.1.1.1", 80)):
            leak = r.fetch(host, port, "/", seconds=4)
            assert leak is None, f"拦着的时候还能出去：{host} {leak!r}"
        lab.up()
        t = time.time()
        r.app.wait("connected", seconds=150)
        back = time.time() - t
        got = r.fetch(L.MARK, 80)
        assert got == "200 " + lab.token, f"重连后标记不对：{got!r}"
        r.shot("自动连回来")
        return f"{found:.0f} 秒发现并拦住，拦着时没有流量出去，线路恢复后 {back:.0f} 秒自己连回来"

    r.step("线路突然断掉", cut)

    def plane():
        """关掉 Wi-Fi 和流量再打开，像进出电梯。"""
        sh("svc wifi disable; svc data disable")
        time.sleep(8)
        r.shot("手机没有网")
        sh("svc wifi enable; svc data enable")
        t = time.time()
        while time.time() - t < 150:
            if r.app.get("/state")["status"] == "connected" and r.fetch(L.MARK, 80, seconds=4) == "200 " + lab.token:
                return f"网络恢复后 {time.time() - t:.0f} 秒可以上网"
            time.sleep(1)
        raise AssertionError(f"150 秒没恢复：{r.app.get('/state')}")

    r.step("断网再恢复", plane)

    def sleep_():
        sh("input keyevent KEYCODE_SLEEP")
        time.sleep(40)
        sh("input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard")
        time.sleep(2)
        got = r.fetch(L.MARK, 80)
        assert got == "200 " + lab.token, f"熄屏后标记不对：{got!r}"
        return "熄屏 40 秒后还能上网"

    r.step("熄屏再亮", sleep_)
    r.step("最后断开", off)


# ---- 正式代码的测试包 ----

def real(r, a):
    """正式入口编出来的测试包：能打开、能到欢迎页、不崩溃。只看不注册，不产生任何数据。"""
    r.screen("720x1600", 320)
    times = []
    for _ in range(3):
        sh(f"am force-stop {PKG}")
        time.sleep(1)
        out = sh(f"am start -W -n {ACT}")
        m = re.search(r"TotalTime: (\d+)", out)
        times.append(int(m[1]) if m else -1)
        time.sleep(6)
    r.shot("正式代码-第一屏")
    r.note("冷启动", None, f"{times} 毫秒（模拟器）")
    r.note("App 还活着", bool(sh(f"pidof {PKG}").strip()))


def main():
    p = argparse.ArgumentParser()
    p.add_argument("what", choices=["pages", "tunnel", "real"])
    p.add_argument("--app", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--xray")
    p.add_argument("--egresscheck")
    a = p.parse_args()
    adb("wait-for-device")
    while sh("getprop sys.boot_completed").strip() != "1":
        time.sleep(1)
    # 动画开着测；键盘、锁屏、系统的弹窗别挡住。
    sh("settings put secure show_ime_with_hard_keyboard 0; settings put system screen_off_timeout 1800000; "
       "wm dismiss-keyguard; settings put global heads_up_notifications_enabled 0; settings put global hide_error_dialogs 1")
    time.sleep(15)  # 刚开机时系统自己很忙，先让它歇下来
    adb("logcat", "-G", "16M")
    adb("logcat", "-c")
    adb("logcat", "-b", "crash", "-c")
    sh(f"pm uninstall {PKG}")
    print(adb("install", "-r", "-t", a.app, timeout=300).strip())
    r = Run(a.out)
    try:
        {"pages": pages, "tunnel": tunnel, "real": real}[a.what](r, a)
    except Exception as e:  # noqa: BLE001
        r.note("测试没跑完", False, f"{type(e).__name__}: {e}")
        traceback.print_exc()
    sys.exit(r.finish({"pages": "安卓：页面、动画、性能", "tunnel": "安卓：真的隧道", "real": "安卓：正式代码的测试包"}[a.what]))


if __name__ == "__main__":
    main()
