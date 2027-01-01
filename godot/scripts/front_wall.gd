extends Node3D

# sample01のように、正面の壁にぶつかるアプリのときだけ、壁を作る。
# 壁が要るかどうかは、run.shがアプリを見て決め、Athrillから届くパケットに入っている。

# コース図の左端の赤い位置。幅は図から、高さは車庫の壁に合わせた。
const WALL_POSITION := Vector3(-0.401, 0.085, 0.243)
const WALL_SIZE := Vector3(0.105, 0.17, 0.0046)

@export var vdev_adapter: Node
@export var material: Material


func _physics_process(_delta: float) -> void:
	var exists := get_child_count() > 0
	if vdev_adapter.front_wall_needed and not exists:
		build_wall()
	elif exists and not vdev_adapter.front_wall_needed:
		get_child(0).free()


func build_wall() -> void:
	var mesh := BoxMesh.new()
	mesh.size = WALL_SIZE
	var wall := MeshInstance3D.new()
	wall.mesh = mesh
	wall.material_override = material
	wall.position = WALL_POSITION
	wall.rotation.y = PI / 2.0
	wall.add_to_group("bumper_wall")
	add_child(wall)
