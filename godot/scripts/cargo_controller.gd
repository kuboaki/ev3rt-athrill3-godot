extends Node3D

# 荷物の置き場所、載せる・下ろす動き、操作キーを受け持つ。
# アプリが何を待っているかは調べない。キーは、いつでも受け付ける。
# 荷物は、積み込み場所、荷台、配達先のどこかに必ず見えている。

enum Place { GROUND, MOVING, CARRIER }

# 荷物を置く場所。どちらもコースの内側で、走行体の通り道から外れている。
const LOADING_POSITION := Vector3(0.0, 0.003, 0.100)
const DELIVERY_POSITION := Vector3(-0.040, 0.003, -0.090)
# 運搬中に下ろしたとき（荷ずれ）は、走行体のすぐ後ろに、斜めに置く。
# 位置は走行体の座標（+Zが後方）。後端とのすき間は約2cm。
const SHIFTED_OFFSET := Vector3(-0.020, 0.0, 0.170)
const SHIFTED_ANGLE := deg_to_rad(25.0)

# 走行体や壁に当たらない高さまで持ち上げてから、横へ動かす。
const LIFT_HEIGHT := 0.24
const LIFT_TIME := 0.35
const CARRY_TIME := 0.6
# 配達先の前とみなす範囲（m）と、止まっているとみなす車輪の速さ（度/秒）。
const DELIVERY_FRONT_Z := -0.2
const DELIVERY_FRONT_HALF_WIDTH := 0.06
const STOPPED_SPEED := 5.0
const PAD_SIZE := Vector2(0.070, 0.054)

@export var transporter: Node3D
@export var cargo: Node3D
@export var vdev_adapter: Node

var place := Place.GROUND
var cargo_anchor: Node3D
var move_elapsed := 0.0
var move_start: Transform3D
var ground_target: Transform3D
var moving_to_carrier := false


func _ready() -> void:
	cargo_anchor = cargo.get_parent() as Node3D
	cargo.visible = true
	add_pad(LOADING_POSITION, Color(0.93, 0.75, 0.35))
	add_pad(DELIVERY_POSITION, Color(0.55, 0.80, 0.84))
	put_on_ground(Transform3D(Basis(), LOADING_POSITION))
	vdev_adapter.athrill_started.connect(reset_scene)


func _physics_process(delta: float) -> void:
	if place == Place.MOVING:
		update_move(delta)


func _notification(what: int) -> void:
	# キーを押したまま別の画面へ移ると、離したことが届かない。
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		vdev_adapter.bumper_held = false


func _unhandled_input(event: InputEvent) -> void:
	# Bキーを押している間、バンパーを手で押したことにする。離すと戻る。
	if event is InputEventKey and (
		event.keycode == KEY_B or event.physical_keycode == KEY_B
	):
		vdev_adapter.bumper_held = event.pressed
		return

	if not (
		event is InputEventKey
		and event.pressed
		and not event.echo
	):
		return

	if event.keycode == KEY_L or event.physical_keycode == KEY_L:
		toggle_cargo()
	elif event.keycode == KEY_SPACE:
		reset_scene()


# 走行体を最初の位置へ、荷物を積み込み場所へ戻す。
func reset_scene() -> void:
	vdev_adapter.cargo_loaded = false
	put_on_ground(Transform3D(Basis(), LOADING_POSITION))
	transporter.reset_robot()


# 荷物が地面にあれば荷台へ載せ、荷台にあれば下ろす。
func toggle_cargo() -> void:
	if place == Place.MOVING:
		return

	moving_to_carrier = place == Place.GROUND
	if not moving_to_carrier:
		vdev_adapter.cargo_loaded = false
		ground_target = unloading_transform()

	cargo.reparent(self)
	move_start = cargo.global_transform
	move_elapsed = 0.0
	place = Place.MOVING


func update_move(delta: float) -> void:
	move_elapsed += delta
	var target := (
		cargo_anchor.global_transform
		if moving_to_carrier
		else ground_target
	)
	var total := LIFT_TIME * 2.0 + CARRY_TIME

	if move_elapsed >= total:
		if moving_to_carrier:
			cargo.reparent(cargo_anchor)
			cargo.transform = Transform3D()
			place = Place.CARRIER
			vdev_adapter.cargo_loaded = true
		else:
			put_on_ground(ground_target)
		return

	var start_position := move_start.origin
	var end_position := target.origin
	var across := smoothstep(
		LIFT_TIME, LIFT_TIME + CARRY_TIME, move_elapsed
	)
	var next_position := start_position.lerp(end_position, across)
	if move_elapsed < LIFT_TIME + CARRY_TIME:
		next_position.y = lerpf(
			start_position.y,
			LIFT_HEIGHT,
			smoothstep(0.0, LIFT_TIME, move_elapsed)
		)
	else:
		next_position.y = lerpf(
			LIFT_HEIGHT,
			end_position.y,
			smoothstep(LIFT_TIME + CARRY_TIME, total, move_elapsed)
		)

	var next_rotation := move_start.basis.get_rotation_quaternion().slerp(
		target.basis.get_rotation_quaternion(), across
	)
	cargo.global_transform = Transform3D(
		Basis(next_rotation), next_position
	)


func put_on_ground(ground_transform: Transform3D) -> void:
	if cargo.get_parent() != self:
		cargo.reparent(self)
	cargo.global_transform = ground_transform
	place = Place.GROUND


# 配達先の前に止まっていれば配達先へ、それ以外は走行体の後ろへ下ろす。
func unloading_transform() -> Transform3D:
	if is_stopped_at_delivery():
		return Transform3D(Basis(), DELIVERY_POSITION)

	var shifted := transporter.to_global(SHIFTED_OFFSET)
	shifted.y = LOADING_POSITION.y
	return Transform3D(
		Basis(Vector3.UP, transporter.rotation.y + SHIFTED_ANGLE),
		shifted
	)


func is_stopped_at_delivery() -> bool:
	var robot := transporter.global_position
	return (
		robot.z < DELIVERY_FRONT_Z
		and absf(robot.x - DELIVERY_POSITION.x) < DELIVERY_FRONT_HALF_WIDTH
		and absf(transporter.wheel_speed_a) < STOPPED_SPEED
		and absf(transporter.wheel_speed_c) < STOPPED_SPEED
	)


# 荷物を置く場所の目印を、床に描く。
func add_pad(pad_position: Vector3, color: Color) -> void:
	var pad := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = PAD_SIZE
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	mesh.material = material
	pad.mesh = mesh
	add_child(pad)
	pad.global_position = Vector3(pad_position.x, 0.0025, pad_position.z)
