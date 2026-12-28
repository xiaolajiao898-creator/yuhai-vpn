"""实测台：在测试机上临时起一台真的隧道服务器，给 App 的演示版连。

App 用的是正式的隧道引擎，线路配置由服务端的真代码（server/cmd/egresscheck）生成。
账户和套餐还是示例数据，不碰线上服务器，也不用 WorldVPN 的点数。
钥匙、口令、证书每次现生成，跑完就作废。

三条线路：e1 新加坡 = Shadowsocks，e2 香港 = VLESS + Reality，w3 日本 = WireGuard。
只有走通隧道才能打开 http://198.18.0.10/token：这个地址在外面不存在，由服务器转给本机的小网页。
"""
import base64
import http.server
import json
import os
import secrets
import socket
import ssl
import subprocess
import threading
import time
import urllib.parse
import urllib.request
import uuid

MARK = "198.18.0.10"  # RFC 2544 测试网段，公网上没有
FAR = "1.0.0.1"  # 正好反过来：外面打得开，服务器这头不给转。隧道连着的时候谁收到了它的回答，就是从外面溜出去的
SS, VLESS, WG, SITE, WEB, OPEN = 24001, 24002, 24003, 24443, 24080, 24081
SNI = "lab.yhvpn.test"
P = 2**255 - 19


def x25519(k, u=9):
    """RFC 7748。只用来生成一次性的测试钥匙。"""
    n = int.from_bytes(k, "little") & ~7 & ~(128 << 248) | 64 << 248
    x2, z2, x3, z3, swap = 1, 0, u, 1, 0
    for t in range(254, -1, -1):
        bit = n >> t & 1
        if swap ^ bit:
            x2, x3, z2, z3 = x3, x2, z3, z2
        swap = bit
        a, b, c, d = x2 + z2, x2 - z2, x3 + z3, x3 - z3
        aa, bb, da, cb = a * a % P, b * b % P, d * a % P, c * b % P
        e = aa - bb
        x3, z3 = (da + cb) ** 2 % P, u * (da - cb) ** 2 % P
        x2, z2 = aa * bb % P, e * (aa + 121665 * e) % P
    if swap:
        x2, z2 = x3, z3
    return (x2 * pow(z2, P - 2, P) % P).to_bytes(32, "little")


def keypair():
    k = secrets.token_bytes(32)
    return k, x25519(k)


def b64(b):
    return base64.b64encode(b).decode()


def b64url(b):
    return base64.urlsafe_b64encode(b).decode().rstrip("=")


class Lab:
    """host：App 看到的服务器地址。nic：服务器自己上网用的网卡（和 App 同一台机器时必须指定，不然会绕圈）。"""

    def __init__(self, xray, work, host, client_config, nic=None, port=24555):
        self.xray, self.work, self.host, self.nic, self.port = xray, work, host, nic, port
        self.client_config = client_config  # 链接 -> 服务端下发给 App 的完整配置（dict）
        self.token = "YUHAI-" + secrets.token_hex(8)
        self.hits, self.proc, self.log = [], None, None
        os.makedirs(work, exist_ok=True)
        self.ss_key = b64(secrets.token_bytes(16))
        self.uuid, self.sid = str(uuid.uuid4()), secrets.token_hex(4)
        self.reality, self.wg_server, self.wg_client = keypair(), keypair(), keypair()

    # ---- 服务器 ----

    def config(self):
        sockopt = {"domainStrategy": "UseIPv4", **({"interface": self.nic} if self.nic else {})}
        return {
            "log": {"loglevel": "info"},
            "dns": {"servers": ["https://1.1.1.1/dns-query"], "queryStrategy": "UseIPv4", "tag": "dns-in"},
            "inbounds": [
                {"tag": "ss", "listen": "0.0.0.0", "port": SS, "protocol": "shadowsocks",
                 "settings": {"method": "2022-blake3-aes-128-gcm", "password": self.ss_key, "network": "tcp,udp"}},
                {"tag": "vless", "listen": "0.0.0.0", "port": VLESS, "protocol": "vless",
                 "settings": {"clients": [{"id": self.uuid, "flow": "xtls-rprx-vision"}], "decryption": "none"},
                 "streamSettings": {"network": "raw", "security": "reality", "realitySettings": {
                     "target": f"127.0.0.1:{SITE}", "serverNames": [SNI],
                     "privateKey": b64url(self.reality[0]), "shortIds": [self.sid]}}},
                {"tag": "wg", "listen": "0.0.0.0", "port": WG, "protocol": "wireguard",
                 "settings": {"secretKey": b64(self.wg_server[0]), "mtu": 1420,
                              "peers": [{"publicKey": b64(self.wg_client[1]), "allowedIPs": ["10.66.0.2/32"]}]}},
            ],
            "outbounds": [
                {"tag": "out", "protocol": "freedom", "streamSettings": {"sockopt": sockopt}},
                # 内核默认不许代理进来的流量去本机地址，这里只对这个小网页放行。
                {"tag": "mark", "protocol": "freedom",
                 "settings": {"redirect": f"127.0.0.1:{WEB}", "finalRules": [{"action": "allow"}]}},
                {"tag": "dns-out", "protocol": "dns"},
                {"tag": "block", "protocol": "blackhole"},
            ],
            "routing": {"domainStrategy": "AsIs", "rules": [
                {"type": "field", "ip": [MARK], "outboundTag": "mark"},
                {"type": "field", "ip": [FAR], "outboundTag": "block"},
                {"type": "field", "inboundTag": ["wg"], "network": "udp", "port": "53", "outboundTag": "dns-out"},
                {"type": "field", "network": "tcp,udp", "outboundTag": "out"}]},
        }

    def start(self):
        cert = os.path.join(self.work, "site")
        subprocess.run([self.xray, "tls", "cert", "-domain=" + SNI, "-name=" + SNI, "-expire=72h", "-json=false",
                        "-file=" + cert], check=True, stdout=subprocess.DEVNULL, timeout=120)
        # Xray 把椭圆曲线钥匙也标成 RSA，Python 不认，改回通用的标记。
        with open(cert + ".key", "r+") as f:
            key = f.read().replace("RSA PRIVATE KEY", "PRIVATE KEY")
            f.seek(0)
            f.truncate()
            f.write(key)
        self._web()
        self._site(cert)
        with open(os.path.join(self.work, "server.json"), "w") as f:
            json.dump(self.config(), f, indent=1)
        self.up()

    def up(self):
        """开服务器，等到端口真的能连上。"""
        self.log = open(os.path.join(self.work, "server.log"), "ab")
        self.proc = subprocess.Popen([self.xray, "run", "-c", os.path.join(self.work, "server.json")],
                                     stdout=self.log, stderr=subprocess.STDOUT)
        end = time.time() + 60
        while time.time() < end:
            if self.proc.poll() is not None:
                raise SystemExit("测试服务器没起来，看 server.log")
            try:
                socket.create_connection(("127.0.0.1", SS), 1).close()
                return
            except OSError:
                time.sleep(.3)
        raise SystemExit("测试服务器 60 秒没有回应")

    def down(self):
        """关服务器：模拟线路突然断掉。"""
        if self.proc:
            self.proc.kill()
            self.proc.wait(20)
            self.proc = None
        if self.log:
            self.log.close()
            self.log = None

    # ---- 本机的小网页 ----

    def _web(self):
        lab = self
        blob = secrets.token_bytes(1 << 20)

        class Page(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.0"

            def do_GET(self):
                url = urllib.parse.urlparse(self.path)
                lab.hits.append((time.time(), self.server.name, self.path))
                if url.path == "/big":  # 测速用
                    mb = int(urllib.parse.parse_qs(url.query).get("mb", ["20"])[0])
                    self.send_response(200)
                    self.send_header("Content-Length", str(mb << 20))
                    self.end_headers()
                    try:
                        for _ in range(mb):
                            self.wfile.write(blob)
                    except OSError:
                        pass
                    return
                if url.path == "/slow":  # 一秒一点，发这么多秒：看中间断过网，没传完的接不接得上
                    s = int(urllib.parse.parse_qs(url.query).get("s", ["60"])[0])
                    self.send_response(200)
                    self.send_header("Content-Length", str(s << 10))
                    self.end_headers()
                    try:
                        for i in range(s):
                            self.wfile.write(blob[i << 10:(i + 1) << 10])
                            self.wfile.flush()
                            time.sleep(1)
                    except OSError:
                        pass
                    return
                body = (lab.token if self.server.name == "mark" else "OPEN").encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *_):
                pass

        # mark 只听本机，外面只有经过隧道才到得了；open 谁都能连，用来看「拦住流量」时是不是真的出不去。
        for name, addr, port in (("mark", "127.0.0.1", WEB), ("open", "0.0.0.0", OPEN)):
            s = http.server.ThreadingHTTPServer((addr, port), Page)
            s.name, s.daemon_threads = name, True
            threading.Thread(target=s.serve_forever, daemon=True).start()

    def _site(self, cert):
        """Reality 要借一个真的 TLS 1.3 网站握手，这里自己起一个。"""
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.minimum_version = ssl.TLSVersion.TLSv1_3
        ctx.set_alpn_protocols(["h2", "http/1.1"])
        ctx.load_cert_chain(cert + ".crt", cert + ".key")
        s = socket.create_server(("127.0.0.1", SITE), backlog=64)

        def serve(c):
            try:
                c.settimeout(20)
                with ctx.wrap_socket(c, server_side=True) as t:
                    t.recv(1024)
            except OSError:
                pass

        def loop():
            while True:
                c, _ = s.accept()
                threading.Thread(target=serve, args=(c,), daemon=True).start()

        threading.Thread(target=loop, daemon=True).start()

    # ---- 给 App 的线路 ----

    def links(self):
        q = urllib.parse.urlencode({"security": "reality", "encryption": "none", "type": "tcp", "sni": SNI, "fp": "chrome",
                                    "flow": "xtls-rprx-vision", "pbk": b64url(self.reality[1]), "sid": self.sid})
        ss = b64url(f"2022-blake3-aes-128-gcm:{self.ss_key}".encode())
        return {"e1": f"ss://{ss}@203.0.113.10:{SS}#ss", "e2": f"vless://{self.uuid}@203.0.113.10:{VLESS}?{q}#vless"}

    def lines(self):
        out = []
        # 一个地区一条，测试脚本点地区名就能选中。
        for id_, proto, code, city in (("e1", "SHADOWSOCKS", "SG", "新加坡"), ("e2", "VLESS", "HK", "香港")):
            cfg = self.client_config(self.links()[id_])
            for o in cfg["outbounds"]:
                if o.get("tag") == "proxy":
                    o["settings"]["address"] = self.host  # 服务端的解析不收内网地址，这里换成测试机的
            out.append({"id": id_, "name": f"实测 {proto}", "code": code, "city": city, "region": "ASIA",
                        "protocol": proto, "udp": True, "config": cfg})
        out.append({"id": "w3", "name": "实测 WireGuard", "code": "JP", "region": "ASIA", "probe": [self.host, OPEN],
                    "wg": {"endpoint": f"{self.host}:{WG}", "server_public_key": b64(self.wg_server[1]),
                           "address": "10.66.0.2/32", "dns": ["1.1.1.1"], "mtu": 1280,
                           "interface_private_key": b64(self.wg_client[0])}})
        return out

    def query(self, **more):
        """App 的启动参数。"""
        raw = json.dumps({"lines": self.lines()}, ensure_ascii=False, separators=(",", ":")).encode()
        return urllib.parse.urlencode({**more, "control": self.port, "lab": b64url(raw)})

    def close(self):
        """钥匙只用这一次，跑完就删，不跟着结果传上去。"""
        self.down()
        for name in ("server.json", "site.key", "site.crt"):
            path = os.path.join(self.work, name)
            if os.path.exists(path):
                os.remove(path)


def egresscheck(command):
    """用服务端的真代码把一条线路变成下发给 App 的配置。command 例：['./egresscheck']。"""
    def run(link):
        r = subprocess.run([*command, "-tun"], input=link.encode(), capture_output=True, timeout=120)
        if r.returncode:
            raise SystemExit("egresscheck：" + r.stderr.decode("utf-8", "replace"))
        return json.loads(r.stdout)
    return run


class App:
    """问 App 现在什么状态、某段文字在屏幕哪里（lib/preview/control.dart）。"""

    def __init__(self, port=24555):
        self.base = f"http://127.0.0.1:{port}"
        self.open = urllib.request.build_opener(urllib.request.ProxyHandler({})).open

    def get(self, path, timeout=20, /, **q):
        with self.open(self.base + path + ("?" + urllib.parse.urlencode(q) if q else ""), timeout=timeout) as r:
            return json.load(r)

    def ready(self, seconds=90):
        end = time.time() + seconds
        while time.time() < end:
            try:
                return self.get("/state", 5)
            except (OSError, ValueError):
                time.sleep(.5)
        raise TimeoutError("App 一直没有回应")

    def wait(self, *status, seconds=60):
        """等到其中一种状态，返回 (状态, 用了几秒)。"""
        start, last = time.time(), None
        while time.time() - start < seconds:
            try:
                last = self.get("/state", 5)
                if last["status"] in status:
                    return last, time.time() - start
            except (OSError, ValueError):
                pass
            time.sleep(.2)
        raise TimeoutError(f"{seconds} 秒没有等到 {'/'.join(status)}，现在是 {last}")

    def find(self, text, seconds=10, best=None):
        """看得见、点得到的那段文字：{'text','x','y','h'}，单位是真实像素。"""
        end = time.time() + seconds
        while time.time() < end:
            try:
                hit = self.get("/find", 5, text=text)
                if hit:
                    return max(hit, key=best) if best else hit[0]
            except (OSError, ValueError):
                pass
            time.sleep(.3)
        raise TimeoutError(f"屏幕上没有「{text}」")
