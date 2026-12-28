#!/usr/bin/env bash
# 生成两个可以在 Mac 上双击的文件：「官网上线」和「官网换回旧版」。只在本地生成，不连服务器。
# 用法：bash deploy/site-release/make.sh 输出目录      （约 5 秒，先运行 npm run publish:local）
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:?请写输出目录}; mkdir -p "$OUT"
HERE=deploy/site-release
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
# 只装文件、不装目录：解开时才不会去动服务器上已有的目录。
(cd deploy/site-patch && find . -type f ! -path ./download/Caddyfile | LC_ALL=C sort) > "$TMP/list"
# 文件时间用这次提交的时间：浏览器靠它认出网页换过了，写死的话改版后有人会一直看到旧的。
tar --owner=0 --group=0 --numeric-owner --mtime="$(git log -1 --format=%cI)" \
  -C deploy/site-patch -T "$TMP/list" -cf - | gzip -9n > "$TMP/site.tar.gz"
SUM=$(sha256sum "$TMP/site.tar.gz" | awk '{print $1}')
COMMIT=$(git rev-parse --short HEAD)

UP="$OUT/官网上线.command"
{
cat <<HEAD
#!/bin/bash
# 宇海VPN 官网上线（版本 ${COMMIT}）。双击运行，约 1 分钟。
# 做的事：核对文件 → 上传 → 服务器先留好旧官网 → 换上新网页 → 逐页检查，有一页打不开就自动换回旧的。
# 只换网页。不碰数据库、账户、收款、安装包和服务器配置，也不重启任何服务。
# 用的是这台 Mac 上已经配好的 ssh 连接「vpn」，文件里没有地址、密码和钥匙。
set -euo pipefail
WANT=$SUM
HEAD
cat <<'BODY'
TMP=$(mktemp -d); told=0
bye() { c=$?; rm -rf "$TMP"; if [ "$c" != 0 ] && [ "$told" = 0 ]; then echo; echo "[停止] 中途出错了。把上面的文字发给 Claude。按回车关闭。"; read -r _ || true; fi; }
trap bye EXIT
stop() { told=1; echo; echo "[停止] $1"; echo "把上面的文字发给 Claude。按回车关闭。"; read -r _ || true; exit 1; }
say() { echo; echo "==> $1"; }
SSH=(ssh -o ServerAliveInterval=15 -o ConnectTimeout=20 vpn)

say "1/4 核对文件"
D=-D; echo QQ== | base64 -D >/dev/null 2>&1 || D=-d
sed '1,/^__DATA__$/d' "$0" | base64 "$D" > "$TMP/site.tar.gz" || stop "这个文件不完整，重新下载一次。什么都没改。"
GOT=$( (shasum -a 256 "$TMP/site.tar.gz" 2>/dev/null || sha256sum "$TMP/site.tar.gz") | awk '{print $1}')
[ "$GOT" = "$WANT" ] || stop "这个文件不完整，重新下载一次。什么都没改。"
echo "  没问题"

say "2/4 上传到服务器"
ok=0
for i in 1 2 3 4; do
  if "${SSH[@]}" 'umask 077; mkdir -p /root/yuhai-site-up && cat > /root/yuhai-site-up/site.tar.gz' < "$TMP/site.tar.gz"; then ok=1; break; fi
  echo "  没传完，重试 $i"; sleep 3
done
[ "$ok" = 1 ] || stop "连不上服务器。线上官网没有改动。"
echo "  传好了"

say "3/4 换上新官网"
"${SSH[@]}" 'bash -s' -- /root/yuhai-site-up/site.tar.gz "$WANT" < <(sed -n '/^# ---- 服务器部分开始$/,/^# ---- 服务器部分结束$/p' "$0" | sed 's/^#| \{0,1\}//') || stop "新官网没有换上，线上还是旧的。"

say "4/4 从这台电脑打开看一次"
if curl -s -m 30 https://yhvpn.io/ | grep -q 'data-stage'; then echo "  看到的是新官网"; else echo "  这台电脑看到的还是旧页面，等一两分钟刷新再看"; fi
echo; echo "✅ 官网已经上线。想换回旧的，双击「官网换回旧版」。按回车关闭。"
read -r _ || true
exit 0
BODY
echo '# ---- 服务器部分开始'
sed 's/^/#| /' $HERE/remote-install.sh
echo '# ---- 服务器部分结束'
echo '__DATA__'
base64 -w 120 "$TMP/site.tar.gz"
} > "$UP"

DOWN="$OUT/官网换回旧版.command"
{
cat <<'BODY'
#!/bin/bash
# 宇海VPN：把官网换回上线前那一份。双击运行，约 10 秒。只换网页，别的都不动。
set -euo pipefail
stop() { echo; echo "[停止] $1"; echo "把上面的文字发给 Claude。按回车关闭。"; read -r _ || true; exit 1; }
echo "==> 换回旧官网"
ssh -o ServerAliveInterval=15 -o ConnectTimeout=20 vpn 'bash -s' < <(sed -n '/^# ---- 服务器部分开始$/,/^# ---- 服务器部分结束$/p' "$0" | sed 's/^#| \{0,1\}//') || stop "没有换成。"
echo; echo "✅ 已经换回旧官网。按回车关闭。"
read -r _ || true
exit 0
BODY
echo '# ---- 服务器部分开始'
sed 's/^/#| /' $HERE/remote-rollback.sh
echo '# ---- 服务器部分结束'
} > "$DOWN"
chmod +x "$UP" "$DOWN"
ls -la "$OUT" | tail -2
