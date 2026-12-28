#!/usr/bin/env bash
# 编译安卓用的 Xray 内核 libv2ray.aar：官方 v26.9.9 的源码，加上旁边那一处补丁。
# 用法：build-libv2ray.sh 输出文件。要 Go 1.27、JDK 17、安卓 NDK r29（页对齐 16 KB）。平时不用跑，
# 编好的那一份放在 core/libv2ray-26.9.9-yh1 分支上，各处按 SHA-256 核对着下载。
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
out="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
lite=d0c6c4ae1b09c912070c8288bd0dbcc2e492ac29
xray=52a412d9e2f5c2a5142b1b4e2ab3771dacb8b120
mobile=v0.0.0-20260908204917-8b95e45f8d3e # 和 AndroidLibXrayLite 的 go.mod 里写的一样

work="$(mktemp -d)"
trap 'chmod -R u+w "$work"; rm -rf "$work"' EXIT
git clone -q --depth 1 --branch v26.9.9 https://github.com/2dust/AndroidLibXrayLite.git "$work/lite"
git clone -q --depth 1 --branch v26.9.9 https://github.com/XTLS/Xray-core.git "$work/xray"
[ "$(git -C "$work/lite" rev-parse HEAD)" = "$lite" ] || { echo "AndroidLibXrayLite 的提交不对"; exit 1; }
[ "$(git -C "$work/xray" rev-parse HEAD)" = "$xray" ] || { echo "Xray-core 的提交不对"; exit 1; }
git -C "$work/xray" apply "$here/xray-wireguard-recovery.patch"

export GOBIN="$work/bin" PATH="$work/bin:$PATH"
go install "golang.org/x/mobile/cmd/gomobile@$mobile" "golang.org/x/mobile/cmd/gobind@$mobile"
cd "$work/lite"
rm -f assets/*.dat # 分流用的地址库，我们的配置不引用
go mod edit -replace "github.com/xtls/xray-core=$work/xray"
go mod tidy
gomobile bind -androidapi 24 -target android/arm64,android/arm,android/amd64 -trimpath \
  -ldflags '-s -w -buildid= -checklinkname=0' -o "$out" ./
ls -l "$out"
