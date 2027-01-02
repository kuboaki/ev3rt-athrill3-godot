# ev3rt-athrill3-godot

実機（LEGO Mindstorms EV3）用にビルドしたEV3RTのアプリを、そのままMacで動かす
シミュレータである。Athrill3がEV3の代わりにアプリを実行し、Godotが3Dの走行体と
コースを受け持つ。

`sample00`、`sample01`、…と、できることを少しずつ増やしながら、アプリを作っては
動かす演習に使う。Godotは開いたままでよい。

```text
アプリ（実機用） ── EV3RT ── Athrill3 ─┬─ 車輪、センサー ── UDP ── Godot
                                       ├─ 音 ────────────── UDP ── Godot
                                       └─ 液晶 ──────────── VNC ── Godot
```

動作中の動画<br />
<a href="https://youtu.be/lD4w-Zhi3D8"><img width="1179" height="745" alt="image" src="https://github.com/user-attachments/assets/ee8f7d56-973a-4442-8514-72a34b5268c7" /></a>

## 用意するもの

AppleシリコンのMac（macOS 14以降）で使う。

| もの | 入れ方 |
|---|---|
| EV3RTの実機の開発環境（`ev3rt-1.1-release`、gcc-arm-none-eabi 6-2017-q2、Ruby、`ev3make`） | 実機用のビルドに使っているものを、そのまま使う |
| `mkimage` | `brew install u-boot-tools` |
| Git、Cコンパイラ、Python 3 | `xcode-select --install` |
| Godot 4.7.1 | <https://godotengine.org/download> |

`ev3make`は、gcc 6-2017-q2をPATHの先頭にして`make`を呼ぶスクリプトである。
gcc 6-2017-q2にPATHが通っているターミナルなら、`ev3make`の代わりに`make`でよい。

gccは、iCloudなどで同期しないフォルダに、配布ファイルから展開して使う。同期や
コピーをすると、中のハードリンクが欠けて動かなくなることがある。

## 準備（最初の1回）

```bash
mkdir -p ~/Projects
cd ~/Projects
git clone https://github.com/kuboaki/ev3rt-athrill3-godot.git
cd ev3rt-athrill3-godot
bash setup.sh
```

`setup.sh`は、ほかの人が作ったものを取り寄せ、必要なものをビルドして`work/`に置く。
もう一度実行しても、済んでいるところは飛ばす。

次に、Godotで`godot/project.godot`を開き、右上の▶ボタンか`Cmd+B`で実行する。
画面は開いたままにする。

## アプリを作って動かす

アプリごとに、次を繰り返す。止めるときは`Ctrl-C`を押す。

```bash
cd ~/Documents/ev3rt-mac/ev3rt-1.1-release/hrp3/sdk/uml_seminar_ev3
ev3make app=sample00
bash ~/Projects/ev3rt-athrill3-godot/run.sh
```

- 引数のない`run.sh`は、今いるフォルダの`app`と`uImage`の新しいほうを使う。
  別のファイルを動かすときは、`run.sh`のあとにパスを書く。名前は`xxx.app`でもよい。
- 実機では、SDカードに入れた複数のアプリから上下ボタンで選び、中央ボタンで実行する。
  `run.sh`は、指定したアプリだけをSDカードのイメージに入れ、中央ボタンも自動で押す。
  そのため、選ぶ操作は要らない。液晶のメニューには、元のファイル名ではなく`APP`と出る。
- `run.sh`を起動し直すと、走行体と荷物は最初の位置に戻る。
- アプリは実機と同じものなので、そのままEV3でも動かせる。
- 待つループには、`tslp_tsk(20 * 1000)`などの休みを入れる。休まないループ（ビジーループ）は、
  実機ではたまたま動いていても、ほかの処理を妨げるので避ける。シミュレータでは動きが遅くなる。
- ビルドの場所は、`hrp3/sdk/`の下の`workspace`や、同じ構成のフォルダでもよい。

`make img=`で作った`uImage`と`hrp`も動かせる。ファイルの種類は、名前ではなく中身で
見分ける。ただし、`ev3rt-1.1-release`で作ったものは、起動でときどき止まる可能性が
ある（[docs/boot.md](docs/boot.md)）。演習では`app=`を勧める。

### 画面の見方

- 左上: Athrill3が動いているか、起動からの時間、実時間に対する速さ（1.0倍なら実時間どおり）
- 右上: EV3の液晶。アプリが表示したものが、そのまま出る
- 右下: 各ポートの値（下の表）
- 左上の表示の下: キー操作

| ポート | 値 |
|---|---|
| A、C（モーター） | Athrill3の起動からの回転角度（度）と、PWMの出力（%） |
| 1、2（タッチ） | 押されていれば1、いなければ0 |
| 3（カラー） | 反射光の強さ（ラインの上は5、外は50） |
| 4（超音波） | 距離（mm）。何もなければ2550 |

モーターの角度は、アプリが`ev3_motor_reset_counts`で0に戻しても、画面では戻らない。

### キー操作

Godotの画面を選んでから押す。

| キー | はたらき |
|---|---|
| `L` | 荷物を載せる、下ろす |
| `B` | 押している間、バンパーを手で押す。離すと戻る |
| `W` | 正面の壁を置く、外す |
| `Space` | 走行体と荷物を最初の位置へ戻す |

シミュレータは、アプリが何を待っているかを調べない。キーは、いつ押しても効く。
`L`で下ろす場所は、走行体が配達先の前で止まっていれば配達先、それ以外は走行体の後ろ
（荷ずれ）になる。

`B`は、待機場所や配達先で、バンパーを押して離すと走り始めるような課題に使う。

### 正面の壁

`sample01`、`sample01-01`などは、正面の壁まで走り、ぶつかったら後退する。このような
アプリを動かすときは、Godotの画面で`W`キーを押して、コースの左端に壁を置く。もう一度
押すと外れる。

壁は、アプリを起動し直してもそのまま残る。ラインをたどるアプリ（`sample02`から先）では、
最初の曲がり角でじゃまになるので、外しておく。Godotを実行し直すと、壁のない状態に戻る。

### モーターとセンサーのポート

| ポート | つなぐもの |
|---|---|
| A、C | 左、右のモーター |
| 1 | タッチセンサー（バンパー） |
| 2 | タッチセンサー（荷台） |
| 3 | カラーセンサー |
| 4 | 超音波センサー |

## 困ったとき

| ようす | 確かめること |
|---|---|
| 走行体が動かない | Godotが▶で実行中か。モーターのポートがAとCか |
| 車輪が片方だけ回る | モーターのポートがAとCか |
| 画面の左上に「Athrill 停止中」と出る | `run.sh`でアプリを起動したか。起動していれば、`out/console.log` |
| `sample01`などで、正面の壁がない | `W`キーで壁を置いたか |
| `sample02`などが、最初の曲がり角で止まる | 正面の壁が残っていないか。`W`キーで外す |
| `L`や`B`や`W`が効かない | Godotの画面を選んでいるか |
| 画面の左上に「実時間より遅れています」と出る、動きが遅い | 起動中の数秒間は、遅れてもよい。続くときは、待つループに`tslp_tsk(20 * 1000)`などの休みがあるか（[docs/link.md](docs/link.md)）。休まないループでは遅くなる。動く距離は変わらない |
| 液晶が出ない | ほかのVNCビューアーをつないでいないか（つなげるのは1つだけ） |
| `setup.sh`がローダーで止まる | `work/loader.log`。コンパイラが6-2017-q2か。`clang: error`と出るなら、gccを配布ファイルから展開し直す |

Athrill3の記録は`out/console.log`に残る。Godotを使わずに、液晶の画像だけを確かめる
こともできる（20秒分。画像は`out/`にできる）。

```bash
CHECK=20 bash ~/Projects/ev3rt-athrill3-godot/run.sh
```

## フォルダの構成

| 場所 | 中身 |
|---|---|
| `setup.sh` | 準備。取り寄せとビルド |
| `run.sh` | アプリの起動 |
| `athrill/` | Athrill3の設定（`device.txt`）と、Godotにつなぐプラグイン（`plugin/`） |
| `godot/` | Godotのプロジェクト |
| `tools/` | SDカードのイメージと、液晶の画像を作る道具 |
| `docs/` | しくみと、確かめた結果 |
| `work/` | 取り寄せたものと、ビルドしたもの（Git管理外） |
| `out/` | 実行の記録（Git管理外） |

docsには次の文書がある。

- [boot.md](docs/boot.md): EV3RTの起動とローダー
- [link.md](docs/link.md): Godotとの通信、走行体の動き
- [sound.md](docs/sound.md): 音
- [results.md](docs/results.md): アプリごとの確認の結果

## ほかの人が作ったもの

リポジトリには入れず、`setup.sh`が版を決めて取り寄せる。

| もの | 版 | 使い方 |
|---|---|---|
| [Athrill3](https://github.com/hakoniwalab/athrill-target-arm926) | v0.1.0 | 配布版を取り寄せる |
| [athrill-device](https://github.com/hakoniwalab/athrill-device) | `d4ff4b1` | ヘッダーとモーターの計算を、プラグインのビルドに使う |
| [ev3rt-hrp3](https://github.com/ev3rt-git/ev3rt-hrp3) | `611e983` | ローダーをビルドする |

2027-01-01より前の3つの試行（`ev3rt-athrill3-trial`、`godot-udp-study`、
`godot-sound-study`）は、タグ`studies-2027-01-01`で見られる。
