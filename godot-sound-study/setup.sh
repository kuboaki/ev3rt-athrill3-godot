#!/usr/bin/env bash
# godot-udp-studyをwork/の中に写し、音の部分を足す。godot-udp-studyは変更しない。
# 使い方: bash setup.sh    （godot-udp-studyや、このフォルダのファイルを変えたら、もう一度実行する）
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
FROM="${HERE}/../godot-udp-study"
STUDY="${HERE}/work/godot-udp-study"

mkdir -p "${STUDY}/work" "${STUDY}/godot"
ln -sfn ../../ev3rt-athrill3-trial "${HERE}/work/ev3rt-athrill3-trial"
cp -R "${FROM}/run.sh" "${FROM}/build_plugin.sh" "${FROM}/plugin" "${STUDY}/"
(cd "${FROM}/godot" && tar cf - --exclude=./.godot .) | (cd "${STUDY}/godot" && tar xf -)
cp -R "${HERE}/godot/." "${STUDY}/godot/"
# 開いたときに元のプロジェクトと区別でき、▶ボタンで音つきの場面が動くようにする。
sed -e 's|^config/name=.*|config/name="auto-transporter-athrill3-sound"|' \
    -e 's|^run/main_scene=.*|run/main_scene="res://SoundMain.tscn"|' \
    "${FROM}/godot/project.godot" > "${STUDY}/godot/project.godot"

bash "${STUDY}/build_plugin.sh"
cc -shared -fPIC -O2 -Wall -Wextra -fvisibility=hidden -DATHRILL_DEVICE_STANDALONE_TYPES \
    -I"${STUDY}/work/athrill-device/include" \
    "${HERE}/plugin/godot_sound.c" -o "${STUDY}/work/godot_sound.so"
echo "音のプラグイン: ${STUDY}/work/godot_sound.so"
echo "Godotで開くプロジェクト: ${STUDY}/godot/project.godot"
