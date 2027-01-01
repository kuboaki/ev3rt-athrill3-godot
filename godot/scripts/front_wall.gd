extends Node3D

# sample01のように、正面の壁にぶつかるアプリのときだけ、壁を作る。
# 壁が要るかどうかは、run.shがアプリを見て、リポジトリの out/front_wall.txt に書く（1なら要る）。

const SETTING := "../out/front_wall.txt"
# コース図の左端の赤い位置。幅は図から、高さは車庫の壁に合わせた。
const WALL_POSITION := Vector3(-0.401, 0.085, 0.243)
const WALL_SIZE := Vector3(0.105, 0.17, 0.0046)

@export var vdev_adapter: Node
@export var material: Material


func _ready() -> void:
	vdev_adapter.athrill_started.connect(update_wall)


func update_wall() -> void:
	for wall in get_children():
		wall.free()
	var path := ProjectSettings.globalize_path("res://").path_join(SETTING)
	if FileAccess.get_file_as_string(path).strip_edges() != "1":
		return
	var mesh := BoxMesh.new()
	mesh.size = WALL_SIZE
	var wall := MeshInstance3D.new()
	wall.mesh = mesh
	wall.material_override = material
	wall.position = WALL_POSITION
	wall.rotation.y = PI / 2.0
	wall.add_to_group("bumper_wall")
	add_child(wall)
