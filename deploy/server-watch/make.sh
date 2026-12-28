#!/usr/bin/env bash
# 生成两个可以在 Mac 上双击的文件：「装自动报警」和「接上报警机器人」。只在本地生成，不连服务器。
# 用法：bash deploy/server-watch/make.sh 输出目录      （约 2 秒；先跑 python3 -B deploy/server-watch/test_watch.py）
set -euo pipefail
cd "$(dirname "$0")"; OUT=${1:?请写输出目录}; mkdir -p "$OUT"
FILES=$(tar --owner=0 --group=0 --sort=name --mtime='2026-01-01' -czf - yuhai-watch yuhai-watch.service yuhai-watch.timer | base64 -w 0)

{
cat <<'BODY'
#!/bin/bash
# 宇海VPN：给主服务器装自动报警。双击运行，约 40 秒。只装一个检查脚本和一个定时任务，不重启、不改别的。
# 用的是这台 Mac 上已经配好的 ssh 连接「vpn」，文件里没有地址、密码和钥匙。
cd "$(dirname "$0")"; OUT="装自动报警-结果.txt"
ssh -o ServerAliveInterval=15 -o ConnectTimeout=20 vpn 'bash -s' < <(sed -n '/^# ---- 服务器部分开始$/,/^# ---- 服务器部分结束$/p' "$0" | sed '1d;$d') 2>&1 | tee "$OUT"
if [ "${PIPESTATUS[0]}" = 0 ]; then echo "✅ 装好了" | tee -a "$OUT"; else echo "[停止] 没装成，把上面的文字发给 Claude" | tee -a "$OUT"; fi
echo; echo "这个窗口可以关。"
exit 0
BODY
echo '# ---- 服务器部分开始'
echo "FILES=$FILES"
cat remote-install.sh
echo '# ---- 服务器部分结束'
} > "$OUT/装自动报警.command"

cat > "$OUT/接上报警机器人.command" <<'BODY'
#!/bin/bash
# 宇海VPN：把自动报警接到你的 Telegram。双击运行，跟着提示做，约 2 分钟。
# 口令只从这台 Mac 传到你自己的服务器，存在只有管理员能读的文件里；不显示、不写日志，也不会给到 Claude。
clear
cat <<'T'

  把服务器报警接到你的 Telegram，四步：

  ① Telegram 里已经打开 @BotFather（带蓝勾的那个），给它发：/newbot
  ② 它问名字，回：宇海VPN报警
     它再问用户名，回一个以 bot 结尾的英文名，比如 yuhai_alert_888_bot
  ③ 它会回一串口令，像 1234567890:AAxxxxxxxx，把它复制下来
  ④ 回到这个窗口，粘贴（⌘V），按回车。屏幕上看不到字是正常的

T
open 'tg://resolve?domain=BotFather' 2>/dev/null || open 'https://t.me/BotFather' 2>/dev/null
while :; do
  printf '  粘贴口令，按回车：'; IFS= read -rs TOKEN || exit 0; echo
  TOKEN=$(printf '%s' "$TOKEN" | tr -d '[:space:]')
  [ -n "$TOKEN" ] || continue
  printf '%s\n' "$TOKEN" | ssh -o ServerAliveInterval=15 -o ConnectTimeout=20 vpn '/usr/local/sbin/yuhai-watch setup' | while IFS= read -r l; do
    case $l in
      'LINK '*) u=${l#LINK }; b=${u#https://t.me/}; b=${b%%\?*}; c=${u##*start=}
        echo "  ⑤ Telegram 会弹出你的机器人，点下面的「开始」（START）。"; echo "     没弹出来就点这个：$u"
        open "tg://resolve?domain=$b&start=$c" 2>/dev/null || open "$u" 2>/dev/null ;;
      *) echo "  $l" ;;
    esac
  done
  r=${PIPESTATUS[1]}; TOKEN=
  [ "$r" = 0 ] && { echo; echo "  ✅ 接好了。去 Telegram 看看那条消息。这个窗口可以关。"; break; }
  echo; echo "  没接上，再来一次。不想接了就直接关窗口。"; echo
done
exit 0
BODY
chmod +x "$OUT"/*.command; ls -la "$OUT"
