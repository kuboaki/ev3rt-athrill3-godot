extends Node

# 荷物の操作を自動で行い、結果を標準出力へ書く。tests/AutoRun.tscnで使う。
#   EV3RT_TEST=run    P_ARRIVEDまで通す（既定）
#   EV3RT_TEST=lap    2つの壁を外し、1周の時間と向きの振れを測る
#   EV3RT_TEST=shift  荷ずれと、積み込みの時間切れを試す
#   EV3RT_TEST=blind  状態名を使わず、走行体の位置と停止だけを見て操作する
#                     （状態を番号で表示するアプリ用）
#   EV3RT_TEST=idle   何も操作しない
# EV3RT_TEST_LOGで走行の記録（CSV）、EV3RT_TEST_SHOTSで画面の画像を保存する。

const DEFAULT_TIME_LIMIT := 170.0
# アプリが動き始めて、センサーの準備が終わる時刻（秒）。
const BLIND_START := 20.0

@onready var main: Node = $Main3D
@onready var state: Node = $Main3D/AthrillState
@onready var cargo: Node = $Main3D/CargoController
@onready var adapter: Node = $Main3D/VdevAdapter
@onready var robot: Node3D = $Main3D/Transporter

var mode := OS.get_environment("EV3RT_TEST")
var time_limit := DEFAULT_TIME_LIMIT
var elapsed := 0.0
var state_time := 0.0
var phase := 0
var stopped_time := 0.0
var timed_out := false
var shifted := false
var crossings: Array[float] = []
var last_position := Vector3.ZERO
var log_file: FileAccess


func _ready() -> void:
	var limit := OS.get_environment("EV3RT_TEST_LIMIT")
	if not limit.is_empty():
		time_limit = float(limit)
	state.state_changed.connect(on_state_changed)
	if mode == "lap":
		$Main3D/DeliveryWall.position.x = 10.0
		$Main3D/GarageWall.position.x = 10.0
	var path := OS.get_environment("EV3RT_TEST_LOG")
	if not path.is_empty():
		log_file = FileAccess.open(path, FileAccess.WRITE)


func on_state_changed(name_now: String) -> void:
	state_time = 0.0
	print("%7.2f state=%s" % [adapter.micon_simtime / 1e6, name_now])
	var folder := OS.get_environment("EV3RT_TEST_SHOTS")
	if not folder.is_empty() and not name_now.is_empty():
		await get_tree().create_timer(0.4).timeout
		get_viewport().get_texture().get_image().save_png(
			folder.path_join(name_now + ".png")
		)
	if name_now == "P_ARRIVED":
		finish.call_deferred(0)


func _physics_process(delta: float) -> void:
	elapsed += delta
	state_time += delta
	if elapsed > time_limit:
		finish(1)

	var now: float = adapter.micon_simtime / 1e6
	if log_file != null:
		log_file.store_line("%f,%f,%f,%f,%f,%f,%d" % [
			now, robot.position.x, robot.position.z, robot.yaw,
			robot.wheel_speed_a, robot.wheel_speed_c, adapter.reflect_value,
		])

	if mode == "lap":
		measure_lap(now)
	if mode == "blind":
		run_blind(now, delta)
		return

	# 荷ずれの試験では、時間切れを1回見てから積み、運搬の途中で下ろす。
	if mode == "shift" and not timed_out:
		timed_out = state.current_state == "P_TIMEDOUT"
		return
	var wait := 2.0 if state.current_state == "P_TRANSPORTING" else 1.0
	if (
		mode == "idle"
		or state.current_state.is_empty()
		or state_time < wait
	):
		return
	if cargo.can_load():
		cargo.toggle_cargo()
	elif cargo.can_unload():
		if state.current_state == "P_WAIT_FOR_UNLOADING":
			cargo.toggle_cargo()
		elif mode == "shift" and not shifted:
			shifted = true
			cargo.toggle_cargo()


# 起動後に止まっていたら積み、配達先の前で止まったら下ろし、次に止まったら終える。
func run_blind(now: float, delta: float) -> void:
	var moving: bool = (
		absf(robot.wheel_speed_a) + absf(robot.wheel_speed_c) > 5.0
	)
	stopped_time = 0.0 if moving else stopped_time + delta
	if now < BLIND_START or stopped_time < 2.0:
		return
	if phase == 0 or (phase == 1 and robot.position.z < -0.2):
		phase += 1
		stopped_time = 0.0
		print("%7.2f %s" % [now, "load" if phase == 1 else "unload"])
		cargo.toggle_cargo()
	elif phase == 2 and stopped_time > 4.0:
		var at_garage: bool = adapter.bumper_pressed
		print("%7.2f stopped bumper=%s" % [now, at_garage])
		finish(0 if at_garage else 1)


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


func finish(code: int) -> void:
	print("result=%s state=%s" % ["OK" if code == 0 else "TIMEOUT", state.current_state])
	get_tree().quit(code)
