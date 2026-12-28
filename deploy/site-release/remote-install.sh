# 在服务器上运行（由「官网上线」通过 ssh 传进来）。只动官网目录，不碰数据库、程序、配置，不重启任何服务。
set -euo pipefail
PKG=$1; WANT=$2
SITE=${SITE:-/opt/yuhai-vpn/site}
fail() { echo "[失败] $1"; exit 1; }
[ -f "$SITE/index.html" ] || fail "服务器上没找到官网目录，什么都没改"
[ ! -L "$SITE" ] || fail "官网目录是个快捷方式，和预想的不一样，什么都没改"
[ "$(sha256sum "$PKG" | awk '{print $1}')" = "$WANT" ] || fail "上传的文件不完整，什么都没改。再双击一次"

page() { curl -sk -m 15 -o /dev/null -w '%{http_code}' --resolve yhvpn.io:443:127.0.0.1 "https://yhvpn.io$1" || true; }
latest_before=$(page /download/latest/windows)
TS=$(date +%Y%m%d-%H%M%S)
OLD="$SITE.old-$TS"

# 用硬链接复制一份现在的官网，新网页盖在副本上：安装包不会被重复占地方，旧的一份原样留着。
rm -rf "$SITE.new"
cp -al "$SITE" "$SITE.new"
tar -xzf "$PKG" -C "$SITE.new" --unlink-first --no-same-owner
chmod -R a+rX "$SITE.new"
mv "$SITE" "$OLD"
mv "$SITE.new" "$SITE"
echo "$OLD" > "$SITE.previous"
echo "  旧官网留在 $OLD"

bad=""
for p in / /download/ /register/ /login/ /account/ /i/ABC234 /privacy/ /terms/ \
         /assets/site.css /assets/site.js /assets/stage.js /register/register.js \
         /assets/aili/hi.bin /assets/aili/idle.bin /assets/aili-m/hi.bin /assets/aili-m/idle.bin \
         /assets/img/planet-1920.webp /assets/fonts/yh-800.woff2; do
  c=$(page "$p"); [ "$c" = 200 ] || bad="$bad $p=$c"
done
curl -sk -m 15 --resolve yhvpn.io:443:127.0.0.1 https://yhvpn.io/ | grep -q 'data-stage' || bad="$bad 首页不是新版"
latest_after=$(page /download/latest/windows)
[ "$latest_before" = "$latest_after" ] || bad="$bad 下载入口从 $latest_before 变成 $latest_after"
if [ -n "$bad" ]; then
  mv "$SITE" "$SITE.bad-$TS"; mv "$OLD" "$SITE"; rm -f "$SITE.previous"
  fail "有页面打不开，已经自动换回旧官网：$bad"
fi
rm -f "$PKG"
echo "  18 个地址全部打开正常"
