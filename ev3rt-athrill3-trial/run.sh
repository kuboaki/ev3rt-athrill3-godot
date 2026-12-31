#!/usr/bin/env bash
# 実機用のuImageまたはアプリ（make app=で作ったもの）をAthrill3（ARM926版）で起動し、液晶の画像をout/に保存する。
# 使い方: bash run.sh [uImageかアプリ] [仮想時間の秒数]
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
IMAGE="${1:-${HERE}/image/uImage}"
SECONDS_VIRTUAL="${2:-20}"
NAME="athrill3-arm926-v0.1.0-macos-arm64"
URL="https://github.com/hakoniwalab/athrill-target-arm926/releases/download/v0.1.0"
ATHRILL_DIR="${ATHRILL_DIR:-${HERE}/work/${NAME}}"
OUT="${OUT:-${HERE}/out}"

[ -f "${IMAGE}" ] || { echo "ERROR: ファイルがありません: ${IMAGE}" >&2; exit 1; }
IMAGE="$(cd "$(dirname "${IMAGE}")" && pwd)/$(basename "${IMAGE}")"

if [ ! -x "${ATHRILL_DIR}/bin/athrill3-arm926" ]; then
    if [ "$(uname -s)-$(uname -m)" != "Darwin-arm64" ]; then
        echo "ERROR: 配布版はAppleシリコンのMac用です。ATHRILL_DIRを指定してください。" >&2
        exit 1
    fi
    mkdir -p "${HERE}/work"
    (cd "${HERE}/work" &&
        curl -fLO "${URL}/${NAME}.tar.gz" &&
        curl -fLO "${URL}/${NAME}.tar.gz.sha256" &&
        shasum -a 256 -c "${NAME}.tar.gz.sha256" &&
        tar xzf "${NAME}.tar.gz")
fi

# 中央ボタン: EV3RTの起動後に、uImageなら「Run App」を選ぶ。
# アプリなら「Load App」「SD card」、アプリ名の順に選ぶ。
APP=""
PRESS="6000:centre:down,6200:centre:up"
if [ "$(head -c 4 "${IMAGE}" | tail -c 3)" = "ELF" ]; then
    APP="${IMAGE}"
    IMAGE="${LOADER:-${HERE}/image/uImage-loader}"
    PRESS="${PRESS},8000:centre:down,8200:centre:up,10000:centre:down,10200:centre:up"
fi
export BUTTONS="${BUTTONS:-${PRESS}}"
# センサー入力: 0ミリ秒でタッチ1を離した状態（初期値と同じ）
export INPUTS="${INPUTS:-0:touch_1:0}"

mkdir -p "${OUT}"
rm -f "${OUT}"/lcd-*.pgm "${OUT}"/lcd-*.png
cp "${ATHRILL_DIR}/ev3.dtb" "${ATHRILL_DIR}/memory.txt" "${HERE}/device.txt" "${OUT}/"
cd "${OUT}"
if [ -n "${APP}" ]; then
    python3 "${HERE}/mksdcard.py" "${APP}" sd.img
    echo 'DEVICE_CONFIG_SDCARD_IMAGE sd.img' >> device.txt
fi

# Athrillは、指定したクロック数で止まったときも終了コード1を返す
status=0
python3 "${ATHRILL_DIR}/bin/athrill3-arm926-boot" "${ATHRILL_DIR}/bin/athrill3-arm926" \
    -m memory.txt -d device.txt -t "$((SECONDS_VIRTUAL * 300000000))" \
    "${IMAGE}" > console.log 2>&1 || status=$?
if ! grep -q 'EXIT for timeout' console.log; then
    echo "ERROR: Athrillが途中で終わりました（終了コード ${status}）。${OUT}/console.log を見てください。" >&2
    exit 1
fi
python3 "${HERE}/pgm2png.py" lcd-*.pgm
echo "液晶の画像: ${OUT}/lcd-*.png"
