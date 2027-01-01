extends Node3D

# 正面の壁を、Wキーで置く、外す。sample01のように、壁にぶつかるアプリで使う。
# アプリを起動し直しても、置いた壁はそのまま残る。

# コース図の左端の赤い位置。幅は図から、高さは車庫の壁に合わせた。
const WALL_POSITION := Vector3(-0.401, 0.085, 0.243)
const WALL_SIZE := Vector3(0.105, 0.17, 0.0046)
const WALL_ALPHA := 0.7

@export var material: Material


func _unhandled_input(event: InputEvent) -> void:
	if (
		event is InputEventKey
		and event.pressed
		and not event.echo
		and (event.keycode == KEY_W or event.physical_keycode == KEY_W)
	):
		toggle_wall()


func is_placed() -> bool:
	return get_child_count() > 0


func toggle_wall() -> void:
	if is_placed():
		get_child(0).free()
		return

	var mesh := BoxMesh.new()
	mesh.size = WALL_SIZE
	var wall := MeshInstance3D.new()
	wall.mesh = mesh
	# 床の上でも見えるように、車庫の壁より濃くする。
	var wall_material := material.duplicate() as StandardMaterial3D
	wall_material.albedo_color.a = WALL_ALPHA
	wall.material_override = wall_material
	wall.position = WALL_POSITION
	wall.rotation.y = PI / 2.0
	wall.add_to_group("bumper_wall")
	add_child(wall)
