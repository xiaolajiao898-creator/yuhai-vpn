# 在服务器上运行（由「官网换回旧版」传进来）。把上线前那一份官网换回来。
set -euo pipefail
SITE=${SITE:-/opt/yuhai-vpn/site}
fail() { echo "[失败] $1"; exit 1; }
OLD=$(cat "$SITE.previous" 2>/dev/null || true)
[ -n "$OLD" ] && [ -f "$OLD/index.html" ] || fail "没有找到上线前留下的旧官网，什么都没改"
# 上线之后新放进来的安装包，旧的那份里没有，补过去再换。
if [ -d "$SITE/download" ]; then mkdir -p "$OLD/download"; cp -aln "$SITE/download/." "$OLD/download/" 2>/dev/null || true; fi
TS=$(date +%Y%m%d-%H%M%S)
# 下载页要用旧的那一页。
mv "$SITE" "$SITE.replaced-$TS"
mv "$OLD" "$SITE"
rm -f "$SITE.previous"
c=$(curl -sk -m 15 -o /dev/null -w '%{http_code}' --resolve yhvpn.io:443:127.0.0.1 https://yhvpn.io/ || true)
echo "  首页 $c；新官网留在 $SITE.replaced-$TS"
[ "$c" = 200 ] || fail "旧官网打不开，把这段文字发给 Claude"
