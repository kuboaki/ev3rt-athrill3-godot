#!/usr/bin/env bash
# 実機用のアプリ（make app=のapp）か、EV3RTとアプリが1つになったもの（make img=のuImageかhrp）を
# Athrill3で起動し、Godotとつなぐ。先に setup.sh を一度実行しておく。
# 使い方: bash run.sh [app、uImage、hrpのどれか]    止めるときは Ctrl-C
# 引数がなければ、今いるフォルダのappとuImageの新しいほうを使う。
#
# 必要なときだけ、前に付けて使う指定（例: WALL=1 bash run.sh）
#   WALL=1、WALL=0    正面の壁を作る、作らない（指定がなければ、アプリの題名で決める）
#   SOUND=mac         音を、GodotではなくAthrill3からMacのスピーカーへ直接出す
#   CHECK=20          Godotを使わずに20秒分だけ動かし、液晶の画像をout/に残す
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="${HERE}/work"
OUT="${HERE}/out"
ATHRILL_DIR="${ATHRILL_DIR:-${WORK}/athrill3-arm926-v0.1.0-macos-arm64}"
LOADER="${LOADER:-${WORK}/uImage-loader}"
SOUND="${SOUND:-godot}"
CHECK="${CHECK:-}"
IMAGE="${1:-}"
SECONDS_MAX=$((3 * 3600))

fail() { echo "ERROR: $*" >&2; exit 1; }

case "${SOUND}" in godot | mac) ;; *) fail "SOUNDは godot か mac です: ${SOUND}" ;; esac
case "${WALL:-0}" in 0 | 1) ;; *) fail "WALLは 1 か 0 です: ${WALL}" ;; esac
case "${CHECK}" in *[!0-9]*) fail "CHECKは秒数です: ${CHECK}" ;; esac

if [ -z "${IMAGE}" ]; then
    for FILE in "${PWD}/app" "${PWD}/uImage"; do
        [ -f "${FILE}" ] || continue
        if [ -z "${IMAGE}" ] || [ "${FILE}" -nt "${IMAGE}" ]; then
            IMAGE="${FILE}"
        fi
    done
    [ -n "${IMAGE}" ] ||
        fail "今いるフォルダに、appもuImageもありません。アプリをビルドしたフォルダで実行するか、ファイルを指定してください。"
    echo "引数がないので、今いるフォルダのappとuImageのうち、新しいほうを使います。"
    echo "使うファイル: ${IMAGE}"
fi
[ -f "${IMAGE}" ] && [ -s "${IMAGE}" ] || fail "ファイルがないか、空です: ${IMAGE}"
IMAGE="$(cd "$(dirname "${IMAGE}")" && pwd)/$(basename "${IMAGE}")"
[ -x "${ATHRILL_DIR}/bin/athrill3-arm926" ] ||
    fail "Athrill3がありません。先に bash ${HERE}/setup.sh を実行してください。"
for NAME in godot_link godot_sound; do
    if [ ! -f "${WORK}/${NAME}.so" ] ||
        [ "${HERE}/athrill/plugin/${NAME}.c" -nt "${WORK}/${NAME}.so" ]; then
        bash "${HERE}/setup.sh" plugin
        break
    fi
done

# ファイルの種類を、名前ではなく中身の先頭で見分ける。
#   uImage: 27 05 19 56。ELF: 7f 45 4c 46 で始まり、17バイト目が形式、19と20バイト目がCPU。
#   appは形式3（あとから読み込むもの）、hrpは形式2（そのまま起動するもの）。ARMのCPUは40 0。
# 中央ボタン: uImageとhrpなら「Run App」、appなら「Load App」「SD card」「APP」の順に選ぶ。
APP=""
# 起動から約5秒より前にアプリが始まると、超音波センサーの値が正しく読めないことがある。
BUTTONS="6000:centre:down,6200:centre:up"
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
*) fail "app、uImage、hrpのどれでもありません: ${IMAGE}" ;;
esac
if [ "${KIND}" = "app" ]; then
    APP="${IMAGE}"
    IMAGE="${LOADER}"
    [ -f "${IMAGE}" ] || fail "ローダーがありません。先に bash ${HERE}/setup.sh を実行してください。"
    BUTTONS="4500:centre:down,4700:centre:up,5200:centre:down,5400:centre:up,5900:centre:down,6100:centre:up"
fi
export BUTTONS

# 配布版のAthrill3には手を付けず、設定ファイルだけをout/に写して使う。
mkdir -p "${OUT}"
# 前のプラグインは、上書きせずに消してから写す。macOSは、一度使ったプラグインの中身が
# 上書きで変わると、署名が合わないとみなして、起動した直後にAthrill3を強制終了する。
rm -f "${OUT}/godot_link.so" "${OUT}/godot_sound.so"
cp "${ATHRILL_DIR}/ev3.dtb" "${ATHRILL_DIR}/memory.txt" "${HERE}/athrill/device.txt" \
    "${WORK}/godot_link.so" "${WORK}/godot_sound.so" "${OUT}/"
cd "${OUT}"

# 設定から、当てはまる行を除く。
without() {
    grep -Ev "$1" device.txt > device.tmp
    mv device.tmp device.txt
}
if [ -n "${CHECK}" ]; then
    SECONDS_MAX="${CHECK}"
    rm -f lcd-*.pgm lcd-*.png
    without 'PLUGIN|GODOT|SCREEN|REAL_TIME'
    echo 'DEVICE_CONFIG_LCD_FILE lcd' >> device.txt
elif [ "${SOUND}" = "mac" ]; then
    without 'godot-horn|GODOT_SOUND'
    echo 'DEVICE_CONFIG_BUZZER_SPEAKER 1' >> device.txt
else
    # ブザーの部品の名前を、同じ長さの別の名前に変え、音のプラグインをつなぐ。
    # （Athrill3に組み込みの部品は、名前を変えないとプラグインに差し替えられない）
    python3 - ev3.dtb <<'EOS'
import sys
data = open(sys.argv[1], "rb").read()
if data.count(b"pwm-beeper\0") != 1:
    sys.exit("ERROR: ev3.dtbにブザーが見つかりません")
open(sys.argv[1], "wb").write(data.replace(b"pwm-beeper\0", b"godot-horn\0"))
EOS
fi
if [ -n "${APP}" ]; then
    python3 "${HERE}/tools/mksdcard.py" "${APP}" sd.img
    echo 'DEVICE_CONFIG_SDCARD_IMAGE sd.img' >> device.txt
fi

# sample01、sample01-01などは、正面の壁にぶつかるアプリなので、Godotに壁を作らせる。
# アプリの名前は、ファイル名ではなく、アプリが液晶に出す題名（init_fに渡す名前）で見分ける。
if [ -z "${WALL:-}" ]; then
    WALL="$(python3 - "${APP:-${IMAGE}}" <<'EOS'
import re, sys
data = open(sys.argv[1], "rb").read()
print(1 if re.search(rb"\0sample01(-[0-9a-z-]+)?\0", data) else 0)
EOS
)"
fi
# プラグインが、この値をGodotへ送り続ける。
[ -n "${CHECK}" ] || echo "DEVICE_CONFIG_GODOT_FRONT_WALL ${WALL}" >> device.txt

if [ -n "${APP}" ]; then
    cat <<EOS
アプリ: $(basename "${APP}")
  実機では、SDカードに入れた複数のアプリから上下ボタンで選び、中央ボタンで実行します。
  ここでは、指定したアプリだけをSDカードに入れるので、選ぶ操作は要りません。
  中央ボタンも自動で押し（Load App、SD card、APPの順）、約6秒でアプリが始まります。
  液晶のメニューには、元のファイル名ではなく「APP」と出ます。
EOS
else
    cat <<EOS
アプリ: $(basename "${IMAGE}")（EV3RTとアプリが1つになったもの）
  SDカードは使わないので、アプリを選ぶメニューは出ません。
  中央ボタンを自動で押し（Run App）、約6秒でアプリが始まります。
EOS
fi
[ "${WALL}" != 1 ] || echo "正面の壁: あり（Godotがコースに作ります）"
if [ -n "${CHECK}" ]; then
    echo "Athrill3を起動し、${CHECK}秒分だけ動かします（Godotは使いません）。"
else
    echo "Athrill3を起動します。Godotの画面にEV3の液晶が出ます。止めるときは Ctrl-C。"
fi
echo "記録: ${OUT}/console.log"
# -t はクロック数。athrill/device.txtのDEVICE_CPU_FREQ（300 MHz）に合わせる。
# Athrill3は、指定した時間で止まったときも終了コード1を返す。
status=0
python3 "${ATHRILL_DIR}/bin/athrill3-arm926-boot" "${ATHRILL_DIR}/bin/athrill3-arm926" \
    -m memory.txt -d device.txt -t "$((SECONDS_MAX * 300000000))" \
    "${IMAGE}" > console.log 2>&1 || status=$?
if [ "${status}" -ne 0 ] && ! grep -q 'EXIT for timeout' console.log; then
    echo "Athrill3が止まりました（終了コード ${status}）。記録の最後:" >&2
    grep -v '^PROGRESS' console.log | tail -5 >&2 || true
    exit 1
fi
if [ -n "${CHECK}" ]; then
    python3 "${HERE}/tools/pgm2png.py" lcd-*.pgm
    echo "液晶の画像: ${OUT}/lcd-*.png"
fi
