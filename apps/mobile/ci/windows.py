"""在真的 Windows 上把安装包走一遍：装、开、连真隧道、更新、卸载。

    python windows.py --part main     --setup 安装包.exe --lab 演示版app.so --egresscheck egresscheck.exe --out 结果目录
    python windows.py --part official 同上（装 WireGuard 官方组件以后再连。它会把整台机器的网络收紧，单独跑）

先装正式的安装包看能不能用；连隧道那几步把 data\\app.so 换成演示版（界面和引擎同一套，
只是账户是示例数据），连的是这台机器上临时起的服务器，不碰线上。
"""
import argparse
import ctypes
import faulthandler
import json
import os
import re
import secrets
import shutil
import socket
import subprocess
import sys
import threading
import time
import traceback
import urllib.request
import winreg
from ctypes import wintypes

import lab as L
from PIL import ImageGrab

DIR = r"C:\Program Files\YuhaiVPN"
EXE = DIR + r"\yuhai_vpn.exe"
UNINSTALL = r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{7C2E9A14-6B0F-4E2A-9D55-1F0A8C3E6B21}_is1"
WIREGUARD = r"C:\Program Files\WireGuard\wireguard.exe"
TITLE, CLASS = "宇海VPN", "FLUTTER_RUNNER_WIN32_WINDOW"
u32 = ctypes.windll.user32


def ps(command, timeout=90):
    r = subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-Command",
                        "try { [Console]::OutputEncoding=[Text.Encoding]::UTF8 } catch {}; " + command],
                       capture_output=True, timeout=timeout)
    return r.stdout.decode("utf-8", "replace").strip()


def pids(name="yuhai_vpn"):
    return [int(x) for x in ps(f"(Get-Process {name} -ErrorAction SilentlyContinue).Id").split()]


def until(test, seconds, what):
    end = time.time() + seconds
    while time.time() < end:
        got = test()
        if got:
            return got
        time.sleep(.3)
    raise TimeoutError(f"{seconds} 秒没有等到：{what}")


class Window:
    @staticmethod
    def handle():
        return u32.FindWindowW(CLASS, TITLE)

    @classmethod
    def visible(cls):
        h = cls.handle()
        return bool(h and u32.IsWindowVisible(h))

    @classmethod
    def client(cls):
        """窗口内容区在屏幕上的位置：左、上、宽、高。"""
        h, r, p = cls.handle(), wintypes.RECT(), wintypes.POINT(0, 0)
        u32.GetClientRect(h, ctypes.byref(r))
        u32.ClientToScreen(h, ctypes.byref(p))
        return p.x, p.y, r.right, r.bottom

    @classmethod
    def alive(cls):
        """窗口还回应消息，不是「未响应」。"""
        out = wintypes.DWORD()
        return bool(u32.SendMessageTimeoutW(cls.handle(), 0, 0, 0, 2, 3000, ctypes.byref(out)))

    @classmethod
    def front(cls, w=None, h=None):
        handle = cls.handle()
        u32.ShowWindow(handle, 9)
        r = wintypes.RECT()
        u32.GetWindowRect(handle, ctypes.byref(r))
        u32.SetWindowPos(handle, -1, 0, 0, w or r.right - r.left, h or r.bottom - r.top, 0x40)
        u32.SetForegroundWindow(handle)
        time.sleep(.5)

    @classmethod
    def close(cls):
        u32.PostMessageW(cls.handle(), 0x10, 0, 0)


class Run:
    def __init__(self, out):
        self.out, self.rows, self.shots, self.app = out, [], 0, L.App()
        os.makedirs(out, exist_ok=True)

    def note(self, name, ok, detail=""):
        self.rows.append({"name": name, "ok": ok, "detail": str(detail)})
        print(("  通过  " if ok else "  没过  " if ok is False else "  数据  ") + name, detail, flush=True)

    def step(self, name, fn, *args):
        t = time.time()
        try:
            detail = fn(*args)
            self.note(name, True, f"{detail or ''} （{time.time() - t:.1f} 秒）")
            return True
        except Exception as e:  # noqa: BLE001
            self.note(name, False, f"{type(e).__name__}: {e}")
            traceback.print_exc()
            try:
                self.shot("出错-" + re.sub(r"\W+", "-", name), whole=True)
            except Exception:  # noqa: BLE001
                pass
            return False

    def shot(self, name, whole=False):
        self.shots += 1
        box = None
        if not whole and Window.visible():
            x, y, w, h = Window.client()
            box = (x, y, x + w, y + h)
        ImageGrab.grab(bbox=box, all_screens=False).save(os.path.join(self.out, f"{self.shots:03d}-{name}.png"))

    def click(self, text, seconds=12, best=None):
        p = self.app.find(text, seconds, best)
        x, y, _, _ = Window.client()
        u32.SetCursorPos(int(x + p["x"]), int(y + p["y"]))
        time.sleep(.15)
        u32.mouse_event(2, 0, 0, 0, 0)
        time.sleep(.06)
        u32.mouse_event(4, 0, 0, 0, 0)

    def finish(self):
        json.dump(self.rows, open(os.path.join(self.out, "result.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
        lines = ["### Windows：安装包和真的隧道", "", "| 结果 | 项目 | 说明 |", "|---|---|---|"]
        for r in self.rows:
            mark = "✅" if r["ok"] else "❌" if r["ok"] is False else "📏"
            lines.append(f"| {mark} | {r['name']} | {r['detail'][:300]} |".replace("\n", " ").replace("\r", ""))
        text = "\n".join(lines) + "\n\n"
        open(os.path.join(self.out, "result.md"), "w", encoding="utf-8").write(text)
        if os.environ.get("GITHUB_STEP_SUMMARY"):
            open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8").write(text)
        failed = [r["name"] for r in self.rows if r["ok"] is False]
        print("没过：" + "、".join(failed) if failed else "全部通过")
        return 1 if failed else 0


def fetch(url, seconds=8):
    """像普通程序那样打开一个网页；打不开返回 None。"""
    try:
        with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(url, timeout=seconds) as r:
            return f"{r.status} {r.read(4096).decode('utf-8', 'replace').strip()}"
    except OSError:
        return None


class Hunt:
    """背景里每秒几十次试着连外面一个地址，看有没有从隧道外面溜出去的。
    这个地址服务器那头不给转（lab.py 的 FAR），所以只要收到一个字的回答就是漏了。"""

    def __init__(self):
        self.tries, self.leaks, self.on, self.began = 0, [], True, time.time()
        self.threads = [threading.Thread(target=self._run, daemon=True) for _ in range(6)]
        for t in self.threads:
            t.start()

    def _run(self):
        ask = f"GET / HTTP/1.1\r\nHost: {L.FAR}\r\nConnection: close\r\n\r\n".encode()
        while self.on:
            t = time.time()
            try:
                with socket.create_connection((L.FAR, 80), .4) as s:
                    s.settimeout(.4)
                    s.sendall(ask)
                    if s.recv(1):
                        self.leaks.append(round(t - self.began, 1))
            except OSError:
                pass
            self.tries += 1
            time.sleep(max(0, .15 - (time.time() - t)))

    def stop(self):
        self.on = False
        for t in self.threads:
            t.join(3)
        return self.tries, self.leaks

    def none(self):
        seconds = time.time() - self.began
        tries, leaks = self.stop()
        assert tries > seconds * 5, f"试得太少，不算数：{seconds:.0f} 秒 {tries} 次"
        assert not leaks, f"试了 {tries} 次，有 {len(leaks)} 次从隧道外面出去了，在第 {leaks[:12]} 秒"
        return tries


def children(pid):
    """这个程序现在开着的子程序：{(名字, 编号)}。"""
    class Entry(ctypes.Structure):
        _fields_ = [("size", wintypes.DWORD), ("usage", wintypes.DWORD), ("pid", wintypes.DWORD),
                    ("heap", ctypes.c_size_t), ("module", wintypes.DWORD), ("threads", wintypes.DWORD),
                    ("parent", wintypes.DWORD), ("base", wintypes.LONG), ("flags", wintypes.DWORD),
                    ("exe", wintypes.WCHAR * 260)]
    k32 = ctypes.windll.kernel32
    k32.CreateToolhelp32Snapshot.restype = wintypes.HANDLE
    snap = wintypes.HANDLE(k32.CreateToolhelp32Snapshot(2, 0))
    e, out = Entry(size=ctypes.sizeof(Entry)), set()
    more = k32.Process32FirstW(snap, ctypes.byref(e))
    while more:
        if e.parent == pid:
            out.add((e.exe.lower(), e.pid))
        more = k32.Process32NextW(snap, ctypes.byref(e))
    k32.CloseHandle(snap)
    return out


def network():
    """默认路由和 DNS，断开以后要和连之前一样。"""
    return ps("Get-NetRoute -DestinationPrefix 0.0.0.0/0 | Sort-Object InterfaceAlias | "
              "ForEach-Object { $_.InterfaceAlias + ' ' + $_.NextHop }; "
              "Get-DnsClientServerAddress -AddressFamily IPv4 | Where-Object ServerAddresses | Sort-Object InterfaceAlias | "
              "ForEach-Object { $_.InterfaceAlias + ' ' + ($_.ServerAddresses -join ',') }")


def screen_size():
    """服务器默认 1024×768，装不下整个窗口，先调大。"""
    class Mode(ctypes.Structure):
        _fields_ = [("name", wintypes.WCHAR * 32), ("spec", wintypes.WORD), ("driver", wintypes.WORD),
                    ("size", wintypes.WORD), ("extra", wintypes.WORD), ("fields", wintypes.DWORD),
                    ("pad", ctypes.c_byte * 16), ("s", ctypes.c_short * 5), ("form", wintypes.WCHAR * 32),
                    ("log", wintypes.WORD), ("bits", wintypes.DWORD), ("w", wintypes.DWORD), ("h", wintypes.DWORD),
                    ("flags", wintypes.DWORD), ("hz", wintypes.DWORD), ("rest", wintypes.DWORD * 8)]
    for w, h in ((1920, 1080), (1600, 1200), (1600, 900), (1280, 1024)):
        m = Mode()
        m.size, m.fields, m.w, m.h = ctypes.sizeof(Mode), 0x180000, w, h
        if u32.ChangeDisplaySettingsW(ctypes.byref(m), 0) == 0:
            break
    return f"{u32.GetSystemMetrics(0)}×{u32.GetSystemMetrics(1)}"


def setup(path, *flags, seconds=240):
    """跑安装程序，只等安装程序自己结束（它会把 App 打开，不能等 App）。"""
    log = os.path.join(os.environ.get("RUNNER_TEMP", "."), f"setup-{int(time.time())}.log")
    p = subprocess.Popen([path, *flags, "/LOG=" + log])
    try:
        code = p.wait(seconds)
    finally:
        if os.path.exists(log):
            shutil.copy(log, OUT)
    assert code == 0, f"安装程序返回 {code}"


OUT = "."


def remove():
    """静默卸载，等程序文件真的没了。"""
    p = subprocess.run([DIR + r"\unins000.exe", "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART"], timeout=180)
    assert p.returncode == 0, f"卸载程序返回 {p.returncode}"
    until(lambda: not os.path.exists(EXE), 60, "程序文件删掉")
    time.sleep(3)


def installed(r, a):
    def older():
        """从现在公开的版本升上来：旧版开着，参数和 App 里点「升级」时一样。"""
        number = lambda: ps(f"(Get-Item '{EXE}').VersionInfo.FileVersion")  # noqa: E731
        setup(a.old, "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART")
        was, files = number(), {f for _, _, fs in os.walk(DIR) for f in fs}
        subprocess.Popen([EXE])
        until(lambda: u32.FindWindowW(CLASS, "宇海"), 60, "旧版的窗口")
        time.sleep(6)
        r.shot("现在公开的旧版", whole=True)
        old = pids()
        setup(a.setup, "/SILENT", "/CLOSEAPPLICATIONS", "/RESTARTAPPLICATIONS")
        until(lambda: pids() and pids() != old and Window.visible(), 60, "新版本自己打开")
        time.sleep(5)
        assert len(pids()) == 1 and Window.alive(), f"开了 {len(pids())} 个，或者窗口没有响应"
        r.shot("从旧版升级以后", whole=True)
        now = number()
        assert now != was, f"升级以后还是 {now}"
        gone = {f for f in files if f.startswith("NotoSansSC") or f == "aili.webp" or f.startswith("share_plus")}
        left = gone & {f for _, _, fs in os.walk(DIR) for f in fs}
        assert gone and not left, f"旧版的文件没清掉：{left or '没找到旧版的文件，这一项没测到东西'}"
        stop()
        remove()
        return f"{was} → {now}：旧版自己关掉，新版自己打开，旧版留下的 {len(gone)} 个文件清了"

    if a.old:
        r.step("从公开的旧版升级", older)
        stop()
        if os.path.exists(EXE):
            remove()

    def install():
        setup(a.setup, "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART")
        need = ["yuhai_vpn.exe", "xray.exe", "wintun.dll", "msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll",
                r"data\app.so", r"data\icudtl.dat", r"licenses\NOTICES.txt"]
        missing = [f for f in need if not os.path.exists(os.path.join(DIR, f))]
        assert not missing, f"少了 {missing}"
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, UNINSTALL) as k:
            version = winreg.QueryValueEx(k, "DisplayVersion")[0]
        file_version = ps(f"(Get-Item '{EXE}').VersionInfo.FileVersion")
        size = sum(os.path.getsize(os.path.join(d, f)) for d, _, fs in os.walk(DIR) for f in fs)
        assert os.path.exists(os.path.expandvars(r"%ProgramData%\Microsoft\Windows\Start Menu\Programs\宇海VPN.lnk")), "没有开始菜单图标"
        return f"版本 {version}（{file_version}），装好 {size / 1e6:.0f} MB"

    if not r.step("静默安装", install):
        return False

    def opens():
        """静默安装完要自己打开 App。"""
        until(Window.visible, 40, "App 的窗口")
        time.sleep(6)
        Window.front()
        assert Window.alive(), "窗口没有响应"
        r.shot("装完自己打开")
        m = ps("Get-Process yuhai_vpn | ForEach-Object { [int]($_.WorkingSet64/1MB) }")
        return f"正式代码的第一屏，占内存 {m} MB"

    r.step("装完自动打开", opens)

    def once():
        before = pids()
        subprocess.Popen([EXE])
        time.sleep(4)
        assert pids() == before and len(before) == 1, f"{before} -> {pids()}"
        return "再点图标不会开第二个"

    r.step("只开一个", once)

    def close():
        Window.close()
        until(lambda: not pids(), 15, "App 退出")
        return "没连接时关窗口就退出"

    r.step("关窗口", close)

    def update():
        """App 开着的时候升级，参数和 App 里点「升级」时一样。连着来几次：
        装完立刻打开新版，会不会撞上安装程序还占着文件，要看运气。"""
        def fresh(old):
            broken = u32.FindWindowW("#32770", "yuhai_vpn.exe - Application Error")
            assert not broken, "新版本打不开，系统弹了「应用程序错误」"
            now = pids()
            return now and now != old and Window.visible()

        subprocess.Popen([EXE])
        until(Window.visible, 40, "App 的窗口")
        for i in range(5):
            old = pids()
            setup(a.setup, "/SILENT", "/CLOSEAPPLICATIONS", "/RESTARTAPPLICATIONS")
            until(lambda: fresh(old), 60, "新版本自己打开")
            time.sleep(3)
            assert len(pids()) == 1, f"开了 {len(pids())} 个"
            assert Window.alive(), "窗口没有响应"
        r.shot("升级后自己打开")
        return "连着升级 5 次，每次都关掉旧的，装完自己打开新的"

    r.step("App 开着时升级", update)
    stop()
    return True


def stop():
    for name in ("yuhai_vpn", "xray"):
        subprocess.run(["taskkill", "/F", "/IM", name + ".exe"], capture_output=True)
    if os.path.exists(WIREGUARD) and "yuhai" in ps("(Get-Service 'WireGuardTunnel$yuhai' -ErrorAction SilentlyContinue).Name"):
        subprocess.run([WIREGUARD, "/uninstalltunnelservice", "yuhai"], capture_output=True)
        time.sleep(3)
    time.sleep(1.5)


def start(r, query):
    stop()
    subprocess.Popen([EXE, query])
    r.app.ready()
    until(Window.visible, 30, "窗口")
    time.sleep(3)
    Window.front()


def demo(r):
    few = [("首页", "/home"), ("套餐", "/plans"), ("付款", "/orders/YH20261223-4821/pay"), ("设备", "/me/devices"),
           ("用量", "/me/usage"), ("邀请", "/me/invite"), ("连接设置", "/me/connection"), ("网络自检", "/check")]

    def tour(theme, name):
        start(r, f"control=24555&theme={theme}")
        for title, path in few:
            r.app.get("/go", path=path)
            time.sleep(1.5)
            r.shot(f"{name}-{title}")
        e = r.app.get("/errors")
        assert not e, e[:3]
        return f"{len(few)} 页"

    r.step("深色页面", tour, "dark", "深色")
    r.step("浅色页面", tour, "light", "浅色")

    def connect():
        start(r, "control=24555&theme=dark")
        r.app.get("/frames")
        r.click("连接")
        time.sleep(1)
        r.shot("演示连接-1秒")
        r.app.wait("connected", seconds=30)
        time.sleep(5)
        r.shot("演示连接-跑到了")
        f = r.app.get("/frames")
        Window.front(430, 900)
        time.sleep(2)
        r.shot("窗口拖窄")
        Window.front(1080, 740)
        return json.dumps(f, ensure_ascii=False)

    r.step("演示连接的动画", connect)

    def idle():
        start(r, "control=24555&theme=dark")
        time.sleep(20)  # 这台机器没有显卡，画面全靠 CPU。App 要在这之前自己认出来，让艾丽站着不动
        read = lambda: [float(x) for x in ps(  # noqa: E731
            "Get-Process yuhai_vpn | ForEach-Object { $_.CPU; $_.WorkingSet64/1MB }").split()]
        c0, m0 = read()
        time.sleep(60)
        c1, m1 = read()
        assert c1 - c0 < 6, f"窗口开着不动，还占 {(c1 - c0) / .6:.0f}% 的 CPU"
        u32.ShowWindow(Window.handle(), 6)  # 最小化
        time.sleep(5)
        c2, _ = read()
        time.sleep(30)
        c3, _ = read()
        return (f"内存 {m0:.0f} → {m1:.0f} MB；CPU 开着 {(c1 - c0) / .6:.0f}%、最小化 {(c3 - c2) / .35:.0f}%"
                "（一个核算 100%，这台机器没有显卡，画面靠 CPU 画）")

    r.step("开着一分钟，再最小化半分钟", idle)


def watchdog(r, minutes):
    """卡住的时候隧道可能还占着整台机器的网络，测试机会和 GitHub 失联，什么结果都拿不到。
    到点就写下卡在哪里，关掉 App 和隧道，交出已经有的结果。"""
    def run():
        time.sleep(minutes * 60)
        faulthandler.dump_traceback(all_threads=True)
        r.note("测试没跑完", False, f"{minutes} 分钟还没跑完，卡在哪里见日志")
        stop()
        r.finish()
        os._exit(1)

    threading.Thread(target=run, daemon=True).start()


def tunnel(r, a, steps):
    nic = ps("(Get-NetRoute -DestinationPrefix 0.0.0.0/0 | Sort-Object { $_.RouteMetric + $_.InterfaceMetric } | "
             "Select-Object -First 1).InterfaceAlias")
    host = ps(f"(Get-NetIPAddress -InterfaceAlias '{nic}' -AddressFamily IPv4 | Select-Object -First 1).IPAddress")
    r.note("测试机的网卡", None, f"{nic} {host}")
    # 服务器和 App 用同一个 xray.exe：断网保护按程序放行，这样服务器自己也能上网。
    lab = L.Lab(DIR + r"\xray.exe", os.path.join(r.out, "server"), host, L.egresscheck([os.path.abspath(a.egresscheck)]), nic=nic)
    lab.start()
    query = lab.query(theme="dark")
    try:
        steps(Tunnel(r, lab, query))
    finally:
        try:
            json.dump(r.app.get("/state"), open(os.path.join(r.out, "state.json"), "w", encoding="utf-8"),
                      ensure_ascii=False, indent=1)
        except Exception:  # noqa: BLE001
            pass
        stop()
        lab.close()


class Tunnel:
    """两部分都要用的几步。"""

    def __init__(self, r, lab, query):
        self.r, self.lab, self.query = r, lab, query
        self.mark, self.web = f"http://{L.MARK}/token", "http://www.gstatic.com/generate_204"
        self.before = network()

    def launch(self):
        """上面 stop() 会把测试服务器也关掉（同一个程序名），开完 App 再起一次。"""
        start(self.r, self.query)
        if self.lab.proc.poll() is not None:
            self.lab.down()
            self.lab.up()

    def connect(self, country, line, internet=True):
        r = self.r
        r.app.get("/go", path="/home")
        Window.front()
        time.sleep(1)
        r.click(country, best=lambda hit: hit["x"])  # 右边那一列线路里的
        time.sleep(1)
        r.click("连接")
        s, took = r.app.wait("connected", "error", seconds=60)
        if s["status"] != "connected":
            raise AssertionError(f"{s['failure']} {s['diagnostics']}")
        assert s["line"] == line, f"连到了 {s['line']}"
        got = fetch(self.mark)
        assert got == "200 " + self.lab.token, f"隧道里的标记不对：{got!r}"
        extra = ""
        if internet:
            got = fetch(self.web, 12)
            assert got and got.startswith("204"), f"经隧道解析域名、上网不行：{got!r}"
            # 测试机没有显卡，动画靠 CPU 画，会和隧道抢；下载的时候把窗口收起来。
            # WireGuard 那条的数字受测试服务器限制（它自己也是 xray），换成官方服务器能到 700 Mbps 以上。
            u32.ShowWindow(Window.handle(), 6)
            down = subprocess.run(["curl.exe", "-s", "-o", "NUL", "--noproxy", "*", "-m", "60", "-w", "%{size_download} %{speed_download}",
                                   f"http://{L.MARK}/big?mb=60"], capture_output=True, text=True).stdout.split()
            Window.front()
            n = int(down[0])
            assert n == 60 << 20, f"没下完：{down}"
            extra = f"，域名和上网正常，约 {float(down[1]) * 8 / 1e6:.0f} Mbps"
        time.sleep(1.5)
        r.shot(f"真连接-{country}")
        if internet:
            # App 里显示的流量和系统数的比。
            real = lambda: int(ps("(Get-NetAdapterStatistics -Name xray0).ReceivedBytes") or 0)  # noqa: E731
            low = real()
            time.sleep(1.5)
            shown = r.app.get("/state")["down"] or 0
            high = real()
            assert low > n and low * .98 < shown < high * 1.02, \
                f"App 里显示收了 {shown >> 20} MB，系统数的是 {low >> 20}～{high >> 20} MB"
        return f"{took:.1f} 秒连上，标记对{extra}"

    def off(self):
        Window.front()
        self.r.click("断开")
        self.r.app.wait("disconnected", seconds=20)
        time.sleep(2)
        assert fetch(self.mark, 4) is None, "断开了还能走隧道"
        assert fetch(self.web, 12), "断开后上不了网"
        now = network()
        assert now == self.before, f"网络设置没恢复：\n{self.before}\n->\n{now}"
        left = ps("Get-NetAdapter -IncludeHidden | Where-Object Name -match 'xray|yuhai' | ForEach-Object Name")
        assert not left, f"留下了网卡 {left}"
        return "上网恢复，路由和 DNS 和连之前一样，没留下网卡"


def main_lines(t):
    r, lab = t.r, t.lab

    def outside():
        t.launch()
        assert fetch(t.web), "这台机器本来就上不了网"
        assert fetch(t.mark, 4) is None, "没连 VPN 就打开了标记地址，测试本身不成立"
        hunt = Hunt()
        time.sleep(3)
        tries, seen = hunt.stop()
        assert len(seen) > tries / 2, f"没连 VPN 时外面那个地址也打不开（{len(seen)}/{tries}），后面测不出漏没漏"
        return "标记地址打不开，上网正常，找漏洞的小工具管用"

    r.step("没连接时", outside)
    if not r.step("连 Shadowsocks（新加坡）", t.connect, "新加坡", "e1"):
        return
    r.note("隧道网卡", None, ps("Get-NetAdapter -IncludeHidden | Where-Object Name -match xray | "
                            "ForEach-Object { $_.Name + ' ' + $_.InterfaceDescription + ' ' + $_.Status }"))

    def tray():
        """连着的时候关窗口，要收到右下角，隧道不断；再点图标要回来。"""
        Window.close()
        until(lambda: not Window.visible(), 10, "窗口收起来")
        time.sleep(3)
        assert pids(), "App 退出了"
        r.shot("连着时关窗口", whole=True)
        got = fetch(t.mark)
        assert got == "200 " + t.lab.token, f"关了窗口隧道就断了：{got!r}"
        subprocess.Popen([EXE])
        until(Window.visible, 15, "窗口回来")
        time.sleep(1)
        return "收到右下角，隧道不断，再点图标回来"

    r.step("连着时关窗口", tray)

    def quiet():
        """连着放在一边不管：不该不停地开别的程序，也不该占多少 CPU。"""
        u32.ShowWindow(Window.handle(), 6)
        time.sleep(4)
        app, seen = pids()[0], set()
        own = [str(p) for _, p in children(app)] + [str(app)]
        cpu = lambda: sum(float(x) for x in ps(f"Get-Process -Id {','.join(own)} | ForEach-Object {{ $_.CPU }}").split())  # noqa: E731
        c, t = cpu(), time.time()
        while time.time() - t < 25:
            seen |= children(app)
            time.sleep(.03)
        used = (cpu() - c) / (time.time() - t) * 100
        Window.front()
        others = sorted({n for n, _ in seen} - {"xray.exe"})
        assert not others, f"25 秒里开了 {len([1 for n, _ in seen if n != 'xray.exe'])} 个别的程序：{others}"
        assert used < 8, f"最小化放着还占 {used:.0f}% 的 CPU"
        return f"最小化放着 25 秒，没开别的程序，App 加隧道一共占 {used:.1f}% 的 CPU（一个核算 100%）"

    r.step("连着放在一边", quiet)
    r.step("断开", t.off)
    r.step("连 VLESS Reality（香港）", t.connect, "香港", "e2")

    def dns():
        """隧道开着时抓包：查域名有没有同时从原来的网卡发给原来的 DNS。"""
        run = lambda *c: subprocess.run(c, capture_output=True, timeout=60)  # noqa: E731
        etl, txt = os.path.join(r.out, "dns.etl"), os.path.join(r.out, "dns.txt")
        label = "yh" + secrets.token_hex(6)
        run("pktmon", "stop")
        run("pktmon", "filter", "remove")
        run("pktmon", "filter", "add", "DNS", "-p", "53")
        run("pktmon", "start", "--capture", "--pkt-size", "0", "--file-name", etl)
        ps(f"Clear-DnsClientCache; Resolve-DnsName {label}.example.com -ErrorAction SilentlyContinue")
        time.sleep(3)
        run("pktmon", "stop")
        run("pktmon", "etl2txt", etl, "--out", txt)
        if os.path.exists(etl):
            os.remove(etl)
        raw = open(txt, "rb").read()
        text = raw.decode("utf-16" if raw[:2] == b"\xff\xfe" else "utf-8", "replace")
        seen = [x.strip() for x in text.splitlines() if label in x]
        assert seen, "没抓到这次查询，这一项没测到东西"
        to = lambda rows: sorted({m[1] for x in rows for m in [re.search(r"> ([0-9.]+)\.53:", x)] if m})  # noqa: E731
        sent, stopped = to(x for x in seen if x[:5] != "Drop:"), to(x for x in seen if x[:5] == "Drop:")
        assert "172.19.0.2" in sent, f"隧道里没有这次查询：{seen[:4]}"
        assert sent == ["172.19.0.2"], f"查询也发给了隧道外的 {sent}"
        return "只走隧道" + (f"；系统还想同时问 {'、'.join(stopped)}，被拦下了" if stopped else "")

    r.step("DNS 不从隧道外面走", dns)

    def switch(country, line):
        """连着的时候换线：换的那一会儿流量要一直拦着，一次都不能漏出去。"""
        r.app.get("/go", path="/home")
        Window.front()
        time.sleep(1)
        r.click(country, best=lambda hit: hit["x"])
        time.sleep(1)
        r.shot(f"换线确认-{country}")
        hunt = Hunt()
        r.click("换过去")
        began = time.time()
        time.sleep(.5)
        while time.time() - began < 60:
            s = r.app.get("/state")
            if s["status"] in ("connected", "error") and s["line"] == line:
                break
            time.sleep(.2)
        took = time.time() - began
        assert s["status"] == "connected" and s["line"] == line, s
        got = fetch(t.mark)
        assert got == "200 " + t.lab.token, f"换好以后标记不对：{got!r}"
        # 拦着的时候系统查域名会卡住，放开以后要马上好。
        ask = time.time()
        got = fetch(t.web, 20)
        ask = time.time() - ask
        assert got and got.startswith("204"), f"换好以后查域名、上网不行：{got!r}"
        time.sleep(2)
        r.shot(f"换好了-{country}")
        assert not s["held"], "已经连上了，还说流量拦着"
        assert took < 8, f"换得太慢：{took:.1f} 秒"
        return f"{took:.1f} 秒换好，标记对，打开网页 {ask:.1f} 秒；这中间试了 {hunt.none()} 次，没有一次从外面出去"

    r.step("连着换线：VLESS → WireGuard（日本）", switch, "日本", "w3")
    r.step("连着换线：WireGuard → Shadowsocks（新加坡）", switch, "新加坡", "e1")

    def cut():
        hunt = Hunt()
        lab.down()
        try:
            began = time.time()
            while time.time() - began < 120:
                s = r.app.get("/state")
                if s["held"]:
                    break
                time.sleep(.5)
            assert s["held"], f"120 秒没有拦住流量：{s}"
            found = time.time() - began
            time.sleep(1)
            r.shot("线路断了-拦住流量")
            time.sleep(15)  # 反复重连的时候也看着
        finally:
            lab.up()
        began = time.time()
        r.app.wait("connected", seconds=150)
        back = time.time() - began
        got = fetch(t.mark)
        assert got == "200 " + t.lab.token, f"重连后标记不对：{got!r}"
        r.shot("自动连回来")
        return (f"{found:.0f} 秒发现并拦住，从断到恢复一共试了 {hunt.none()} 次、没有一次出去，"
                f"线路恢复后 {back:.0f} 秒自己连回来")

    r.step("线路突然断掉", cut)

    def crash():
        """App 被强行结束：隧道程序要跟着结束，网络要恢复。"""
        for pid in pids():
            subprocess.run(["taskkill", "/F", "/PID", str(pid)], capture_output=True)
        began = time.time()
        until(lambda: fetch(t.web, 5), 40, "网络恢复")
        took = time.time() - began
        assert fetch(t.mark, 4) is None, "App 没了，隧道还在"
        assert network() == t.before, "网络设置没恢复"
        return f"{took:.0f} 秒恢复上网，隧道程序跟着结束"

    r.step("App 被强行结束", crash)

    def bundled():
        """没装 WireGuard 官方组件的电脑（绝大多数用户）：批发线路由随包的 xray.exe 自己连。"""
        t.launch()
        return t.connect("日本", "w3")

    assert not os.path.exists(WIREGUARD), "这台机器本来就有 WireGuard，下面这项不算数"
    if r.step("没装 WireGuard 组件，连 WireGuard 线路（日本）", bundled):
        r.step("断开", t.off)


def official_lines(t):
    r = t.r

    def official():
        """装了官方组件的电脑：走官方的隧道服务。它自带的防火墙会拦住同一台机器上的测试服务器，所以不测上网。"""
        subprocess.run(["choco", "install", "wireguard", "--no-progress", "-y"], capture_output=True, timeout=300)
        assert os.path.exists(WIREGUARD), "官方组件没装上"
        t.launch()
        detail = t.connect("日本", "w3", internet=False)
        mode = ps("(Get-Service 'WireGuardTunnel$yuhai').StartType")
        assert mode == "Manual", f"隧道服务会随开机启动：{mode}"
        return detail + "，隧道服务不随开机启动"

    if not r.step("装了 WireGuard 组件，再连", official):
        return

    def leftover():
        """连着的时候 App 被强行结束，隧道服务还留着；再打开 App 要把它收掉，网络恢复。"""
        for pid in pids():
            subprocess.run(["taskkill", "/F", "/PID", str(pid)], capture_output=True)
        time.sleep(2)
        name = "(Get-Service 'WireGuardTunnel$yuhai' -ErrorAction SilentlyContinue).Name"
        assert ps(name), "隧道服务已经没了，这一项没测到东西"
        subprocess.Popen([EXE, t.query])
        r.app.ready()
        until(lambda: not ps(name), 30, "隧道服务收掉")
        until(lambda: fetch(t.web, 5), 30, "网络恢复")
        assert not os.path.exists(r"C:\ProgramData\YuhaiVPN\yuhai.conf"), "带钥匙的配置还在"
        assert r.app.get("/state")["status"] == "disconnected"
        return "再打开时收掉了留下的隧道，网络恢复，带钥匙的配置删了"

    r.step("上次没断干净，再打开 App", leftover)


def removed(r):
    def uninstall():
        subprocess.Popen([EXE])
        until(Window.visible, 40, "App 的窗口")
        remove()
        left = [os.path.join(d, f) for d, _, fs in os.walk(DIR) for f in fs]
        assert not left, f"留下了 {left[:5]}"
        assert not os.path.exists(r"C:\ProgramData\YuhaiVPN"), "留下了配置目录"
        try:
            winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, UNINSTALL)
            raise AssertionError("留下了卸载记录")
        except FileNotFoundError:
            pass
        return "App 开着也能卸，文件、配置、记录都没留下"

    r.step("卸载", uninstall)


def main():
    global OUT
    p = argparse.ArgumentParser()
    p.add_argument("--part", choices=["main", "official"], required=True)
    p.add_argument("--setup", required=True)
    p.add_argument("--old", help="现在公开的安装包，有就先试从它升级")
    p.add_argument("--lab", required=True)
    p.add_argument("--egresscheck", required=True)
    p.add_argument("--out", required=True)
    a = p.parse_args()
    OUT = a.out
    u32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
    u32.FindWindowW.restype = wintypes.HWND
    for f in (u32.IsWindowVisible, u32.GetClientRect, u32.ClientToScreen, u32.GetWindowRect, u32.SetForegroundWindow):
        f.argtypes = [wintypes.HWND] + [ctypes.c_void_p] * (0 if f in (u32.IsWindowVisible, u32.SetForegroundWindow) else 1)
    u32.ShowWindow.argtypes = [wintypes.HWND, ctypes.c_int]
    u32.SetWindowPos.argtypes = [wintypes.HWND, ctypes.c_void_p] + [ctypes.c_int] * 4 + [ctypes.c_uint]
    u32.PostMessageW.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]
    u32.SendMessageTimeoutW.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM, wintypes.UINT,
                                        wintypes.UINT, ctypes.c_void_p]
    r = Run(a.out)
    r.note("系统", None, ps("(Get-CimInstance Win32_OperatingSystem | ForEach-Object { $_.Caption + ' ' + $_.Version })")
           + "，屏幕 " + screen_size())
    watchdog(r, 35 if a.part == "main" else 12)
    official = os.path.join(os.environ.get("RUNNER_TEMP", "."), "app.so.official")
    try:
        if a.part == "main" and installed(r, a):
            shutil.copy(DIR + r"\data\app.so", official)
            shutil.copy(a.lab, DIR + r"\data\app.so")
            demo(r)
            tunnel(r, a, main_lines)
            shutil.copy(official, DIR + r"\data\app.so")
            removed(r)
        elif a.part == "official" and r.step("静默安装", setup, a.setup, "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART"):
            stop()
            shutil.copy(a.lab, DIR + r"\data\app.so")
            tunnel(r, a, official_lines)
    except Exception as e:  # noqa: BLE001
        r.note("测试没跑完", False, f"{type(e).__name__}: {e}")
        traceback.print_exc()
    stop()
    sys.exit(r.finish())


if __name__ == "__main__":
    main()
