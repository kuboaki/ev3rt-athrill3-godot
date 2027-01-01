extends CanvasLayer

# Athrillの動作状態、各ポートの値、EV3の液晶、操作キーを画面に表示する。

const STOPPED_AFTER := 1.5
# 各ポートにつないだもの。値は、この順にupdate_port_values()が書く。
const PORTS := [
	["A", "左モーター"],
	["C", "右モーター"],
	["1", "タッチ（バンパー）"],
	["2", "タッチ（荷台）"],
	["3", "カラー（反射光）"],
	["4", "超音波"],
]
# 値の桁数が変わっても、枠の幅が動かないようにする。
const VALUE_WIDTH := 92.0
# 速さを測り直す間隔（秒）と、遅れているとみなす速さ（実時間に対する比）。
const RATE_INTERVAL := 1.0
const SLOW_RATE := 0.9

@export var vdev_adapter: Node
@export var ev3_lcd: Node
@export var cargo_controller: Node3D
@export var front_wall: Node3D

var state_label: Label
var description_label: Label
var state_panel: PanelContainer
var key_panel: PanelContainer
var value_labels: Array[Label] = []
var motor_duty_labels: Array[Label] = []
var load_label: Label
var bumper_label: Label
var wall_label: Label
var last_simtime := -1
var simtime_unchanged := 0.0
# 速さを測り始めたときの、Athrillの時計と、実時間（マイクロ秒）。
var rate_start_simtime := 0
var rate_start_ticks := 0
# まだ測れていないときは負。
var rate := -1.0


func _ready() -> void:
	var state_box := add_panel(Control.PRESET_TOP_LEFT)
	state_label = add_label(state_box, 30, Color.WHITE)
	description_label = add_label(state_box, 18, Color(0.85, 0.85, 0.85))

	state_panel = state_box.get_parent() as PanelContainer

	var lcd_box := add_panel(Control.PRESET_TOP_RIGHT)
	var lcd_view := TextureRect.new()
	lcd_view.texture = ev3_lcd.lcd_texture
	lcd_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lcd_box.add_child(lcd_view)

	var key_box := add_panel(Control.PRESET_TOP_LEFT)
	load_label = add_label(key_box, 16, Color.WHITE)
	add_label(key_box, 16, Color.WHITE).text = "[Space]  最初の位置へ戻す"
	bumper_label = add_label(key_box, 16, Color.WHITE)
	wall_label = add_label(key_box, 16, Color.WHITE)
	add_port_table(add_panel(Control.PRESET_BOTTOM_RIGHT))
	key_panel = key_box.get_parent() as PanelContainer


func _process(delta: float) -> void:
	var simtime: int = vdev_adapter.micon_simtime
	if simtime < last_simtime or is_stopped():
		restart_rate(simtime)
	if simtime != last_simtime:
		last_simtime = simtime
		simtime_unchanged = 0.0
	else:
		simtime_unchanged += delta

	update_rate(simtime)
	update_state_text()
	update_port_values()
	# 文字数が変わったら、枠の幅も合わせる。
	state_panel.reset_size()
	update_key_text()


func is_stopped() -> bool:
	return last_simtime <= 0 or simtime_unchanged > STOPPED_AFTER


func restart_rate(simtime: int) -> void:
	rate_start_simtime = simtime
	rate_start_ticks = Time.get_ticks_usec()
	rate = -1.0


# Athrillの時計が、実時間の何倍で進んでいるかを測る。
# 描画が遅いとdeltaは実時間より短くなるので、使わない。
func update_rate(simtime: int) -> void:
	var ticks := Time.get_ticks_usec()
	var elapsed := (ticks - rate_start_ticks) / 1e6
	if elapsed < RATE_INTERVAL:
		return
	rate = (simtime - rate_start_simtime) / 1e6 / elapsed
	rate_start_simtime = simtime
	rate_start_ticks = ticks


# アプリの状態は液晶に出るので、ここにはAthrillの動作状態だけを出す。
func update_state_text() -> void:
	if is_stopped():
		state_label.text = "Athrill 停止中"
		description_label.text = "run.shでアプリを起動してください"
		return

	state_label.text = "Athrill 動作中"
	description_label.text = "起動から %d 秒" % (last_simtime / 1000000)
	if rate >= 0.0:
		description_label.text += "　速さ %.1f倍" % rate
		if rate < SLOW_RATE:
			description_label.text += "（実時間より遅れています）"


func add_port_table(box: VBoxContainer) -> void:
	var grid := GridContainer.new()
	grid.columns = 4
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 0)
	box.add_child(grid)
	for port in PORTS:
		add_label(grid, 16, Color.WHITE).text = port[0]
		add_label(grid, 16, Color(0.85, 0.85, 0.85)).text = port[1]
		value_labels.append(add_value_label(grid))
		motor_duty_labels.append(add_value_label(grid))


func add_value_label(grid: GridContainer) -> Label:
	var label := add_label(grid, 16, Color.WHITE)
	label.custom_minimum_size.x = VALUE_WIDTH
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return label


# プラグインとやり取りしている値を、そのまま出す。
func update_port_values() -> void:
	var motors := [vdev_adapter.PORT_A, vdev_adapter.PORT_C]
	for row in range(motors.size()):
		var port: int = motors[row]
		value_labels[row].text = "%d 度" % roundi(vdev_adapter.motor_angles[port])
		motor_duty_labels[row].text = (
			"PWM %d%%" % roundi(vdev_adapter.motor_duties[port] * 100.0)
		)
	value_labels[2].text = "%d" % int(vdev_adapter.bumper_pressed)
	value_labels[3].text = "%d" % int(vdev_adapter.is_carrier_pressed())
	value_labels[4].text = "%d" % vdev_adapter.reflect_value
	value_labels[5].text = "%d mm" % vdev_adapter.ultrasonic_distance_mm


func update_key_text() -> void:
	if cargo_controller.place == cargo_controller.Place.MOVING:
		load_label.text = "荷物を移動中…"
	elif cargo_controller.place == cargo_controller.Place.GROUND:
		load_label.text = "[L]  荷物を載せる"
	else:
		load_label.text = "[L]  荷物を下ろす"

	bumper_label.text = (
		"[B]  バンパーを押しています" if vdev_adapter.bumper_held
		else "[B]  押している間、バンパーを押す"
	)
	wall_label.text = (
		"[W]  正面の壁を外す" if front_wall.is_placed()
		else "[W]  正面の壁を置く"
	)
	# 左下には正面の壁が見えるので、左上の表示のすぐ下に置く。
	key_panel.reset_size()
	key_panel.position.y = state_panel.position.y + state_panel.size.y + 8.0


func add_panel(preset: Control.LayoutPreset) -> VBoxContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.55)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12.0)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	panel.set_anchors_and_offsets_preset(
		preset, Control.PRESET_MODE_MINSIZE, 16
	)
	if preset == Control.PRESET_BOTTOM_RIGHT:
		panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	if preset in [Control.PRESET_TOP_RIGHT, Control.PRESET_BOTTOM_RIGHT]:
		panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)
	return box


func add_label(
	box: Container,
	font_size: int,
	color: Color
) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	box.add_child(label)
	return label
