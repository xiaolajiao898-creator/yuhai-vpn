"""在安卓模拟器里把 App 真的跑一遍：页面、动画、性能，再连三条真的隧道。

    python3 android.py pages  --app 演示版.apk --out 结果目录
    python3 android.py tunnel --app 演示版.apk --out 结果目录 --xray ./xray --egresscheck ./egresscheck --fetch ./fetch.jar
    python3 android.py real   --app 测试包.apk --out 结果目录

点按、滑动、返回都走系统的真实输入；App 里的小端口只用来问「现在什么状态、字在哪里」。
"""
import argparse
import json
import os
import re
import subprocess
import sys
import threading
import time
import traceback

import lab as L

PKG = "com.yuhai.yuhai_vpn.candidate"
ACT = PKG + "/com.yuhai.yuhai_vpn.MainActivity"
ORDER = "YH20261223-4821"
JAR = "/data/local/tmp/fetch.jar"  # 手机里上网用的小工具，见 Fetch.java
PAGES = [
    ("首页", "/home"), ("线路", "/lines"), ("我的", "/me"), ("套餐", "/plans"), ("订单", "/orders"),
    ("付款", f"/orders/{ORDER}/pay"), ("兑换", "/redeem"), ("设备", "/me/devices"), ("用量", "/me/usage"),
    ("记录", "/me/ledger"), ("邀请", "/me/invite"), ("奖励", "/me/invite/rewards"), ("连接设置", "/me/connection"),
    ("账户", "/me/account"), ("关于", "/me/about"), ("网络自检", "/check"),
]


def adb(*args, timeout=90, raw=False):
    r = subprocess.run(["adb", *args], capture_output=True, timeout=timeout)
    return r.stdout if raw else (r.stdout + r.stderr).decode("utf-8", "replace").replace("\r\n", "\n")


def sh(command, timeout=90):
    return adb("shell", command, timeout=timeout)


# 有信号没有网：除了隧道和本机，什么都进不来出不去。adb 自己走的 5555 留着，到点一定放开。
CUT = """
set_() {
  for t in iptables ip6tables; do
    $t -$1 OUTPUT -j DROP; $t -$1 INPUT -j DROP
    $t -$1 OUTPUT -o tun+ -j ACCEPT; $t -$1 INPUT -i tun+ -j ACCEPT
    $t -$1 OUTPUT -o lo -j ACCEPT; $t -$1 INPUT -i lo -j ACCEPT
    $t -$1 OUTPUT -p tcp --sport 5555 -j ACCEPT; $t -$1 INPUT -p tcp --dport 5555 -j ACCEPT
  done
}
trap '' HUP
set_ I; sleep $1; set_ D
"""


class Hunt:
    """背景里每秒三十几次试着连外面一个地址，看有没有从隧道外面溜出去的。
    这个地址服务器那头不给转（lab.py 的 FAR），所以只要收到一次回答就是漏了。"""

    def __init__(self, seconds):
        self.seconds = seconds
        self.p = subprocess.Popen(["adb", "shell", f"CLASSPATH={JAR} app_process / Fetch hunt {L.FAR}:80 {seconds}"],
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        time.sleep(1.5)  # 等它真的开始

    def count(self):
        """试了几次，收到几次。"""
        out = self.p.communicate(timeout=self.seconds + 60)[0].decode("utf-8", "replace")
        m = re.search(r"试了 (\d+) 次，收到 (\d+) 次", out)
        assert m, f"找漏洞的小工具没跑完：{out[-300:]}"
        tries, got = int(m[1]), int(m[2])
        assert tries > self.seconds * 8, f"试得太少，不算数：{tries}"
        return tries, got

    def none(self):
        tries, got = self.count()
        assert not got, f"试了 {tries} 次，有 {got} 次从隧道外面出去了"
        return tries


class Run:
    def __init__(self, out):
        self.out, self.rows, self.shots = out, [], 0
        os.makedirs(out, exist_ok=True)
        self.app, self.why, self.last, self.stalled = L.App(), "", {}, ""
        # 演示版指定了用 Vulkan 画，安卓 9 没有这种画法，照正式版的规矩退回旧的。
        self.launch = ACT + (" --ez enable-impeller false" if int(sh("getprop ro.build.version.sdk")) < 29 else "")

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
        out = sh(f"am start {'-S ' if stop else ''}-W -n {self.launch} --esal dart_entrypoint_args '{query}'")
        self.app.ready()
        time.sleep(3)
        m = re.search(r"TotalTime: (\d+)", out)
        return int(m[1]) if m else None

    def tap(self, text, seconds=12):
        p = self.app.find(text, seconds)
        sh(f"input tap {p['x']:.0f} {p['y']:.0f}")
        return p

    def crashes(self):
        """系统记下的崩溃，加上 App 里没接住的错误。崩在模拟器自己的显卡驱动里的另外数：真手机上没有这个驱动。"""
        blocks = re.split(r"\n(?=[^\n]*\*\*\* \*\*\* \*\*\*)", adb("logcat", "-d", "-b", "crash"))
        own = [b for b in blocks if not re.search(r"#00 pc \w+ +/vendor/lib64/(libOpenglCodecCommon|libGLESv\d_enc)\.so", b)]
        self.driver = len(blocks) - len(own)
        return [x for x in "\n".join(own).split("\n") if "yuhai" in x.lower() or "libflutter" in x or "libgojni" in x or "libwg" in x]

    def fetch(self, host, port, path="/token", seconds=8):
        """在模拟器里（App 以外的程序）打开一个网页，返回「状态码 正文」；打不开返回 None，原因在 self.why。"""
        url = f"{'https' if port == 443 else 'http'}://{host}{'' if port in (80, 443) else f':{port}'}{path}"
        out = sh(f"CLASSPATH={JAR} app_process / Fetch get '{url}' {seconds}", seconds + 60)
        line = next((x for x in out.split("\n") if re.match(r"\d{3} ", x)), "")
        p = line.split(" ", 5)
        if len(p) < 5 or p[0] == "000":
            self.why = line[4:] or out.strip()[:200]
            return None
        self.why, self.last = "", dict(zip(("dns", "connect", "all", "size"), map(int, p[1:5])))
        return f"{p[0]} {p[5] if len(p) > 5 else ''}".strip()

    def soon(self, good, *where, seconds=20):
        """手机忙的时候第一下可能慢。等到对为止，返回一共等了几秒。"""
        t = time.time()
        while True:
            got = self.fetch(*where)
            if good(got):
                return time.time() - t
            if time.time() - t > seconds:
                raise AssertionError(f"{seconds} 秒都打不开 {where[0]}：{got!r} {self.why}")
            time.sleep(.5)

    def download(self, host, mb):
        """下载这么多 MB，返回每秒多少兆比特。"""
        got = self.fetch(host, 80, f"/big?mb={mb}", 60)
        if not got:
            # 模拟器的网络偶尔会把一条连接卡死，别的连接照常。再下一次，两次都停住才算。
            self.stalled = f"，第一次下载停住了（{self.why}）"
            got = self.fetch(host, 80, f"/big?mb={mb}", 60)
        assert got and self.last["size"] == mb << 20, f"没下完：{self.why}"
        return self.last["size"] * 8e-3 / max(self.last["all"] - self.last["connect"], 1)

    # ---- 系统界面：授权框、通知栏 ----

    def ui(self):
        """屏幕上现在有哪些控件（Screen.java）：[(编号, 文字, 说明, (左, 上, 右, 下))]。"""
        for _ in range(4):
            raw = sh(f"CLASSPATH={JAR}:/system/framework/uiautomator.jar app_process / Screen", 60)
            rows = [x.split("\t") for x in raw.replace("\r", "").split("\n")]
            out = [(p[0], p[1], p[2], tuple(map(int, p[3:]))) for p in rows if len(p) == 7]
            if out:
                return out
            time.sleep(1)
        raise AssertionError(f"读不到屏幕：{raw[-600:]}")

    def press(self, box):
        sh(f"input tap {(box[0] + box[2]) // 2} {(box[1] + box[3]) // 2}")

    def told(self):
        """通知栏里我们那一条的标题；没有返回 None。"""
        for block in sh("dumpsys notification --noredact").split("NotificationRecord(")[1:]:
            if f"pkg={PKG} " in block[:300]:
                m = re.search(r"android\.title=\w+ \((.*?)\)\n", block)
                return m[1] if m else ""
        return None

    def alive(self):
        """界面还在不在。VPN 连着的时候划掉 App，进程还在，只有界面没了。"""
        try:
            self.app.get("/state", 3)
            return True
        except (OSError, ValueError):
            return False

    def shade(self, text):
        """拉下通知栏，点我们那一条上的按钮。"""
        sh("cmd statusbar expand-notifications")
        time.sleep(2)
        try:
            for _ in range(5):
                ui = self.ui()
                hit = [b for _, t, d, b in ui if text in (t, d)]
                if hit:
                    self.shot("通知栏")
                    return self.press(hit[0])
                # 收着的时候看不到按钮：点我们那一条旁边的小箭头展开。
                mine = [b for _, t, _, b in ui if re.match("已连接|线路没有回应|暂时没有网络|网络先拦住了", t)]
                arrows = [b for i, _, _, b in ui if i.endswith("expand_button")]
                if mine and arrows:
                    self.press(min(arrows, key=lambda b: abs(b[1] - mine[0][1])))
                time.sleep(1.5)
            self.shot("通知栏里没找到")
            raise AssertionError(f"通知栏里没有「{text}」：{[t for _, t, _, _ in ui if t][:20]}")
        finally:
            time.sleep(.5)
            sh("cmd statusbar collapse")

    def tun(self):
        """隧道接口从建好到现在收了多少字节，系统自己数的。"""
        rows = re.findall(r"^\s*tun\d+:\s*(\d+)", sh("su 0 cat /proc/net/dev"), re.M)
        assert rows, "找不到隧道接口"
        return max(map(int, rows))

    def finish(self, kind):
        with open(os.path.join(self.out, "logcat.txt"), "w") as f:
            f.write(adb("logcat", "-d", "-v", "threadtime", timeout=120))
        bad = self.crashes()
        self.note("没有崩溃", not bad, "\n".join(bad[:12]) or (f"模拟器的显卡驱动自己崩了 {self.driver} 次" if self.driver else ""))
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
            assert not r.app.get("/find", text="没有这个页面"), f"{title} {path} 是个空地址"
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
        if a.only:  # 跳过了头一次连接，两个授权框就直接同意
            sh(f"appops set {PKG} ACTIVATE_VPN allow; pm grant {PKG} android.permission.POST_NOTIFICATIONS")
        r.start(query)
        _tunnel(r, lab, query, a.only)
    finally:
        try:
            json.dump(r.app.get("/state"), open(os.path.join(r.out, "state.json"), "w"), ensure_ascii=False, indent=1)
        except Exception:  # noqa: BLE001
            pass
        lab.close()


def _tunnel(r, lab, query, only=None):
    """only：只跑名字里有这几个字的步骤，查问题时用。"""
    def step(name, fn, *args):
        if only and not any(o in name for o in only):
            return True
        ok = r.step(name, fn, *args)
        if not ok:  # 从头来，不让这一步留下的样子（通知栏、授权框、弹窗）连累后面的
            sh("cmd statusbar collapse; input keyevent KEYCODE_BACK; input keyevent KEYCODE_HOME")
            time.sleep(1)
            r.start(query)
        return ok

    def linked(country="新加坡", line="e1"):
        """这一步要连着才能测。没连着（上一步没过，或者跳过了）就先连上。"""
        s = r.app.get("/state")
        if s["status"] == "connected" and s["line"] == line:
            return
        r.start(query)
        pick(country)
        power()
        allow("id/button1", "VPN授权框", 2)
        r.app.wait("connected", seconds=60)
        r.soon(is_mark, L.MARK, 80)

    def outside():
        """没连之前：标记地址打不开，本地网络是通的。"""
        assert r.fetch("10.0.2.2", L.OPEN) == "200 OPEN", "模拟器连不上测试机"
        got = r.fetch(L.MARK, 80, seconds=4)
        assert got is None or lab.token not in got, "没连 VPN 就打开了标记地址，测试本身不成立"
        tries, seen = Hunt(4).count()
        assert seen > tries / 2, f"没连 VPN 时外面那个地址也打不开（{seen}/{tries}），后面测不出漏没漏"
        return "标记地址打不开，本地网络正常，找漏洞的小工具管用"

    step("没连接时", outside)

    is_mark = lambda got: got == "200 " + lab.token  # noqa: E731
    is_web = lambda got: bool(got) and got.startswith("204")  # noqa: E731

    def allow(button, name, tries=5):
        """系统弹出来的授权框，真的去点「同意」。"""
        time.sleep(2.5)
        for _ in range(tries):
            hit = [b for i, _, _, b in r.ui() if i.endswith(button)]
            if hit:
                r.shot(name)
                r.press(hit[0])
                return True
            time.sleep(1)
        return False

    asks = int(sh("getprop ro.build.version.sdk")) >= 33  # 安卓 13 起，发通知要用户同意

    def pick(country):
        """在线路页点一条线路，在屏幕下面的话往上滑。点了以后要么回到首页，要么问要不要换。"""
        r.app.get("/go", path="/lines")
        time.sleep(1.5)
        for _ in range(6):
            try:
                r.tap(country, 3)
            except TimeoutError:
                sh("input swipe 360 1150 360 700 300")
                time.sleep(.8)
                continue
            time.sleep(1.2)
            if r.app.get("/state")["page"] != "/lines" or r.app.get("/find", text="换过去"):
                return
            # 模拟器刚开机，系统自己重启桌面的那一下会把点按吃掉。
        raise AssertionError(f"线路页里点不到{country}")

    def power():
        """点首页的「连接」（出过错的话是「再试一次」），看着它真的动起来。"""
        for _ in range(3):
            r.tap("再试一次" if r.app.get("/state")["status"] == "error" else "连接")
            for _ in range(6):
                if r.app.get("/state")["status"] not in ("disconnected", "error"):
                    return
                time.sleep(.3)
        raise AssertionError("点了三次「连接」都没反应")

    def connect(country, line, first=False):
        pick(country)
        power()
        asked = allow("id/button1", "VPN授权框") if first else None
        s, took = r.app.wait("connected", "error", seconds=60)
        if s["status"] != "connected":
            raise AssertionError(f"{s['failure']} {s['diagnostics']}")
        assert s["line"] == line, f"连到了 {s['line']}"
        if first and asks:
            assert allow("id/permission_allow_button", "通知授权框"), "头一次连上，没有问能不能发通知"
        inside = r.soon(is_mark, L.MARK, 80)
        named = r.soon(is_web, "www.gstatic.com", 80, "/generate_204")
        # 真的网站，每个域名都是头一次查：查得慢，用起来就是「连上了但网页打不开」。
        slow = []
        for site in ("www.wikipedia.org", "github.com", "www.cloudflare.com"):
            got = r.fetch(site, 443, "/", seconds=12)
            assert got, f"打不开 https://{site}：{r.why}"
            slow.append(r.last["dns"])
        r.stalled = ""
        speed = r.download(L.MARK, 30)
        time.sleep(2)
        r.shot(f"真连接-{country}")
        # 偶尔有一个慢是换了一台解析服务器问；一直慢才是「连上了但网页打不开」。
        assert sorted(slow)[1] < 2500, f"查域名太慢：{slow} 毫秒"
        # App 里显示的流量和系统数的比。不能和刚下的 30 MB 比：手机自己也会在后台下东西。
        low = r.tun()
        time.sleep(1.5)
        shown = r.app.get("/state")["down"] or 0
        high = r.tun()
        assert low > 29 << 20 and low * .9 < shown < high * 1.1, \
            f"App 里显示收了 {shown >> 20} MB，系统数的是 {low >> 20}～{high >> 20} MB"
        told = r.told()
        assert told and told.startswith("已连接") and country in told, f"通知栏里写的是 {told!r}"
        extra = "" if asked is None else ("，系统授权框点过了" if asked else "，没有看到系统授权框")
        return (f"{took:.1f} 秒连上，标记对（{inside:.1f} 秒），上网正常（{named:.1f} 秒），"
                f"三个网站查域名 {slow} 毫秒，约 {speed:.0f} Mbps{r.stalled}{extra}")

    def off():
        linked()
        r.app.get("/go", path="/home")
        r.tap("断开")
        r.app.wait("disconnected", seconds=20)
        time.sleep(1)
        gone()
        return "本地网络恢复，通知也收了"

    def gone():
        assert r.fetch("10.0.2.2", L.OPEN) == "200 OPEN", "断开后本地网络没恢复"
        got = r.fetch(L.MARK, 80, seconds=4)
        assert got is None or lab.token not in got, "断开了还能走隧道"
        assert r.told() is None, f"断开了，通知还挂着：{r.told()!r}"

    if not step("连 Shadowsocks（新加坡）", connect, "新加坡", "e1", True):
        sh(f"appops set {PKG} ACTIVATE_VPN allow; pm grant {PKG} android.permission.POST_NOTIFICATIONS")
        step("连 Shadowsocks（新加坡），第二次", connect, "新加坡", "e1")
    step("断开", off)
    step("连 VLESS Reality（香港）", connect, "香港", "e2")

    def switch(country, line, *before):
        """连着的时候换线：换的那一会儿流量要一直拦着，一次都不能漏出去。"""
        linked(*before)
        pick(country)
        time.sleep(1)
        r.shot(f"换线确认-{country}")
        hunt = Hunt(20)
        r.tap("换过去")
        began = time.time()
        time.sleep(.5)
        while time.time() - began < 60:
            s = r.app.get("/state")
            if s["status"] in ("connected", "error") and s["line"] == line:
                break
            time.sleep(.2)
        took = time.time() - began
        assert s["status"] == "connected" and s["line"] == line, s
        r.soon(is_mark, L.MARK, 80)
        r.soon(is_web, "www.gstatic.com", 80, "/generate_204")
        r.shot(f"换好了-{country}")
        assert not s["held"], "已经连上了，还说流量拦着"
        told = r.told()
        assert told and told.startswith("已连接") and country in told, f"通知栏里写的是 {told!r}"
        return f"{took:.1f} 秒换好，标记对，上网正常；这中间试了 {hunt.none()} 次，没有一次从外面出去"

    step("连着换线：VLESS → WireGuard（日本）", switch, "日本", "w3", "香港", "e2")
    step("连着换线：WireGuard → Shadowsocks（新加坡）", switch, "新加坡", "e1", "日本", "w3")

    def away():
        """从最近任务里把 App 划掉。头一次打开时系统可能先弹个小提示，把这一下吃掉，所以多试两次。"""
        for _ in range(3):
            sh("input keyevent KEYCODE_HOME; sleep 1; input keyevent KEYCODE_APP_SWITCH")
            time.sleep(2.5)
            r.shot("最近任务")
            sh("input swipe 360 800 360 60 150")
            time.sleep(3)
            if not r.alive():
                return
        raise AssertionError("从最近任务划了三次，App 还在")

    def swipe():
        """划掉 App，VPN 和通知都要还在；再打开，要接上原来的线路、时长和流量。"""
        linked()
        r.fetch(L.MARK, 80, "/big?mb=3")
        time.sleep(2)
        old = r.app.get("/state")
        away()
        got, told = r.fetch(L.MARK, 80), r.told()
        r.start(query, stop=False)
        r.app.wait("connected", seconds=20)
        time.sleep(3)
        s = r.app.get("/state")
        r.shot("重新打开后")
        assert got == "200 " + lab.token, f"划掉以后隧道断了：{got!r}"
        assert told and told.startswith("已连接"), f"划掉以后通知没了：{told!r}"
        same = {k: (old[k], s[k]) for k in ("line", "seconds", "down")}
        assert s["line"] == old["line"] and (s["seconds"] or 0) > old["seconds"] and (s["down"] or 0) >= old["down"], \
            f"没接上原来的连接：{same}"
        return f"划掉后隧道和通知都在；重新打开接上了原来的线路，时长 {old['seconds']} → {s['seconds']} 秒，流量接着算"

    step("划掉 App 再打开", swipe)

    def notice():
        """通知栏上点「断开」：App 开着时，界面要跟着变。"""
        linked()
        r.shade("断开")
        r.app.wait("disconnected", seconds=20)
        r.app.find("未连接", 10)
        time.sleep(2)  # 通知栏收起来、画面跟上
        r.shot("从通知栏断开以后")
        gone()
        return "从通知栏断开，界面跟着变，本地网络恢复"

    step("从通知栏断开", notice)

    def cut(*line):
        """线路突然断：要发现、要拦住流量，线路恢复后要自己连回来。"""
        linked(*line)
        lab.down()
        try:
            t = time.time()
            while time.time() - t < 120:
                s = r.app.get("/state")
                if s["held"]:
                    break
                time.sleep(.5)
            assert s["held"], f"120 秒没有拦住流量：{s}"
            found = time.time() - t
            r.shot("线路断了-拦住流量")
            # 这段时间里 App 会反复重连，每一次都要重新启动内核，最容易漏。
            tries = Hunt(40).none()
        finally:
            lab.up()
        t = time.time()
        r.app.wait("connected", seconds=150)
        back = time.time() - t
        r.soon(is_mark, L.MARK, 80)
        r.shot("自动连回来")
        return f"{found:.0f} 秒发现并拦住，反复重连的 40 秒里试了 {tries} 次、没有一次出去，线路恢复后 {back:.0f} 秒自己连回来"

    step("连 WireGuard（日本）", connect, "日本", "w3")
    step("线路突然断掉（WireGuard）", cut, "日本", "w3")

    def crash():
        """内核自己崩了：接口还在主进程手里，流量不能漏，App 要自己连回来。"""
        linked("日本", "w3")
        pid = sh(f"pidof {PKG}:core").strip()
        assert pid, "没找到内核进程"
        hunt = Hunt(25)
        sh(f"su 0 kill -9 {pid}")
        t = time.time()
        while sh(f"pidof {PKG}:core").strip() in ("", pid) or r.app.get("/state")["status"] != "connected":
            assert time.time() - t < 60, f"60 秒没有自己连回来：{r.app.get('/state')}"
            time.sleep(.3)
        back = time.time() - t
        r.soon(is_mark, L.MARK, 80)
        tries = hunt.none()
        return f"{back:.0f} 秒自己连回来，中间试了 {tries} 次、没有一次漏出去"

    step("内核进程被杀掉", crash)
    step("线路突然断掉（Shadowsocks）", cut)

    def back(seconds=150):
        """网络恢复以后，多久真的能上网、App 也说连着。"""
        t = time.time()
        while time.time() - t < seconds:
            if r.fetch(L.MARK, 80, seconds=4) == "200 " + lab.token and r.app.get("/state")["status"] == "connected":
                return time.time() - t
            time.sleep(.5)
        raise AssertionError(f"{seconds} 秒没恢复：{r.app.get('/state')}")

    def plane():
        """Wi-Fi 和流量都没有了一分钟，像坐地铁过隧道。"""
        linked()
        sh("svc wifi disable; svc data disable")
        try:
            time.sleep(60)
            r.shot("手机没有网")
            s = r.app.get("/state")
        finally:
            sh("svc wifi enable; svc data enable")
        return f"没网时写着「{s['notice']}」；打开网络后 {back():.0f} 秒可以上网（手机自己连上网要占掉几秒）"

    step("一分钟没有网", plane)

    def alone():
        """App 划掉以后线路断了：没有界面来重连，通知栏要照实说；线路好了自己接上。"""
        linked()
        away()
        lab.down()
        try:
            t = time.time()
            while "没有回应" not in (r.told() or "") and time.time() - t < 100:
                time.sleep(1)
            told, found = r.told(), time.time() - t
            sh("cmd statusbar expand-notifications")
            time.sleep(2)
            r.shot("划掉以后线路断了")
            sh("cmd statusbar collapse")
            assert "没有回应" in (told or ""), f"线路断了 {found:.0f} 秒，通知栏还写着 {told!r}"
            leak = Hunt(8).none()
        finally:
            lab.up()
        t = time.time()
        r.soon(is_mark, L.MARK, 80, seconds=60)
        fine = time.time() - t
        while "已连接" not in (r.told() or "") and time.time() - t < 60:
            time.sleep(1)
        assert "已连接" in (r.told() or ""), f"线路好了，通知栏还写着 {r.told()!r}"
        r.start(query, stop=False)
        s = r.app.get("/state")
        assert s["status"] == "connected", s
        return f"{found:.0f} 秒后通知栏改口「{told}」，试了 {leak} 次没有漏；线路恢复后 {fine:.0f} 秒能上网，通知栏也改回来了"

    step("App 划掉以后线路断了", alone)

    def aside():
        """连着、切到后台放 40 秒：两个进程一共占多少 CPU、多少内存，关系到耗电。"""
        linked()
        sh("input keyevent KEYCODE_HOME")
        time.sleep(5)
        pids = sh(f"pidof {PKG} {PKG}:core").split()
        assert len(pids) == 2, pids

        def ticks():
            return sum(int(x) for p in pids for x in sh(f"cat /proc/{p}/stat").rsplit(")", 1)[1].split()[11:13])

        a, t = ticks(), time.time()
        time.sleep(40)
        cpu = (ticks() - a) / (time.time() - t)
        mem = [int(m[1]) // 1024 for p in pids if (m := re.search(r"TOTAL(?: PSS)?:?\s+(\d+)", sh(f"dumpsys meminfo {p}")))]
        r.start(query, stop=False)
        assert cpu < 6, f"放在后台还占 {cpu:.1f}% 的 CPU"
        assert r.app.get("/state")["status"] == "connected"
        return f"占 {cpu:.1f}% 的 CPU（一个核算 100%），内存 {' + '.join(map(str, mem))} MB（App + 内核）"

    step("连着放在后台", aside)

    def sleep_():
        linked()
        sh("input keyevent KEYCODE_SLEEP")
        time.sleep(40)
        sh("input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard")
        time.sleep(2)
        got = r.fetch(L.MARK, 80)
        assert got == "200 " + lab.token, f"熄屏后标记不对：{got!r}"
        return "熄屏 40 秒后还能上网"

    step("熄屏再亮", sleep_)

    # 放在「一分钟没有网」后面隔一阵再测：刚换过网络的话，过 30 秒系统会把旧网络上的连接都关掉，
    # 不管用的是哪家的 VPN，那样就分不清是谁断的了。
    def lift():
        """信号格还在，数据一点都过不去，40 秒后恢复，像坐电梯。隧道不能拆，正在下的东西要接得上。"""
        linked()
        r.app.get("/go", path="/home")
        slow = subprocess.Popen(["adb", "shell", f"CLASSPATH={JAR} app_process / Fetch get 'http://{L.MARK}/slow?s=60' 170"],
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        time.sleep(8)
        old = r.app.get("/state")
        with open(os.path.join(r.out, "cut.sh"), "w") as f:
            f.write(CUT)
        adb("push", f.name, "/data/local/tmp/cut.sh")
        cut_ = subprocess.Popen(["adb", "shell", "su 0 sh /data/local/tmp/cut.sh 40"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        t = time.time()
        said, when = None, None
        while cut_.poll() is None and time.time() - t < 90:
            s = r.app.get("/state")
            if s["status"] != "connected" and when is None:
                said, when = s["notice"], time.time() - t
                r.shot("有信号没有网")
            time.sleep(.5)
        log = cut_.stdout.read().decode("utf-8", "replace").strip()
        assert time.time() - t > 35, f"没断成：{log}"
        took = back()
        s = r.app.get("/state")
        r.shot("出电梯以后")
        whole = slow.communicate(timeout=200)[0].decode("utf-8", "replace")
        kept = f" {60 << 10} " in whole
        same = (s["seconds"] or 0) >= (old["seconds"] or 0) + 40
        assert same and kept, f"网络恢复后 {took:.1f} 秒可以上网，但{'' if same else '隧道拆过重连了，'}{'' if kept else '正在下的东西断了：' + whole[-200:]}"
        return (f"{when or 0:.0f} 秒后写着「{said}」；网络恢复后 {took:.1f} 秒可以上网，还是原来那条隧道，正在下的东西接着下完了")

    step("有信号没有网", lift)

    def roam(*line):
        """Wi-Fi 换成流量、再换回来，像走出家门、回到家里：断多久，隧道有没有拆过。"""
        linked(*line)
        r.app.get("/go", path="/home")
        old = r.app.get("/state")["seconds"] or 0
        alone, done = [0.0], threading.Event()

        def phone():
            """手机自己没有网的时间，不能算在 VPN 头上。"""
            last = time.time()
            while not done.is_set():
                none = "none" in sh("dumpsys connectivity | grep -m1 'Active default network'")
                now = time.time()
                alone[0] += (now - last) if none else 0
                last = now
                time.sleep(.1)

        eye = threading.Thread(target=phone, daemon=True)
        eye.start()
        watch = subprocess.Popen(["adb", "shell", f"CLASSPATH={JAR} app_process / Fetch gaps {L.MARK}:80 45"],
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        time.sleep(5)
        sh("svc wifi disable")
        time.sleep(15)
        sh("svc wifi enable")
        out = watch.communicate(timeout=90)[0].decode("utf-8", "replace")
        done.set()
        eye.join(5)
        s = r.app.get("/state")
        worst = int(re.search(r"最久 (\d+)", out)[1]) / 1000
        assert "，收到 0 次" not in out, out[-200:]
        assert s["status"] == "connected" and (s["seconds"] or 0) >= old + 40, f"重连过了：{old} → {s}"
        own = alone[0]
        assert worst < own + 3, f"断了 {worst:.1f} 秒，其中手机自己没网 {own:.1f} 秒"
        return f"来回换了两次，最久 {worst:.1f} 秒上不了网（手机自己没网 {own:.1f} 秒），隧道没有拆过"

    step("Wi-Fi 换成流量再换回来（WireGuard）", roam, "日本", "w3")
    step("Wi-Fi 换成流量再换回来（Shadowsocks）", roam, "新加坡", "e1")

    def killed():
        """整个 App 一下子没了（手机清后台、内存不够、自己崩了）：VPN 要自己连回来，再打开接得上。"""
        linked()
        sh("input keyevent KEYCODE_HOME")
        time.sleep(2)
        old = r.app.get("/state")["seconds"] or 0

        def kill():
            pid = sh(f"pidof {PKG}").strip()
            assert pid.isdigit(), f"没找到主进程：{pid!r}"
            sh(f"su 0 kill -9 {pid}")
            return pid

        hunt = Hunt(30)
        t = time.time()
        gone_ = kill()
        while r.fetch(L.MARK, 80, seconds=2) != "200 " + lab.token:
            assert time.time() - t < 90, f"90 秒没有自己连回来，通知栏写着 {r.told()!r}"
            time.sleep(.2)
        back_ = time.time() - t
        assert sh(f"pidof {PKG}").strip() not in ("", gone_), "主进程没有重新起来"
        while "已连接" not in (r.told() or "") and time.time() - t < 60:
            time.sleep(.5)
        told = r.told() or ""
        assert "已连接" in told and "新加坡" in told, f"连回来了，通知栏写着 {told!r}"
        tries, leaked = hunt.count()
        sh("cmd statusbar expand-notifications")
        time.sleep(2)
        r.shot("被清掉以后自己连回来")
        sh("cmd statusbar collapse")
        r.start(query, stop=False)
        s = r.app.wait("connected", seconds=20)[0]
        assert s["line"] == "e1" and (s["seconds"] or 0) > old, f"打开以后没接上：{old} → {s}"
        r.shot("被清掉以后再打开")
        # 有的手机从最近任务一划，进程也跟着没了。先让进程停住再划，系统那一声来不及送到，进程就没了。
        pid = sh(f"pidof {PKG}").strip()
        sh(f"su 0 kill -STOP {pid}")
        for _ in range(3):
            sh("input keyevent KEYCODE_HOME; sleep 1; input keyevent KEYCODE_APP_SWITCH")
            time.sleep(2.5)
            sh("input swipe 360 800 360 60 150")
            time.sleep(1.5)
            if PKG not in sh("dumpsys activity recents | grep 'Recent #'"):
                break
        else:
            raise AssertionError("从最近任务划了三次，App 还在")
        sh(f"su 0 kill -9 {pid}")
        t = time.time()
        r.soon(is_mark, L.MARK, 80, seconds=90)
        swiped = time.time() - t
        # 不打开 App，直接从通知栏断开：要断干净，不能过一会儿又自己连上。
        r.shade("断开")
        time.sleep(3)
        gone()
        kill()
        time.sleep(12)
        gone()
        r.start(query)
        return (f"{back_:.1f} 秒自己连回来，这中间试了 {tries} 次、漏了 {leaked} 次（约 {leaked / tries * 30:.1f} 秒）；"
                f"通知栏写着「{told}」，再打开接得上；划掉时进程一起没了，也 {swiped:.1f} 秒自己连回来；断开以后没有再自己连")

    step("整个 App 被系统清掉", killed)

    def last():
        """App 已经划掉了，从通知栏点「断开」：没有界面也要断干净，再打开是未连接。"""
        linked()
        away()
        r.shade("断开")
        time.sleep(3)
        gone()
        r.start(query, stop=False)
        s = r.app.get("/state")
        r.shot("断开后再打开")
        assert s["status"] == "disconnected" and not s["held"], s
        return "没有界面也断干净了，通知收走，再打开是未连接"

    step("App 划掉以后，从通知栏断开", last)

    def always():
        """系统开着「始终开启 VPN」，开机时自己把服务叫起来：连不了，但要告诉用户点开 App。点了连接就换掉。"""
        r.start(query)
        sh(f"su 0 am startservice -a android.net.VpnService -n {PKG}/com.yuhai.yuhai_vpn.XrayVpnService")
        time.sleep(3)
        told = r.told()
        assert told and "还没连上" in told, f"通知栏里写的是 {told!r}"
        pick("新加坡")
        power()
        r.app.wait("connected", seconds=60)
        time.sleep(1)
        assert (r.told() or "").startswith("已连接"), f"连上以后还写着 {r.told()!r}"
        off()
        return f"通知栏写着「{told}」，连上以后换成已连接，断开后收走"

    step("系统自己把 VPN 叫起来", always)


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
    p.add_argument("--fetch")
    p.add_argument("--only", nargs="*", help="只跑名字里有这几个字的步骤（只对 tunnel 有用）")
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
    try:
        print(adb("install", "-r", "-t", a.app, timeout=150).strip())
    except subprocess.TimeoutExpired:  # 模拟器偶尔会卡在这里，重开一次 adb 就好
        adb("kill-server")
        adb("wait-for-device")
        print("再装一次：", adb("install", "-r", "-t", a.app, timeout=300).strip())
    if a.fetch:
        adb("push", a.fetch, JAR)
        sh(f"chmod 444 {JAR}")  # 安卓 14 起不肯加载可写的代码
    r = Run(a.out)
    try:
        {"pages": pages, "tunnel": tunnel, "real": real}[a.what](r, a)
    except Exception as e:  # noqa: BLE001
        r.note("测试没跑完", False, f"{type(e).__name__}: {e}")
        traceback.print_exc()
    sys.exit(r.finish({"pages": "安卓：页面、动画、性能", "tunnel": "安卓：真的隧道", "real": "安卓：正式代码的测试包"}[a.what]))


if __name__ == "__main__":
    main()
