# EV3の音をGodotで鳴らすスタディ

アプリが`ev3_speaker_play_tone`で出す音を、シミュレーションでも聞こえるようにする
試行である。EV3RT、アプリ、Athrill3は変更していない。`../godot-udp-study`も変更せず、
`work/`に写したものへ音の部分を足す。

```text
ev3_speaker_play_tone ── EV3RT ── PWMとアンプのスイッチ（Athrill3が模擬）
                                   ├─ プラグイン ── UDP ── Godot（SOUND=godot、既定）
                                   └─ Athrill3のブザー ── Macのスピーカー（SOUND=mac）
```

## 結果（2027-01-01）

クラウドのLinux x86_64で、本物のGodot 4.7.1とつなぎ、Godotが出した音を録音して
調べた（4つの場面をつないだ録音は`result/godot_sound.wav`）。
続けて、Mac（Appleシリコン）のGodotでも、直した`horn.c`のアプリの音が鳴ることを
耳で確認した。

| 場面（`sample04-01-stm-name`） | 鳴った音 | 長さ |
|---|---|---|
| 積み込みの時間切れ（`horn_confirmation`） | ド、ファの2回 | 0.40秒 |
| 荷ずれ（`horn_warning`） | ミ、ドの4回 | 0.80秒 |
| 配達先と車庫に到着（`horn_arrived`） | ファ、ファ（ピッ、ピー） | 0.10秒、0.2秒の間、0.30秒 |

- 2027-01-01に直した`horn.c`を使い、`make app=`で作ったアプリで確かめた。下の実機の動画と
  同じく、到着の音が2つに分かれる（鳴り始めの間隔はどちらも約0.3秒）。
- 直す前の`horn.c`は、ミリ秒で渡す`ev3_speaker_play_tone`の長さに、`dly_tsk`用の
  マイクロ秒の値を渡していたので、到着の音が1つにつながっていた。同梱の`uImage`は
  直す前のもので、今もつながって聞こえる。
- 車庫の音まで録るため、自動の確認の終わりを、`work/`の写しだけ2.5秒遅らせた。
  そのままでは、車庫の音の前に録音が終わる。

### 音の高さ

音は、アプリで指定した高さより約14%（2半音ほど）高い。実機も同じだけ高いので、
補正は要らない。実機の音は、`sample04-02`を走らせた動画
（https://youtu.be/-vaPDf_4p_k）の音声から測った。

| 音 | 指定 | 実機 | Godot |
|---|---:|---:|---:|
| ド（`NOTE_C4`） | 262 Hz | 約296 Hz | 297 Hz |
| ミ（`NOTE_E4`） | 330 Hz | 約374 Hz | 約374 Hz |
| ファ（`NOTE_F4`） | 349 Hz | 約396 Hz | 397 Hz |

EV3RTの音の計算は132 MHzのクロックを前提にしているが、Athrill3のEV3ボードは、
この部品に150 MHzを与える（150÷132＝1.136）。実機の測定値もこの比と合う。

## Macでの動かし方

`../ev3rt-athrill3-trial`と`../godot-udp-study`が動く状態で始める。

1. 準備をする。最初の1回と、`../godot-udp-study`かこのフォルダのファイルを変えたときに行う。

    ```bash
    cd /Users/kuboaki/Projects/ev3rt-athrill3-godot/godot-sound-study
    bash setup.sh
    ```

2. Godotで`work/godot-udp-study/godot/project.godot`を開き、右上の▶ボタンか
   `Cmd+B`で実行する。プロジェクトの名前は`auto-transporter-athrill3-sound`である。
3. ターミナルでAthrill3を起動する。引数は`../godot-udp-study/run.sh`と同じである。

    ```bash
    bash run.sh
    ```

何も操作しなければ、積み込みの時間切れで、起動から約21秒後（アプリのファイルを
渡したときは約26秒後）に最初の音が鳴る。

Godotを使わず、Athrill3からMacのスピーカーへ直接鳴らすこともできる。

```bash
SOUND=mac bash run.sh
```

## しくみ

EV3RTは、PWM（eHRPWM0）の周期で音の高さを、パルスの幅で音量を決め、アンプの
スイッチ（GPIO 111）で音を出したり止めたりする。音の長さはEV3RTのアラームが決める。

Athrill3には、この信号を見るブザー（`pwm-beeper`）が組み込まれている。組み込みの部品は
プラグインに差し替えられないので、`run.sh`が`work/`に写した`ev3.dtb`の中で、部品の
名前を`godot-horn`に変え、`plugin/godot_sound.c`をつなぐ。配布版のファイルは変えない。

Godotの`scripts/ev3_speaker.gd`は、届いた時刻ではなくパケットの仮想時刻で音を
切り替える。そのため、音は約60ミリ秒遅れて出る（音声の出力の遅れは別にかかる）。

## パケット

Athrill3 → Godot（ポート17002、24バイト、リトルエンディアン）。音が変わったときと、
50ミリ秒ごとに送る。0.5秒届かなければ、Godotは音を止める。

| 位置 | 型 | 内容 |
|---:|---|---|
| 0 | 4 bytes | `E3SD` |
| 4 | uint32 | 版（1） |
| 8 | uint64 | 仮想時刻（マイクロ秒） |
| 16 | float | 音の高さ（Hz）。0は無音 |
| 20 | float | パルスの幅の比（0～0.5）。音量が100なら0.5 |

## 自動の確認

Godotが出した音をWAVファイルに保存する。`run.sh`と同時に動かす。

```bash
EV3RT_TEST=shift EV3RT_TEST_WAV=/tmp/ev3_sound.wav \
    godot --headless --path work/godot-udp-study/godot res://tests/SoundAutoRun.tscn
```

## まだできていないこと

- Athrill3が実時間より遅れると、音も長くなる。

WAVファイルの再生（`ev3_speaker_play_file`）は、対応しないことにした。64 kHzのパルスで
波形を作る別の方式なので、この試作では鳴らない。
