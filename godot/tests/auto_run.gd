extends Node

# 荷物の操作を自動で行い、結果を標準出力へ書く。tests/AutoRun.tscnで使う。
#   EV3RT_TEST=run    積む、運ぶ、下ろす、車庫で止まる、まで通す（既定）
#   EV3RT_TEST=lap    2つの壁を外し、1周の時間と向きの振れを測る
#   EV3RT_TEST=shift  遅れて積み（積み込みの時間切れ）、運搬の途中で下ろして
#                     積み直す（荷ずれ）。あとはrunと同じ
#   EV3RT_TEST=idle   何も操作しない
#   EV3RT_TEST=bumper 2秒ごとに、Bキーを0.1秒押して離す
# EV3RT_TEST_WALL=1を付けると、始めに正面の壁を置く（Wキーを押す）。
# アプリの液晶は見ず、走行体の位置と、止まっているかどうかだけで操作する。
# EV3RT_TEST_WAVで音（WAV）、EV3RT_TEST_LIMITで打ち切りの秒数、EV3RT_TEST_LOGで走行の記録（CSV）、EV3RT_TEST_SHOTSで画面の画像を保存する。

const DEFAULT_TIME_LIMIT := 170.0
# 荷物を積む時刻（秒）。アプリが動き始めて、センサーの準備が終わっている。
const LOAD_TIME := 20.0
# 積み込みの時間切れ（10秒）を過ぎてから積む時刻。
const LATE_LOAD_TIME := 30.0

@onready var main: Node = $Main3D
@onready var cargo: Node = $Main3D/CargoController
@onready var adapter: Node = $Main3D/VdevAdapter
@onready var robot: Node3D = $Main3D/Transporter

var mode := OS.get_environment("EV3RT_TEST")
var time_limit := DEFAULT_TIME_LIMIT
var elapsed := 0.0
var steps: Array[String] = ["load", "unload", "garage"]
var load_time := LOAD_TIME
var still_time := 0.0
var moving_time := 0.0
var shots_folder := OS.get_environment("EV3RT_TEST_SHOTS")
var crossings: Array[float] = []
var last_position := Vector3.ZERO
var log_file: FileAccess


func _ready() -> void:
	var limit := OS.get_environment("EV3RT_TEST_LIMIT")
	if not limit.is_empty():
		time_limit = float(limit)
	if OS.get_environment("EV3RT_TEST_WALL") == "1":
		press_key(KEY_W, true)
		press_key(KEY_W, false)
	if mode == "shift":
		steps = ["load", "drop", "load", "unload", "garage"]
		load_time = LATE_LOAD_TIME
	if mode == "lap":
		$Main3D/DeliveryWall.position.x = 10.0
		$Main3D/GarageWall.position.x = 10.0
	var path := OS.get_environment("EV3RT_TEST_LOG")
	if not path.is_empty():
		log_file = FileAccess.open(path, FileAccess.WRITE)


func save_shot(shot_name: String) -> void:
	if not shots_folder.is_empty():
		get_viewport().get_texture().get_image().save_png(
			shots_folder.path_join(shot_name + ".png")
		)


func _physics_process(delta: float) -> void:
	elapsed += delta
	if elapsed > time_limit:
		finish(1, "TIMEOUT")

	var now: float = adapter.micon_simtime / 1e6
	if log_file != null:
		log_file.store_line("%f,%f,%f,%f,%f,%f,%d,%d" % [
			now, robot.position.x, robot.position.z, robot.yaw,
			robot.wheel_speed_a, robot.wheel_speed_c, adapter.reflect_value,
			int(adapter.bumper_pressed),
		])

	if mode == "lap":
		measure_lap(now)
	elif mode == "bumper":
		press_key(KEY_B, fmod(elapsed, 2.0) < 0.1)
	elif mode != "idle":
		run_steps(now, delta)


# stepsの先頭の操作を、条件がそろったら行う。
func run_steps(now: float, delta: float) -> void:
	var moving: bool = (
		absf(robot.wheel_speed_a) + absf(robot.wheel_speed_c) > 5.0
	)
	still_time = 0.0 if moving else still_time + delta
	moving_time = moving_time + delta if moving else 0.0
	if now < load_time:
		return

	var step := steps[0]
	var ready_now := still_time > 2.0
	if step == "drop":
		ready_now = moving_time > 3.0
	elif step == "unload":
		ready_now = ready_now and cargo.is_stopped_at_delivery()
	elif step == "garage":
		# 車庫に着いた音が鳴り終わるのを待つ。
		ready_now = still_time > 4.0
	if not ready_now:
		return

	steps.pop_front()
	still_time = 0.0
	moving_time = 0.0
	print("%7.2f %s" % [now, step])
	save_shot("%d_%s" % [steps.size(), step])
	if step == "garage":
		print("bumper=%s" % adapter.bumper_pressed)
		finish(0 if adapter.bumper_pressed else 1)
	else:
		cargo.toggle_cargo()


# 本物のキー入力と同じ道筋で、キーを押す・離す。
func press_key(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)


# 手前の直線（z > 0）の中央を横切る時刻から、1周の時間を求める。
func measure_lap(now: float) -> void:
	var position_now := robot.position
	if (
		position_now.z > 0.0
		and (last_position.x < 0.0) != (position_now.x < 0.0)
		and last_position != Vector3.ZERO
	):
		crossings.append(now)
		print("%7.2f crossing" % now)
		if crossings.size() == 2:
			print("lap=%.2f s" % (crossings[1] - crossings[0]))
			finish(0)
	last_position = position_now


func finish(code: int, result := "") -> void:
	if result.is_empty():
		result = "OK" if code == 0 else "NG"
	print("result=%s" % result)
	get_tree().quit(code)
