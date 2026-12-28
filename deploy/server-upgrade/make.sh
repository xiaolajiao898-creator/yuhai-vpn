#!/usr/bin/env bash
# 生成两个可以在 Mac 上双击的文件：「更新服务器」和「服务器换回旧程序」。只在本地生成，不连服务器。
# 用法：bash deploy/server-upgrade/make.sh 输出目录      （约 1 分钟；先把 server 的测试全跑过，工作区要干净）
# live.sum / live.version 是线上现在那三个程序的指纹和数据库版本；更新成功后，用这次生成的 new.sum 和新版本号换掉它们。
# 打包机连不上 Go 的包站点时，用 GO_MODFILE 指一份改从官方镜像取包的 go.mod。
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:?请写输出目录}; mkdir -p "$OUT"; H=deploy/server-upgrade
[ -z "$(git status --porcelain -- server apps/admin-web $H)" ] || { echo "工作区有没提交的改动，先提交"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; mkdir -p "$T/p/bin" "$T/p/migrations"
for x in api:yuhai-api admin-api:yuhai-admin-api worker:yuhai-worker; do
  (cd server && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build ${GO_MODFILE:+-modfile=$GO_MODFILE} -trimpath -buildvcs=true -ldflags '-s -w' -o "$T/p/bin/${x#*:}" "./cmd/${x%%:*}")
done
(cd apps/admin-web && npm run -s build >/dev/null && npm run -s test:api >/dev/null)
cp -r apps/admin-web/dist "$T/p/admin-web"; cp $H/smoke.py "$T/p/"; cp $H/live.sum "$T/p/old.sum"; cp $H/live.version "$T/p/from"
FROM=$(cat $H/live.version); TO=$FROM
for f in server/internal/db/migrations/*.sql; do v=$((10#$(basename "$f" | cut -d_ -f1))); [ "$v" -gt "$FROM" ] && { cp "$f" "$T/p/migrations/"; TO=$v; } || true; done
echo "$TO" > "$T/p/to"; (cd "$T/p/bin" && sha256sum yuhai-api yuhai-admin-api yuhai-worker) > "$T/p/new.sum"
tar --owner=0 --group=0 --numeric-owner --sort=name --mtime="$(git log -1 --format=%cI)" -C "$T/p" -cf - . | xz -9e -T1 > "$T/pkg.tar.xz"
SUM=$(sha256sum "$T/pkg.tar.xz" | awk '{print $1}'); COMMIT=$(git rev-parse --short HEAD)
cp "$T/p/new.sum" "$OUT/new.sum"

UP="$OUT/更新服务器.command"
{
cat <<HEAD
#!/bin/bash
# 宇海VPN 更新服务器（版本 ${COMMIT}，数据库 $FROM → ${TO}）。双击运行，约 3 分钟，接口中间会停几秒，网站不受影响。
# 做的事：核对 → 上传 → 服务器自己先备份、再用备份的副本试跑一遍 → 换上新程序 → 逐项检查，有一项不对就自动换回旧程序。
# 用的是这台 Mac 上已经配好的 ssh 连接「vpn」，文件里没有地址、密码和钥匙。
set -euo pipefail
WANT=$SUM
HEAD
cat <<'BODY'
cd "$(dirname "$0")"; OUT="更新服务器-结果.txt"; : > "$OUT"
say() { echo "$1" | tee -a "$OUT"; }
stop() { say ""; say "[停止] $1"; echo "这个窗口可以关。"; exit 1; }
SSH=(ssh -o ServerAliveInterval=15 -o ConnectTimeout=20 vpn); D=/root/yuhai-up
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
say "==> 核对文件"
B=-D; echo QQ== | base64 -D >/dev/null 2>&1 || B=-d
sed '1,/^__DATA__$/d' "$0" | base64 "$B" > "$TMP/pkg.tar.xz" || stop "这个文件不完整。什么都没改。"
GOT=$( (shasum -a 256 "$TMP/pkg.tar.xz" 2>/dev/null || sha256sum "$TMP/pkg.tar.xz") | awk '{print $1}')
[ "$GOT" = "$WANT" ] || stop "这个文件不完整。什么都没改。"
# 上一次还在跑（窗口被关掉、或者点了两次）：不重新来，接着看它跑。
now=""; for i in 1 2 3 4; do now=$("${SSH[@]}" "grep -qa run.sh /proc/\$(cat $D/pid 2>/dev/null || echo x)/cmdline 2>/dev/null && echo busy || echo free") && break; sleep 3; done
[ -n "$now" ] || stop "连不上服务器。什么都没改。"
if [ "$now" = busy ]; then say "==> 上一次更新还在跑，接着看"; else
say "==> 上传"
ok=0; for i in 1 2 3 4; do
  if "${SSH[@]}" "umask 077; mkdir -p $D && cat > $D/pkg.tar.xz" < "$TMP/pkg.tar.xz"; then ok=1; break; fi; echo "  没传完，重试 $i"; sleep 3
done; [ "$ok" = 1 ] || stop "连不上服务器。什么都没改。"
sed -n '/^# ---- 服务器部分开始$/,/^# ---- 服务器部分结束$/p' "$0" | sed '1d;$d;s/^#| \{0,1\}//' > "$TMP/run.sh"
"${SSH[@]}" "cat > $D/run.sh && rm -f $D/log.txt $D/status && cd $D && (setsid nohup bash run.sh $WANT > log.txt 2>&1 < /dev/null &) ; sleep 1; echo started" < "$TMP/run.sh" >/dev/null || stop "没能在服务器上开始，再双击一次就行。"
fi
seen=0; miss=0; quiet=0
while :; do
  if r=$("${SSH[@]}" "cat $D/log.txt 2>/dev/null; printf '@@%s' \"\$(cat $D/status 2>/dev/null)\""); then
    miss=0; st=${r##*@@}; log=${r%@@*}; n=$(printf '%s' "$log" | wc -l | tr -d ' ')
    if [ "$n" -gt "$seen" ]; then printf '%s\n' "$log" | sed -n "$((seen+1)),${n}p" | tee -a "$OUT"; seen=$n; quiet=0; else quiet=$((quiet+1)); fi
    [ -n "$st" ] && [ "$st" != running ] && break
    [ "$quiet" -lt 120 ] || stop "服务器那边 6 分钟没有动静，把这份结果发给 Claude。"
  else miss=$((miss+1)); echo "  网络断了一下，服务器那边还在继续（${miss}）"; [ "$miss" -lt 40 ] || stop "一直连不上。服务器会自己跑完或换回去，过一会儿再看。"; fi
  sleep 3
done
say "结果：$st"; echo; echo "这个窗口可以关。"
exit 0
BODY
echo '# ---- 服务器部分开始'
sed 's/^/#| /' $H/remote-upgrade.sh
echo '# ---- 服务器部分结束'
echo '__DATA__'
base64 -w 120 "$T/pkg.tar.xz"
} > "$UP"

DOWN="$OUT/服务器换回旧程序.command"
{
cat <<'BODY'
#!/bin/bash
# 宇海VPN：把服务器上的三个程序和后台网页换回上一次更新之前那份。双击运行，约 15 秒。数据库和用户数据不动。
set -euo pipefail
echo "==> 换回旧程序"
if ssh -o ServerAliveInterval=15 -o ConnectTimeout=20 vpn 'bash -s' < <(sed -n '/^# ---- 服务器部分开始$/,/^# ---- 服务器部分结束$/p' "$0" | sed '1d;$d;s/^#| \{0,1\}//'); then echo; echo "✅ 已经换回。这个窗口可以关。"; else echo; echo "[停止] 没有换成，把上面的文字发给 Claude。"; fi
exit 0
BODY
echo '# ---- 服务器部分开始'
sed 's/^/#| /' $H/remote-rollback.sh
echo '# ---- 服务器部分结束'
} > "$DOWN"
chmod +x "$UP" "$DOWN"; cat "$OUT/new.sum"; ls -la "$OUT"
