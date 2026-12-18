extends Node3D
# Porta a battente: il nodo è il cardine, l'anta si apre verso l'interno della casa.
var idx := 0
var is_open := false
var ang := 0.0; var target := 0.0
var base_rot := 0.0; var swing := 1.0; var width := 1.0
var body: StaticBody3D
var doorway := Vector3.ZERO # centro del vano, fisso

func setup(i: int, w: float, h: float, mesh: Mesh) -> void:
	idx = i; width = w; base_rot = rotation.y
	body = StaticBody3D.new(); body.collision_layer = 1; body.collision_mask = 0; add_child(body)
	var cs := CollisionShape3D.new(); var b := BoxShape3D.new(); b.size = Vector3(w - 0.04, h, 0.07); cs.shape = b
	cs.position = Vector3(w * 0.5, h * 0.5, 0); body.add_child(cs)
	var mi := MeshInstance3D.new(); mi.mesh = mesh; mi.visibility_range_end = 110.0; body.add_child(mi)
	set_process(false)

func set_open(o: bool) -> void:
	is_open = o; target = deg_to_rad(96.0) * swing if o else 0.0
	set_process(true)

func center() -> Vector3:
	return doorway

func _process(dt: float) -> void:
	ang = move_toward(ang, target, dt * 3.2)
	rotation.y = base_rot + ang
	if is_equal_approx(ang, target): set_process(false)
