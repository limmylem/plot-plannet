class_name ItemIcons
extends Node
## Draws a small picture of each item and material from its 3D model.

const SIZE: int = 96

var _views: Dictionary[String, SubViewport] = {}


func icon_for(id: String) -> Texture2D:
	if not _views.has(id):
		_views[id] = _make_view(id)
	return _views[id].get_texture()


func _make_view(id: String) -> SubViewport:
	var view: SubViewport = SubViewport.new()
	view.size = Vector2i(SIZE, SIZE)
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var model: MeshInstance3D = MeshInstance3D.new()
	model.mesh = Drops.mesh_for(id)
	model.rotation = Vector3(0.45, 0.6, 0.0) if Items.is_material(id) else Vector3(0.0, 1.0, -0.7)
	view.add_child(model)
	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.rotation = Vector3(-0.8, 0.5, 0.0)
	view.add_child(light)
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.TRANSPARENT
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.5
	var camera: Camera3D = Camera3D.new()
	camera.environment = environment
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var bounds: AABB = model.transform * model.mesh.get_aabb()
	camera.size = maxf(bounds.size.x, bounds.size.y) * 1.1
	camera.position = bounds.get_center() + Vector3.BACK * 5.0
	view.add_child(camera)
	add_child(view)
	return view
