// Foliage of the fuller models (VegetationLook): a texture, tinted from the plant's foot to its
// top, or only the texture's outline with that tint (leaf cards). Moves like foliage.gdshader.
shader_type spatial;
render_mode cull_disabled;

#include "res://shaders/foliage_motion.gdshaderinc"

// Wet leaves after rain are a little darker.
global uniform float wetness;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec3 low_color : source_color = vec3(1.0);
uniform vec3 top_color : source_color = vec3(1.0);
// Only the texture's outline counts: the colour is the tint.
uniform bool outline_only = false;
// See-through where the texture is (leaf and petal cards).
uniform bool cutout = false;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.9;

varying float height_share;
varying float tone;

void vertex() {
	height_share = clamp(VERTEX.y / model_height, 0.0, 1.0);
	// Neighbours differ a little; smooth over the ground, so an origin shift changes nothing.
	vec2 place = MODEL_MATRIX[3].xz + world_origin_offset.xz;
	tone = 1.0 + 0.08 * sin(dot(place, vec2(1.7, 2.3)));
	VERTEX = moved_by_wind_and_animals(VERTEX, MODEL_MATRIX, TIME, CAMERA_POSITION_WORLD);
}

void fragment() {
	vec4 texel = texture(albedo_texture, UV);
	vec3 tint = mix(low_color, top_color, smoothstep(0.15, 0.95, height_share)) * tone;
	ALBEDO = (outline_only ? tint : texel.rgb * tint) * (1.0 - 0.15 * wetness);
	ROUGHNESS = roughness_value;
	SPECULAR = 0.2;
	if (cutout) {
		ALPHA = texel.a;
		ALPHA_SCISSOR_THRESHOLD = 0.35;
	}
}
