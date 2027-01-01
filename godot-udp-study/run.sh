#!/usr/bin/env bash
# 実機用のuImageまたはアプリ（make app=で作ったもの）をAthrill3で起動し、Godotとつなぐ。
# 使い方: bash run.sh [uImageかアプリ]    止めるときは Ctrl-C
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
TRIAL="${HERE}/../ev3rt-athrill3-trial"
IMAGE="${1:-${TRIAL}/image/uImage}"
ATHRILL_DIR="${ATHRILL_DIR:-${TRIAL}/work/athrill3-arm926-v0.1.0-macos-arm64}"
OUT="${HERE}/out"
HOURS=3

[ -f "${IMAGE}" ] || { echo "ERROR: ファイルがありません: ${IMAGE}" >&2; exit 1; }
[ -x "${ATHRILL_DIR}/bin/athrill3-arm926" ] || {
    echo "ERROR: Athrill3がありません: ${ATHRILL_DIR}" >&2
    echo "先に ev3rt-athrill3-trial/run.sh を一度動かすと、ダウンロードされます。" >&2
    exit 1
}
IMAGE="$(cd "$(dirname "${IMAGE}")" && pwd)/$(basename "${IMAGE}")"
if [ ! -f "${HERE}/work/godot_link.so" ] ||
    [ "${HERE}/plugin/godot_link.c" -nt "${HERE}/work/godot_link.so" ]; then
    bash "${HERE}/build_plugin.sh"
fi

# 中央ボタン: uImageなら「Run App」、アプリなら「Load App」「SD card」、アプリ名の順に選ぶ。
APP=""
PRESS="6000:centre:down,6200:centre:up"
if [ "$(head -c 4 "${IMAGE}" | tail -c 3)" = "ELF" ]; then
    APP="${IMAGE}"
    IMAGE="${LOADER:-${TRIAL}/image/uImage-loader}"
    [ -f "${IMAGE}" ] || { echo "ERROR: ローダーがありません: ${IMAGE}" >&2; exit 1; }
    PRESS="${PRESS},8000:centre:down,8200:centre:up,10000:centre:down,10200:centre:up"
fi
export BUTTONS="${PRESS}"

mkdir -p "${OUT}"
cp "${ATHRILL_DIR}/ev3.dtb" "${ATHRILL_DIR}/memory.txt" "${HERE}/device.txt" \
    "${HERE}/work/godot_link.so" "${OUT}/"
cd "${OUT}"
if [ -n "${APP}" ]; then
    python3 "${TRIAL}/mksdcard.py" "${APP}" sd.img
    echo 'DEVICE_CONFIG_SDCARD_IMAGE sd.img' >> device.txt
fi

echo "Athrill3を起動します。Godotの画面にEV3の液晶が出ます。止めるときは Ctrl-C。"
echo "記録: ${OUT}/console.log"
status=0
python3 "${ATHRILL_DIR}/bin/athrill3-arm926-boot" "${ATHRILL_DIR}/bin/athrill3-arm926" \
    -m memory.txt -d device.txt -t "$((HOURS * 3600 * 300000000))" \
    "${IMAGE}" > console.log 2>&1 || status=$?
if [ "${status}" -ne 0 ] && ! grep -q 'EXIT for timeout' console.log; then
    echo "Athrill3が止まりました（終了コード ${status}）。記録の最後:" >&2
    tail -5 console.log >&2
fi
