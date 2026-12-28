#!/usr/bin/env bash
# 生成两个可以在 Mac 上双击的文件：「备份存到这台Mac」和「不再存备份到这台Mac」。只在本地生成。
# 用法：bash deploy/mac-backup/make.sh 输出目录
set -euo pipefail
cd "$(dirname "$0")"; OUT=${1:?请写输出目录}; mkdir -p "$OUT"
{
cat <<'BODY'
#!/bin/bash
# 宇海VPN：以后每天自动把服务器的数据库备份抄一份到这台 Mac 的「宇海VPN备份」文件夹。双击运行，约 20 秒。
# 只加一个开机自动运行的小任务（系统会提示「后台项目已添加」，正常）。不装软件，不改别的。
cd "$(dirname "$0")"; OUT="$PWD/备份存到这台Mac-结果.txt"; : > "$OUT"
say() { echo "$1" | tee -a "$OUT"; }
D="$HOME/宇海VPN备份"; S="$HOME/Library/Application Support/YuhaiBackup"; P="$HOME/Library/LaunchAgents/io.yhvpn.backup.plist"; J=io.yhvpn.backup; G=gui/$(id -u)
umask 077; mkdir -p "$D" "$S" "$HOME/Library/LaunchAgents"; chmod 700 "$D" "$S"
sed -n '/^# ---- 抄备份开始$/,/^# ---- 抄备份结束$/p' "$0" | sed '1d;$d' > "$S/pull.sh"
cat > "$P" <<X
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$J</string>
<key>ProgramArguments</key><array><string>/bin/bash</string><string>$S/pull.sh</string></array>
<key>StartInterval</key><integer>1800</integer>
<key>RunAtLoad</key><true/>
<key>ProcessType</key><string>Background</string>
<key>StandardErrorPath</key><string>$S/err.txt</string>
</dict></plist>
X
chmod 644 "$P"; plutil -lint -s "$P" || { say "[停止] 定时任务的文件不对"; exit 1; }
say "==> 1/2 装上定时任务"
launchctl bootout "$G/$J" 2>/dev/null; sleep 1
rm -f "$S/last-ok" "$S/err.txt"
launchctl bootstrap "$G" "$P" || { say "[停止] 系统不让加定时任务"; exit 1; }
say "==> 2/2 让它自己跑第一次"
for _ in $(seq 1 45); do [ -e "$S/last-ok" ] && break; sleep 2; done
if [ -e "$S/last-ok" ]; then
  f=$(find "$D" -maxdepth 1 -name 'yuhai-*.dump' | sort | tail -1)
  say "  抄到了 ${f##*/}（$(($(wc -c < "$f") / 1024)) KB），和服务器上那份一模一样"; say "  放在 $D"
  say "  硬盘加密：$(fdesetup status 2>/dev/null | head -1)"
  say "✅ 装好了，以后每天自动存"
else say "$(tail -n 3 "$S/log.txt" 2>/dev/null)"; say "$(tail -n 3 "$S/err.txt" 2>/dev/null)"; say "[停止] 第一次没抄成，把上面的文字发给 Claude"; fi
echo; echo "这个窗口可以关。"
exit 0
BODY
echo '# ---- 抄备份开始'
cat pull.sh
echo '# ---- 抄备份结束'
} > "$OUT/备份存到这台Mac.command"
cat > "$OUT/不再存备份到这台Mac.command" <<'BODY'
#!/bin/bash
# 宇海VPN：停掉「每天把备份抄到这台 Mac」。已经抄下来的备份留着不删。
launchctl bootout "gui/$(id -u)/io.yhvpn.backup" 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/io.yhvpn.backup.plist"
echo "已经停掉。备份还在「宇海VPN备份」文件夹里。这个窗口可以关。"
exit 0
BODY
chmod +x "$OUT"/*.command; ls -la "$OUT"
