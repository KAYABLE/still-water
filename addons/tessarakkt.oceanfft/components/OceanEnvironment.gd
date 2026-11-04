@icon("res://addons/tessarakkt.oceanfft/icons/OceanEnvironment.svg")
extends WorldEnvironment
class_name OceanEnvironment
## Manages environment settings, including above water/under water transitions
## for a scene containing an Ocean3D.


## The ocean simulation this environment is based on.
@export var ocean:Ocean3D

## The environments sun light. This should be angled to align with to shine in
## the desired direction of the sunlight. Used above and under water.
@export var sun_light:DirectionalLight3D

## The environments sky light. This should be pointed downwards (aligned to -Y).
## This is used under water to illuminate the environmental volumetric fog near
## the surface, and darker as depth increases. It is disabled above water, and
## the environments sky is used for sky lighting above water.
@export var sky_light:DirectionalLight3D


@export_group("Surfaced Environment Settings")

## Color used for environments non-volumetric fog when above water.
@export var surfaced_fog_color := Color(0.34901961684227, 0.60784316062927, 0.8901960849762)

## Density used for environments non-volumetric fog when above water.
@export var surfaced_fog_density := 0.0001

## Sky Affect used for environments non-volumetric fog when above water.
@export var surfaced_fog_sky_affect := 0.0

## Particle emitter for ambient wave splashes. Only emits particles when above
## water, disabled under water. Setting this is optional.
@export var splash_particles:GPUParticles3D

## Particle sub emitter for making ambient wave splashes bigger. Only emits as
## secondary emission to splash_particles emissions. Setting this is optional.
@export var splash_sub_particles:GPUParticles3D


@export_group("Underwater Environment Settings")

## Color used for environments volumetric fog when under water.
@export var underwater_fog_color := Color(0.12549020349979, 0.26274511218071, 0.44705882668495)

## Density used for environments volumetric fog when under water.
@export var underwater_fog_density := 0.015

## Sky Affect used for environments volumetric fog when under water.
@export var underwater_fog_sky_affect := 1.0

## Particle emitter for underwater particles/bubbles. Only emits particles
## when under water, disabled above water. To disable this effect, simply do not
## set a particle emitter here.
@export var underwater_particles:GPUParticles3D

## Particle emitter for bubbles emitted when the camera first dives below the
## surface. To disable this effect, do not set a particle emitter here.
@export var dive_particles:GPUParticles3D

## Canvas for displaying post processing effects, add another canvas layer to the scene,
## put its order below your UI canvas layer to render just the game elements with the effect.
@export var underwater_post_proc:ColorRect

## True if the camera has transitioned to above water. False if the camera has
## transitioned to below water.
var player_is_surfaced := false

## Cached reference to the QuadTree3D ocean mesh node. Used to read the
## world-space Y offset of the ocean surface origin for wave height queries.
var _quadtree_node: Node3D = null


func _ready() -> void:
	var camera := get_viewport().get_camera_3d()
	
	if ocean and not ocean.initialized:
		ocean.initialize_simulation()
	
	# Find the QuadTree3D node that renders the ocean surface mesh.
	# Its global_position.y is the rest-plane offset that must be added to
	# the raw FFT displacement to get the world-space surface height.
	_quadtree_node = _find_quadtree()
	
	if camera and splash_particles != null:
		splash_particles.process_material.set_shader_parameter("view_distance_max", camera.far)
		splash_particles.process_material.set_shader_parameter("wind_uv_offset", ocean.wind_uv_offset)
		splash_particles.process_material.set_shader_parameter("cascade_uv_scales", ocean.cascade_scales)
		splash_particles.process_material.set_shader_parameter("cascade_displacements", ocean.get_all_waves_textures())
		splash_particles.process_material.set_shader_parameter("uv_scale", ocean._uv_scale)
		
		if splash_sub_particles != null:
			splash_sub_particles.process_material.set_shader_parameter("view_distance_max", camera.far)
			splash_sub_particles.process_material.set_shader_parameter("wind_uv_offset", ocean.wind_uv_offset)
			splash_sub_particles.process_material.set_shader_parameter("cascade_uv_scales", ocean.cascade_scales)
			splash_sub_particles.process_material.set_shader_parameter("cascade_displacements", ocean.get_all_waves_textures())
			splash_sub_particles.process_material.set_shader_parameter("uv_scale", ocean._uv_scale)


func _process(delta:float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera or not ocean:
		return
	
	if not ocean.initialized:
		ocean.initialize_simulation()
	ocean.simulate(delta)
	
	if get_wave_height(camera.global_position, 2) > camera.global_position.y:
		if player_is_surfaced:
			go_under_water()
	else:
		if not player_is_surfaced:
			go_above_water()
	
	if splash_particles != null:
		splash_particles.process_material.set_shader_parameter("wind_uv_offset", ocean.wind_uv_offset)
		splash_particles.process_material.set_shader_parameter("camera_position_world", camera.global_position)
		splash_particles.global_position = camera.global_position + (-camera.global_transform.basis.z * 300.0)
		
		if splash_sub_particles != null:
			splash_sub_particles.process_material.set_shader_parameter("wind_uv_offset", ocean.wind_uv_offset)
			splash_sub_particles.process_material.set_shader_parameter("camera_position_world", camera.global_position)
	
	if underwater_particles != null:
		underwater_particles.global_position = camera.global_position


## Transition to under water environment settings.
func go_under_water() -> void:
	player_is_surfaced = false
	
	if underwater_post_proc:
		underwater_post_proc.visible = true
	
	sky_light.visible = true
	sun_light.light_energy = 0.75
	
	environment.fog_enabled = false
	environment.volumetric_fog_enabled = true
	
	ocean.material.set_shader_parameter("normal_factor", -1.0)
	ocean.material.set_shader_parameter("refraction_distance_power", 1.0)
	
	if splash_particles != null:
		splash_particles.restart()
		splash_particles.emitting = false
		
		if splash_sub_particles != null:
			splash_sub_particles.restart()
	
	if underwater_particles != null:
		underwater_particles.emitting = true
	
	if dive_particles != null:
		dive_particles.restart()


## Transition to above water environment settings.
func go_above_water() -> void:
	player_is_surfaced = true
	
	if underwater_post_proc:
		underwater_post_proc.visible = false
	
	sky_light.visible = false
	sun_light.light_energy = 0.5
	
	environment.fog_enabled = true
	environment.volumetric_fog_enabled = false
	
	ocean.material.set_shader_parameter("normal_factor", 1.0)
	ocean.material.set_shader_parameter("refraction_distance_power", 1.55)
	
	if splash_particles != null:
		splash_particles.emitting = true
	
	if underwater_particles != null:
		underwater_particles.restart()
		underwater_particles.emitting = false


## Query the wave height at a given world-space location on the horizontal XZ
## plane. Returns the actual world-space Y coordinate of the visible ocean
## surface. The Y component of global_pos is ignored.
##
## Each pixel encodes both a vertical and horizontal displacement, so the
## horizontal displacement is offset and resampled a few times for accuracy.
## The number of resample iterations is defined by the steps parameter.
func get_wave_height(global_pos:Vector3, max_cascade:int = 1, steps:int = 2) -> float:
	if not _quadtree_node:
		_quadtree_node = _find_quadtree()
	var raw_height := ocean.get_wave_height(get_viewport().get_camera_3d(), global_pos, max_cascade, steps)
	# Add the QuadTree3D surface origin Y so the result is in world space.
	if _quadtree_node:
		raw_height += _quadtree_node.global_position.y
	return raw_height


## Searches this node's children first (QuadTree3D is typically a direct
## child of the Ocean scene root), then the parent's children as a fallback
## for setups where they are siblings. Returns the first QuadTree3D found,
## or null.
func _find_quadtree() -> Node3D:
	for child in get_children():
		if child is QuadTree3D:
			return child
	var parent = get_parent()
	if not parent:
		return null
	for child in parent.get_children():
		if child is QuadTree3D:
			return child
	return null


func _get_configuration_warnings() -> PackedStringArray:
	var result:PackedStringArray = []
	
	if not ocean:
		result.push_back("OceanEnvironment requires an Ocean3D to be assigned")
	
	return result
