# Athrill3とGodotをUDPでつなぐスタディ

実機用にビルドした`sample04-01-stm`をAthrill3で動かし、Godotの3Dの走行体と
UDPでつなぐ試行である。EV3RT、アプリ、Athrill3は変更していない。

```text
sample04-01-stm（実機用） ── Athrill3 ─┬─ プラグイン ── UDP ── Godot
                                       └─ 液晶 ──────── VNC ── Godot
```

## 結果（2026-12-31、2027-01-01）

クラウドのLinux x86_64で、本物のGodot 4.7.1とつないで確認した。Athrill3は
配布版v0.1.0と同じコミットからビルドした。

| 試したこと | 結果 |
|---|---|
| 荷物を積んでから車庫に着くまで | 4回とも`P_ARRIVED`まで進んだ |
| 積み込みの時間切れと荷ずれ | `P_TIMEDOUT`と`P_CARGO_SHIFTING`が出て、その後`P_ARRIVED`まで進んだ |
| 1周の時間 | 38.4秒（実機は約39秒） |
| power 20の車輪の速さ | 約235度/秒（実機の片輪停止旋回は約233度/秒） |
| ライントレースの左右1往復の周期 | 約0.42秒（実機は約0.63～0.67秒） |

2027-01-01に、Mac（Appleシリコン）のGodot 4.7.1と、Athrill3の配布版v0.1.0でも
確認した。手で操作して`P_ARRIVED`まで進み、荷ずれ、液晶の表示、`Space`キーで
最初の位置へ戻す操作も動いた。1周の時間などは、Macでは測っていない。

クラウドでの画面つきの確認では、描画をソフトウェアで行ったため遅く、制限時間内に
`P_RETURNING`までしか進まなかった。上の回数には含めていない。

## Macでの動かし方

Git、Cコンパイラ（Xcode Command Line Tools）、Python 3、Godot 4.7.1が要る。
`../ev3rt-athrill3-trial`を一度動かして、Athrill3の配布版がある状態で始める。

1. Godotで`godot/project.godot`を開き、右上の▶ボタンか`Cmd+B`で実行する。
2. ターミナルでAthrill3を起動する。初回はプラグインも作る。

    ```bash
    bash run.sh                      # ../ev3rt-athrill3-trial/image/uImageを使う
    bash run.sh /path/to/xxx.app     # make app=で作ったアプリを使う
    ```

3. 画面に「[L] 荷物を載せる」と出たら、`L`キーを押す。

もう一度運ぶときは、`run.sh`を`Ctrl-C`で止めて起動し直す。Godotはそのままでよい。

## プラグインの役割

Athrill3のEV3ボードには、ロボットをつなぐ差し込み口（`lego,ev3-body`）がある。
`plugin/godot_link.c`はここに入り、次のことをする。

- PWMなどからモーターの出力を求め、車輪の速さを1msごとに計算する
- 車輪の回転を、エンコーダーの信号としてEV3RTへ返す
- 車輪の速さを10msごとにGodotへ送り、センサーの値を受け取る

実機用のEV3RTは、`ev3_motor_set_power`でも回転の速さを一定に保とうとする。
この調整にGodotの遅れが混ざらないように、車輪はプラグインで計算する。
車輪の速さの遅れ（30ms）は、`device.txt`の`DEVICE_CONFIG_GODOT_MOTOR_LAG_MS`で
変えられる。惰性で止まるための摩擦は、モーターの無負荷電流から求めた。

## パケット

リトルエンディアン。宛先は同じPC（127.0.0.1）だけである。

Athrill3 → Godot（ポート17001、64バイト）

| 位置 | 型 | 内容 |
|---:|---|---|
| 0 | 4 bytes | `E3AT` |
| 4 | uint32 | 版（1） |
| 8 | uint64 | 仮想時刻（マイクロ秒） |
| 16 | float × 4 | 車輪の速さ A～D（度/秒） |
| 32 | float × 4 | 車輪の角度 A～D（度） |
| 48 | float × 4 | PWMのデューティ比 A～D（-1～1） |

Godot → Athrill3（送信元へ返す、24バイト）

| 位置 | 型 | 内容 |
|---:|---|---|
| 0 | 4 bytes | `E3GD` |
| 4 | uint32 | 版（1） |
| 8 | uint32 | 1つ目のタッチ（ポート1、バンパー） |
| 12 | uint32 | 2つ目のタッチ（ポート2、荷台） |
| 16 | float | 反射光（0～100） |
| 20 | float | 超音波の距離（m） |

## 前のプロジェクトから変えたGodotのファイル

`ev3rt-athrill-godot`の`7013bc2`から、3D版を写した。

| ファイル | 変えたところ |
|---|---|
| `scripts/vdev_adapter.gd` | 共有ファイルの読み書きをUDPに替えた。センサーの計算は同じ |
| `scripts/transporter_3d.gd` | power値からの換算をやめ、車輪の速さを受け取る。車輪の半径は28mm |
| `scripts/athrill_state.gd` | 液晶の画像をVNC（ポート5901）で受け取り、状態名を読む |
| `scripts/hud_3d.gd` | 液晶の画像を右上に出す |
| `assets/lcd_states.png` | 状態名の画像（読み取りの見本） |

モデル、コース、荷物の操作は変えていない。

## 自動の確認

荷物の操作を自動で行い、最後の状態まで進むかを調べる。`run.sh`と同時に動かす。

```bash
godot --headless --path godot res://tests/AutoRun.tscn
```

## まだできていないこと

- 状態名を番号で表示する版のアプリでは、状態が「状態不明」になる。
- VNCにつなげるのは1つだけなので、GodotとVNCビューアーは同時に使えない。
- 左右1往復の周期が実機より短い。
- Windowsでは動かない（プラグインの通信部分がmacOSとLinux用）。
