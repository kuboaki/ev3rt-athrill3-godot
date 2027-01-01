#!/usr/bin/env bash
# 実機用のアプリ（make app=のapp）か、EV3RTとアプリが1つになったもの（make img=のuImageかhrp）を
# Athrill3で起動し、Godotとつなぐ。
# 使い方: bash run.sh [app、uImage、hrpのどれか]    止めるときは Ctrl-C
# 引数がなければ、今いるフォルダのappとuImageの新しいほうを使う。どちらもなければ同梱のuImageを使う。
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
TRIAL="${HERE}/../ev3rt-athrill3-trial"
IMAGE="${1:-}"
ATHRILL_DIR="${ATHRILL_DIR:-${TRIAL}/work/athrill3-arm926-v0.1.0-macos-arm64}"
OUT="${HERE}/out"
HOURS=3

if [ -z "${IMAGE}" ]; then
    for FILE in "${PWD}/app" "${PWD}/uImage"; do
        [ -f "${FILE}" ] || continue
        if [ -z "${IMAGE}" ] || [ "${FILE}" -nt "${IMAGE}" ]; then
            IMAGE="${FILE}"
        fi
    done
    if [ -n "${IMAGE}" ]; then
        echo "引数がないので、今いるフォルダのappとuImageのうち、新しいほうを使います。"
    else
        IMAGE="${TRIAL}/image/uImage"
        echo "引数がなく、今いるフォルダにappもuImageもないので、同梱のuImageを使います。"
    fi
    echo "使うファイル: ${IMAGE}"
fi
[ -f "${IMAGE}" ] && [ -s "${IMAGE}" ] || {
    echo "ERROR: ファイルがないか、空です: ${IMAGE}" >&2
    exit 1
}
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

# ファイルの種類を、名前ではなく中身の先頭で見分ける。
#   uImage: 27 05 19 56。ELF: 7f 45 4c 46 で始まり、17バイト目が形式、19と20バイト目がCPU。
#   appは形式3（あとから読み込むもの）、hrpは形式2（そのまま起動するもの）。ARMのCPUは40 0。
# 中央ボタン: uImageとhrpなら「Run App」、appなら「Load App」「SD card」「APP」の順に選ぶ。
APP=""
PRESS="6000:centre:down,6200:centre:up"
BYTES="$(head -c 20 "${IMAGE}" | od -An -v -tu1 | tr -s ' \n' ' ')"
read -r -a B <<< "${BYTES}" || true
case "${B[*]:0:4}" in
"39 5 25 86") KIND="uImage" ;;
"127 69 76 70")
    if [ "${B[*]:18:2}" != "40 0" ]; then
        echo "ERROR: 実機（ARM）用のファイルではありません: ${IMAGE}" >&2
        echo "Athrill2用のaspなどは使えません。make app= か make img= で作ったものを渡してください。" >&2
        exit 1
    fi
    KIND="hrp"
    [ "${B[16]}" != "3" ] || KIND="app"
    ;;
*)
    echo "ERROR: app、uImage、hrpのどれでもありません: ${IMAGE}" >&2
    exit 1
    ;;
esac
if [ "${KIND}" = "app" ]; then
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

if [ -n "${APP}" ]; then
    cat <<EOS
アプリ: $(basename "${APP}")
  実機では、SDカードに入れた複数のアプリから上下ボタンで選び、中央ボタンで実行します。
  ここでは、指定したアプリだけをSDカードに入れるので、選ぶ操作は要りません。
  中央ボタンも自動で押し（Load App、SD card、APPの順）、約10秒でアプリが始まります。
  液晶のメニューには、元のファイル名ではなく「APP」と出ます。
EOS
else
    cat <<EOS
アプリ: $(basename "${IMAGE}")（EV3RTとアプリが1つになったもの）
  SDカードは使わないので、アプリを選ぶメニューは出ません。
  中央ボタンを自動で押し（Run App）、約6秒でアプリが始まります。
EOS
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
