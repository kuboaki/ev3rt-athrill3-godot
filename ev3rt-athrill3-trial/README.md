# 実機用のsample04-01-stmをAthrill3で動かす試行

2026-12-31に、`docs/next_steps.md`の案B（ARM926版）を小さく試した記録である。

## 結果

実機用（ARM926）にビルドした`sample04-01-stm`がAthrill3で起動し、液晶に
`P_WAIT_FOR_LOADING`が出た。EV3RT、アプリ、Athrill3のソースは変更していない。

| 試したこと | 結果 |
|---|---|
| `make img=`で作ったuImageを起動 | `P_WAIT_FOR_LOADING`が出た |
| タッチセンサー（ポート2）をONにする | `P_TRANSPORTING`へ進んだ |
| `make app=`で作ったアプリを、SDカードのイメージからローダーで起動 | `P_WAIT_FOR_LOADING`が出た |
| Macでビルド済みの`sample04-01.app`（状態を番号で表示する版） | 荷積み待ちを表す`0`が出た |
| Macでビルド済みの`turn-test-01.app` | 最初の画面が出た |

確認はLinux x86_64で行った。使ったAthrill3は、`versions.txt`の版と、Mac用の
配布版（v0.1.0）と同じコミットからビルドした版の2つで、液晶の画像はすべて
一致した。

続けて、Mac（Appleシリコン）でも確認した。Macの`ev3rt-1.1-release`で
`make app=`したリポジトリ版の`sample04-01-stm`を、Mac用の配布版（v0.1.0）で
起動し、`P_WAIT_FOR_LOADING`が出た（`result/mac_p_wait_for_loading.png`）。
ローダーは同梱の`image/uImage-loader`を使った。

## Macでの動かし方

AppleシリコンのMac（macOS 14以降）とPython 3が要る。初回はAthrill3の配布版を
`work/`へダウンロードする。

```bash
bash run.sh                      # 同梱のimage/uImageを使う
bash run.sh /path/to/uImage      # make img=で作ったuImageを使う
bash run.sh /path/to/xxx.app     # make app=で作ったアプリを使う
```

`image/`、`out/`、`work/`はGitの管理対象外である。クローンし直した場合は、
「uImageの作り方」でできた2つのファイルを`image/uImage`と
`image/uImage-loader`に置く。

アプリの場合は、4 GBのSDカードのイメージ（疎なファイル）を`out/sd.img`に作り、
同梱のローダー`image/uImage-loader`から起動する。別のローダーを使うときは
`LOADER=/path/to/uImage`を付ける。

液晶の画像が`out/lcd-*.png`に、コンソール出力が`out/console.log`にできる。
最後の画像に`P_WAIT_FOR_LOADING`が出ていればよい。

荷物を載せた状態（仮想時間14秒でポート2のタッチをON）を試す場合:

```bash
INPUTS=13000:distance_mm:1000,13000:reflected:50,14000:touch_2:1 bash run.sh
```

## 知っておくこと

- EV3RTは起動しただけではアプリを始めない。実機と同じく、中央ボタンで
  「Run App」を選ぶ。`run.sh`は仮想時間6秒から
  このボタンを押す（アプリの場合は、ローダーのメニューでも押す）。
- `P_WAIT_FOR_LOADING`が出るのは、その約5秒後である（アプリ内の
  `dly_tsk(5000U * 1000U)`のため）。
- 液晶の文字が欠けた画像が混じる。アプリが50 msごとに行を消して書き直す
  途中を保存したものと考えられる。
- `mmcsdlib.c:224: Assertion`の表示は、athrill-deviceの説明書にある既知の
  表示である。SDカードがないと、カードのエラーも続けて出る。
- Athrillは、指定した時間で止まったときも終了コード1を返す。
- この設定は実時間に同期しない。20秒分が約10秒で終わった。

## uImageの作り方

| 使ったもの | 版 |
|---|---|
| ev3rt-hrp3 | `611e983`（サブモジュールを含む） |
| アプリ | ev3rt-athrill-godot `7013bc2`の`uml_seminar_ev3/` |
| コンパイラ | GCC 6.3.1（GNU MCU Eclipse版 6.3.1-1.1） |

`uml_seminar_ev3/`を`ev3rt-hrp3/sdk/`へコピーし、その中で実行する。
`mkimage`（u-boot-tools）とRubyも要る。

```bash
make img=sample04-01-stm
```

ローダーは、`ev3rt-hrp3/sdk/firmware/`で作る。

```bash
make img=loader
```

GCC 13.2.1ではコンパイルエラー、10.2.1（xPack版）ではリンクエラーになった。
