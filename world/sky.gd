class_name WorldSky
extends Node3D
## Moves the sun and moon, and colours the sky, light and fog to match.

## Refreshing the sky this often is smooth enough and much cheaper than every frame.
const REFRESH_SECONDS: float = 0.1

var clock: DayClock

var _data: Dictionary
var _sun: DirectionalLight3D = DirectionalLight3D.new()
var _moon: DirectionalLight3D = DirectionalLight3D.new()
var _environment: Environment = Environment.new()
var _sky_material: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
var _since_refresh: float = 0.0


func setup(data: Dictionary) -> void:
	_data = data
	clock = DayClock.new(data)
	for light: DirectionalLight3D in [_sun, _moon]:
		light.shadow_enabled = true
		light.directional_shadow_max_distance = 160.0
		add_child(light)
	_moon.light_color = Color(0.7, 0.8, 1.0)
	_moon.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY

	var sky: Sky = Sky.new()
	sky.sky_material = _sky_material
	_environment.background_mode = Environment.BG_SKY
	_environment.sky = sky
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_environment.fog_enabled = true
	_environment.fog_density = data["fog_density"]
	_environment.fog_sky_affect = 0.0
	_environment.ssao_enabled = true
	var world_environment: WorldEnvironment = WorldEnvironment.new()
	world_environment.environment = _environment
	add_child(world_environment)
	_refresh()


func _process(delta: float) -> void:
	if clock == null:
		return
	clock.advance(delta)
	_since_refresh += delta
	if _since_refresh >= REFRESH_SECONDS:
		_since_refresh = 0.0
		_refresh()


func _refresh() -> void:
	var height: float = clock.sun_height()
	var angle: float = clock.sun_angle()
	_sun.rotation = Vector3(-angle, deg_to_rad(30.0), 0.0)
	_moon.rotation = Vector3(-angle + PI, deg_to_rad(30.0), 0.0)
	var twilight_height: float = _data["twilight_height"]
	_sun.light_energy = _data["sun_energy"] * smoothstep(-0.02, twilight_height, height)
	_moon.light_energy = _data["moon_energy"] * smoothstep(-0.02, twilight_height, -height)
	_sun.visible = _sun.light_energy > 0.0
	_moon.visible = _moon.light_energy > 0.0
	_sun.light_color = Color(1.0, 0.75, 0.5).lerp(Color(1.0, 0.97, 0.9), smoothstep(0.0, 0.4, height))

	var horizon: Color = _blend("horizon", height, twilight_height)
	_sky_material.sky_top_color = _blend("sky", height, twilight_height)
	_sky_material.sky_horizon_color = horizon
	_sky_material.ground_horizon_color = horizon
	_sky_material.ground_bottom_color = horizon.darkened(0.3)
	_environment.fog_light_color = horizon
	_environment.ambient_light_color = _blend("ambient", height, twilight_height)
	_environment.ambient_light_energy = _blend_number("ambient_energy", height, twilight_height)


func _blend(key: String, height: float, twilight_height: float) -> Color:
	var edge: Color = Color.html(_data["twilight"][key])
	var far: Color = Color.html(_data["day" if height > 0.0 else "night"][key])
	return edge.lerp(far, smoothstep(0.0, twilight_height * 2.0, absf(height)))


func _blend_number(key: String, height: float, twilight_height: float) -> float:
	var far: float = _data["day" if height > 0.0 else "night"][key]
	return lerpf(_data["twilight"][key], far, smoothstep(0.0, twilight_height * 2.0, absf(height)))
