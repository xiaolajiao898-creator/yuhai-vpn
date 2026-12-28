#!/bin/bash
# 模拟器开好以后由云端调用：android.sh pages|tunnel 结果目录
set -uo pipefail
what=$1 out=$2 here=$(dirname "$0")
export PYTHONDONTWRITEBYTECODE=1
chmod +x in/xray in/egresscheck
# 手机里用的两个小工具（上网、看屏幕），现编一份。
sdk=${ANDROID_HOME:-$ANDROID_SDK_ROOT}
tools=$(ls -d "$sdk"/build-tools/*/ | sort -V | tail -1)
api=$(ls -d "$sdk"/platforms/android-*/ | sort -V | tail -1)android.jar
javac --release 8 -Xlint:-options -encoding UTF-8 -cp "$api" -d in/fetch "$here/Fetch.java" "$here/Screen.java"
"${tools}d8" --min-api 26 --output in/fetch.jar in/fetch/*.class
bad=0
python3 "$here/android.py" "$what" --app in/demo-x86_64.apk --out "$out" --xray in/xray --egresscheck in/egresscheck --fetch in/fetch.jar || bad=1
if [ "$what" = pages ]; then
  # 顺便看正式代码编出来的包能不能打开。
  python3 "$here/android.py" real --app in/app-x86_64-release.apk --out "$out-real" || bad=1
fi
exit $bad
