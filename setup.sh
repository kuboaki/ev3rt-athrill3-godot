#!/usr/bin/env bash
# 準備をする（最初の1回）。ほかの人が作ったものを取り寄せ、必要なものをビルドして、work/に置く。
# もう一度実行しても、済んでいるところは飛ばす。
# 使い方: bash setup.sh           全部
#         bash setup.sh plugin    プラグインだけを作り直す（run.shが必要なときに使う）
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="${HERE}/work"
GODOT_VERSION="4.7.1"

# Athrill3の配布版
ATHRILL_NAME="athrill3-arm926-v0.1.0-macos-arm64"
ATHRILL_URL="https://github.com/hakoniwalab/athrill-target-arm926/releases/download/v0.1.0"
# 上の配布版と同じ版のathrill-device。プラグインが、ヘッダーとモーターの計算を使う。
DEVICE_URL="https://github.com/hakoniwalab/athrill-device.git"
DEVICE_REV="d4ff4b17ddbd1f478d35c0ed96ebd67cae3dbe3f"
# EV3RT。アプリの起動でときどき止まる問題（SPSRの競合）の修正が入った版。
EV3RT_URL="https://github.com/ev3rt-git/ev3rt-hrp3.git"
EV3RT_REV="611e983"
EV3RT_REF="master"

step() { echo; echo "== $*"; }
fail() { echo "ERROR: $*" >&2; exit 1; }
need() { command -v "$1" > /dev/null || fail "$1 がありません。$2"; }

# 決めた版のソースを取り寄せる。 fetch フォルダ URL 版 [枝]
fetch() {
    local dir="$1" url="$2" rev="$3" ref="${4:-$3}"
    if [ ! -d "${dir}/.git" ]; then
        git init -q "${dir}"
        git -C "${dir}" remote add origin "${url}"
    fi
    if ! git -C "${dir}" rev-parse -q --verify "${rev}^{commit}" > /dev/null; then
        git -C "${dir}" fetch -q origin "${ref}"
    fi
    git -C "${dir}" checkout -q --detach "${rev}"
}

get_athrill() {
    step "Athrill3"
    if [ -n "${ATHRILL_DIR:-}" ]; then
        echo "ATHRILL_DIRのものを使います: ${ATHRILL_DIR}"
        return
    fi
    if [ ! -x "${WORK}/${ATHRILL_NAME}/bin/athrill3-arm926" ]; then
        [ "$(uname -s)-$(uname -m)" = "Darwin-arm64" ] ||
            fail "Athrill3の配布版は、AppleシリコンのMac用です。ほかの環境では、自分でビルドしたものをATHRILL_DIRで指定してください。"
        (cd "${WORK}" &&
            curl -fLO "${ATHRILL_URL}/${ATHRILL_NAME}.tar.gz" &&
            curl -fLO "${ATHRILL_URL}/${ATHRILL_NAME}.tar.gz.sha256" &&
            shasum -a 256 -c "${ATHRILL_NAME}.tar.gz.sha256" &&
            tar xzf "${ATHRILL_NAME}.tar.gz")
    fi
    echo "${WORK}/${ATHRILL_NAME}"
}

build_plugin() {
    step "プラグイン"
    need cc "Xcode Command Line Toolsを入れてください（xcode-select --install）。"
    local device="${WORK}/athrill-device"
    fetch "${device}" "${DEVICE_URL}" "${DEVICE_REV}"
    local flags=(-shared -fPIC -O2 -Wall -Wextra -fvisibility=hidden
        -DATHRILL_DEVICE_STANDALONE_TYPES -I"${device}/include")
    cc "${flags[@]}" -I"${device}/src/models" -I"${device}/board/ev3/src" \
        "${HERE}/athrill/plugin/godot_link.c" \
        "${device}/board/ev3/src/ev3_motors.c" "${device}/src/models/ev3_config.c" \
        -lm -o "${WORK}/godot_link.so"
    cc "${flags[@]}" "${HERE}/athrill/plugin/godot_sound.c" -o "${WORK}/godot_sound.so"
    echo "${WORK}/godot_link.so、${WORK}/godot_sound.so"
}

# ビルドに使われるコンパイラの版と、アセンブラがそろっているかを確かめる。
# （同期やコピーでコンパイラの中のハードリンクが欠けると、Macのclangが呼ばれて失敗する）
check_gcc() {
    local found version as
    found="$(printf 'all:\n\t@arm-none-eabi-gcc -dumpversion; arm-none-eabi-gcc -print-prog-name=as; command -v arm-none-eabi-gcc\n' |
        "$1" -s -f - 2> /dev/null | tail -3 || true)"
    version="$(echo "${found}" | sed -n 1p)"
    as="$(echo "${found}" | sed -n 2p)"
    case "${version}" in
    6.*) ;;
    *) fail "gcc-arm-none-eabi 6-2017-q2が見つかりません（$1 が使う版: ${version:-なし}）。" ;;
    esac
    [ -x "${as}" ] ||
        fail "コンパイラの一部（アセンブラ）がありません: $(echo "${found}" | sed -n 3p)。gcc-arm-none-eabi 6-2017-q2を、配布ファイルから展開し直してください。"
}

build_loader() {
    step "EV3RTのローダー（SDカードのアプリを読み込むもの）"
    local loader="${WORK}/loader-${EV3RT_REV}"
    if [ ! -f "${loader}" ]; then
        # Macでは、実機の開発環境と同じev3makeでビルドする。ev3makeがなければmakeを使う。
        local make="${EV3MAKE:-}"
        if [ -z "${make}" ]; then
            if command -v ev3make > /dev/null; then make="ev3make"; else make="make"; fi
        fi
        need "${make}" "EV3MAKEで場所を指定できます。"
        check_gcc "${make}"
        need ruby "実機の開発環境と同じRubyを入れてください。"
        need mkimage "Homebrewなら brew install u-boot-tools で入ります。"
        echo "EV3RTのソースを取り寄せます（数分かかることがあります）。"
        fetch "${WORK}/ev3rt-hrp3" "${EV3RT_URL}" "${EV3RT_REV}" "${EV3RT_REF}"
        git -C "${WORK}/ev3rt-hrp3" submodule update -q --init
        echo "${make} img=loader でビルドします。記録: ${WORK}/loader.log"
        (cd "${WORK}/ev3rt-hrp3/sdk/firmware" && "${make}" img=loader) \
            > "${WORK}/loader.log" 2>&1 || {
            tail -20 "${WORK}/loader.log" >&2
            fail "ローダーをビルドできませんでした。"
        }
        [ "$(head -c 4 "${WORK}/ev3rt-hrp3/sdk/firmware/uImage" | od -An -tx1 | tr -d ' \n')" = "27051956" ] ||
            fail "できたローダーがuImageではありません。${WORK}/loader.log を見てください。"
        cp "${WORK}/ev3rt-hrp3/sdk/firmware/uImage" "${loader}"
    fi
    cp "${loader}" "${WORK}/uImage-loader"
    echo "${WORK}/uImage-loader（ev3rt-hrp3 ${EV3RT_REV}）"
}

check_godot() {
    step "Godot"
    local godot="${GODOT:-}" found=""
    if [ -z "${godot}" ]; then
        for godot in /Applications/Godot.app/Contents/MacOS/Godot \
            "${HOME}/Applications/Godot.app/Contents/MacOS/Godot" \
            "$(command -v godot || true)"; do
            [ ! -x "${godot}" ] || break
        done
    fi
    [ ! -x "${godot}" ] || found="$("${godot}" --version 2> /dev/null | tail -1 || true)"
    case "${found}" in
    "${GODOT_VERSION}".*) echo "${found}" ;;
    "") echo "見つかりませんでした。Godot ${GODOT_VERSION}を https://godotengine.org/download から入れてください。" ;;
    *) echo "版が違います（${found}）。Godot ${GODOT_VERSION}で確かめています。" ;;
    esac
}

need git "Xcode Command Line Toolsを入れてください（xcode-select --install）。"
need python3 "Xcode Command Line Toolsを入れてください（xcode-select --install）。"
mkdir -p "${WORK}"
case "${1:-all}" in
plugin)
    build_plugin
    ;;
all)
    get_athrill
    build_plugin
    build_loader
    check_godot
    echo
    echo "準備ができました。Godotで次のプロジェクトを開き、▶ボタンを押してください。"
    echo "  ${HERE}/godot/project.godot"
    echo "アプリは、ビルドしたフォルダで次のように起動します。"
    echo "  bash ${HERE}/run.sh"
    ;;
*)
    fail "使い方: bash setup.sh [plugin]"
    ;;
esac
