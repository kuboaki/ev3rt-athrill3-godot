# アプリごとの確認の結果

2027-01-01に、新しい構成（`setup.sh`と`run.sh`）で、クラウドのLinux x86_64とGodot 4.7.1を
使って、画面を出さずに各1回動かした。Athrill3は配布版v0.1.0と同じコミットからビルドした。
アプリは、Macの`uml_seminar_ev3`でビルドしたものである。`sample10-01`、`uImage`、`hrp`は、
同じソースからクラウドでビルドした。

| アプリ | 結果 |
|---|---|
| `sample00` | 2秒前進し、2秒後退して止まった |
| `sample01`、`sample01-01`、`sample01-02`、`sample01-03` | 正面の壁に当たり、後退して止まった |
| `sample02`、`sample02-01`、`sample02-02`、`sample02-03` | ラインをたどった。車庫の壁に当たっても進もうとするのは、プログラムのとおり |
| `sample03` | ラインをたどり、車庫の壁で止まった |
| `sample04`、`sample04-01`、`sample04-02`、`sample04-03` | 積む、運ぶ、下ろす、車庫で止まる、まで進んだ |
| `sample04-01-stm-name` | `P_ARRIVED`まで進んだ |
| `sample10`、`sample10-01` | 積む、運ぶ、下ろす、車庫で止まる、まで進んだ |
| `uImage`（`sample04-01-stm`） | `P_ARRIVED`まで進んだ |
| `hrp`（`sample10-01`） | 積む、運ぶ、下ろす、車庫で止まる、まで進んだ |

- `sample10`と`sample10-01`は、左のモーターをポートAに、`horn`と`timer`を`utils`に
  直した版である。
- 正面の壁のない状態で`sample01`を動かし、`B`キーを0.1秒押して離すと、後退して止まった。
- Godotを開いたままアプリを替えると、走行体が最初の位置に戻った。`W`キーで置いた正面の壁は、
  アプリを起動し直しても残った。
- このときの`sample01`から`sample01-03`は、休まずセンサーを見続けるアプリで、クラウドでは
  実時間の約0.24倍でしか動かなかった。2027-01-02に、待つループに`tslp_tsk(20 * 1000)`を
  入れ、MacBook Airで実時間の1.0倍になった（[link.md](link.md)の「実時間との関係」）。

## もう一度確かめるとき

`run.sh`と同時に、Godotの確認用の場面を動かす。操作を自動で行い、結果を表示する。

```bash
EV3RT_TEST=run EV3RT_TEST_LIMIT=95 godot --headless --path godot res://tests/AutoRun.tscn
```

`sample01`のように正面の壁にぶつかるアプリでは、`EV3RT_TEST=idle EV3RT_TEST_WALL=1`にする。
`EV3RT_TEST`の選び方は、`godot/tests/auto_run.gd`の先頭に書いてある。
