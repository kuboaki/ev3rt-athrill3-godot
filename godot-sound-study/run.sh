#!/usr/bin/env bash
# godot-udp-study/run.shと同じ使い方で、音も出す。先に setup.sh を一度実行しておく。
# 使い方: bash run.sh [app、uImage、hrpのどれか]              音はGodotから出る
#         SOUND=mac bash run.sh [app、uImage、hrpのどれか]    音はAthrill3がMacのスピーカーへ直接出す
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
STUDY="${HERE}/work/godot-udp-study"
SOUND="${SOUND:-godot}"
FROM="${ATHRILL_DIR:-${HERE}/../ev3rt-athrill3-trial/work/athrill3-arm926-v0.1.0-macos-arm64}"

[ -f "${STUDY}/work/godot_sound.so" ] || {
    echo "ERROR: 先に bash ${HERE}/setup.sh を実行してください。" >&2
    exit 1
}
[ -f "${FROM}/ev3.dtb" ] || {
    echo "ERROR: Athrill3がありません: ${FROM}" >&2
    exit 1
}
FROM="$(cd "${FROM}" && pwd)"

# 配布版のAthrill3には手を付けず、設定ファイルだけをwork/に写して使う。
ATHRILL="${HERE}/work/athrill3"
mkdir -p "${ATHRILL}"
ln -sfn "${FROM}/bin" "${ATHRILL}/bin"
cp "${FROM}/memory.txt" "${FROM}/ev3.dtb" "${ATHRILL}/"
cp "${HERE}/../godot-udp-study/device.txt" "${STUDY}/device.txt"
case "${SOUND}" in
godot)
    # ブザーの部品の名前を、同じ長さの別の名前に変え、音のプラグインをつなぐ。
    # （Athrill3に組み込みの部品は、名前を変えないとプラグインに差し替えられない）
    python3 - "${ATHRILL}/ev3.dtb" <<'EOS'
import sys
data = open(sys.argv[1], "rb").read()
if data.count(b"pwm-beeper\0") != 1:
    sys.exit("ERROR: ev3.dtbにブザーが見つかりません")
open(sys.argv[1], "wb").write(data.replace(b"pwm-beeper\0", b"godot-horn\0"))
EOS
    cat >> "${STUDY}/device.txt" <<'EOS'
DEVICE_CONFIG_DEVICE_PLUGIN_1 godot-horn=../work/godot_sound.so
DEVICE_CONFIG_GODOT_SOUND_UDP_PORT 17002
EOS
    ;;
mac)
    echo 'DEVICE_CONFIG_BUZZER_SPEAKER 1' >> "${STUDY}/device.txt"
    ;;
*)
    echo "ERROR: SOUNDは godot か mac です: ${SOUND}" >&2
    exit 1
    ;;
esac

ATHRILL_DIR="${ATHRILL}" exec bash "${STUDY}/run.sh" "$@"
