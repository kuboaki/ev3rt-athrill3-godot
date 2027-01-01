#!/usr/bin/env bash
# Athrill3とGodotをつなぐプラグインを、work/godot_link.soに作る。
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# Athrill3の配布版v0.1.0と同じ版。ヘッダーと、モーターの計算（MITライセンス）を使う。
REV="d4ff4b17ddbd1f478d35c0ed96ebd67cae3dbe3f"
DEVICE="${HERE}/work/athrill-device"

mkdir -p "${HERE}/work"
if [ ! -d "${DEVICE}/.git" ]; then
    git init -q "${DEVICE}"
    git -C "${DEVICE}" remote add origin https://github.com/hakoniwalab/athrill-device.git
fi
if [ "$(git -C "${DEVICE}" rev-parse -q --verify HEAD || true)" != "${REV}" ]; then
    git -C "${DEVICE}" fetch -q --depth 1 origin "${REV}"
    git -C "${DEVICE}" checkout -q --detach "${REV}"
fi

cc -shared -fPIC -O2 -Wall -Wextra -fvisibility=hidden -DATHRILL_DEVICE_STANDALONE_TYPES \
    -I"${DEVICE}/include" -I"${DEVICE}/src/models" -I"${DEVICE}/board/ev3/src" \
    "${HERE}/plugin/godot_link.c" \
    "${DEVICE}/board/ev3/src/ev3_motors.c" "${DEVICE}/src/models/ev3_config.c" \
    -lm -o "${HERE}/work/godot_link.so"
echo "プラグイン: ${HERE}/work/godot_link.so"
