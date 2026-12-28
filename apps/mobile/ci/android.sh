#!/bin/bash
# 模拟器开好以后由云端调用：android.sh pages|tunnel 结果目录
set -uo pipefail
what=$1 out=$2 here=$(dirname "$0")
export PYTHONDONTWRITEBYTECODE=1
chmod +x in/xray in/egresscheck
bad=0
python3 "$here/android.py" "$what" --app in/demo-x86_64.apk --out "$out" --xray in/xray --egresscheck in/egresscheck || bad=1
if [ "$what" = pages ]; then
  # 顺便看正式代码编出来的包能不能打开。
  python3 "$here/android.py" real --app in/app-x86_64-release.apk --out "$out-real" || bad=1
fi
exit $bad
