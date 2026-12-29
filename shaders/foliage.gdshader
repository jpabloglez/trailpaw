// Foliage: model colour (copied from the imported material) plus wind sway and bending away
// from animals (foliage_motion.gdshaderinc).
shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/foliage_motion.gdshaderinc"

// Wet leaves after rain are a little darker.
global uniform float wetness;

uniform vec3 albedo : source_color = vec3(1.0);
uniform float roughness_value : hint_range(0.0, 1.0) = 0.9;
// Multiply by the mesh's vertex colours (meshes built in code with several colours).
uniform bool vertex_colors = false;

void vertex() {
	VERTEX = moved_by_wind_and_animals(VERTEX, MODEL_MATRIX, TIME, CAMERA_POSITION_WORLD);
}

void fragment() {
	vec3 base = vertex_colors ? albedo * COLOR.rgb : albedo;
	ALBEDO = base * (1.0 - 0.15 * wetness);
	ROUGHNESS = roughness_value;
}
