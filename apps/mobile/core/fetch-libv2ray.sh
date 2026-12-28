#!/usr/bin/env bash
# 下载安卓用的 Xray 内核，核对过再放进 android/app/libs/；手上已经有对的就不下（40 MB）。
# 这一份是 build-libv2ray.sh 编的：官方 26.9.9 加一处补丁。地址钉在那一次提交上，内容不会变。
set -euo pipefail
url=https://raw.githubusercontent.com/xiaolajiao898-creator/yuhai-vpn/92fd7ad6ecaa4952ffafd71201b34f3fd16aae78/libv2ray.aar
sha=aa646f48a03987a9ecdee5e38df9a19b445b9dd8c3e1f5d85e4a849cf81dba8b # android/app/build.gradle.kts 里也有一份
to="$(cd "$(dirname "$0")/../android/app" && pwd)/libs/libv2ray.aar"

right() {
  [ -f "$1" ] || return 1
  if command -v sha256sum >/dev/null; then set -- "$(sha256sum "$1")"; else set -- "$(shasum -a 256 "$1")"; fi
  [ "${1%% *}" = "$sha" ]
}

if right "$to"; then exit 0; fi
mkdir -p "$(dirname "$to")"
curl -fL --retry 3 -o "$to.part" "$url"
if ! right "$to.part"; then
  rm -f "$to.part"
  echo "Xray 内核校验不符，已丢弃" >&2
  exit 1
fi
mv -f "$to.part" "$to"
