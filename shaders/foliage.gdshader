// Foliage: model colour (copied from the imported material) plus wind sway and bending away
// from animals. Sway grows with
// the square of the height above the model's base, so trunks and stems stay planted; the
// phase comes from the instance's absolute position (steady across floating-origin rebases),
// and the offset is applied along the world wind direction despite each instance's random yaw.
shader_type spatial;
render_mode cull_disabled;

global uniform vec3 world_origin_offset;
// xy = world wind direction (unit, XZ plane), z = strength (m), w = speed (rad/s).
global uniform vec4 wind;
// Wet leaves after rain are a little darker.
global uniform float wetness;
// The fox and up to three animals near it (GrassBender): xyz = position in the scene, w = how
// far around it plants bend (m, 0 = nobody).
global uniform vec4 bender_0;
global uniform vec4 bender_1;
global uniform vec4 bender_2;
global uniform vec4 bender_3;

uniform vec3 albedo : source_color = vec3(1.0);
uniform float roughness_value : hint_range(0.0, 1.0) = 0.9;
// Per-type sway multiplier (0 = rigid).
uniform float sway = 0.0;
// How far it leans away from animals (0 = never, 1 = almost to the ground).
uniform float bend = 0.0;
// Model height (model units) the sway is normalised by.
uniform float model_height = 1.0;
// Multiply by the mesh's vertex colours (meshes built in code with several colours).
uniform bool vertex_colors = false;

// Push (XZ, length 0..1) that one animal gives a blade at `at` (its own XZ at the height of the
// plant's foot, so a tuft under the animal opens to all sides). Nothing beyond its reach up or
// down either: a jump or a cliff leaves the grass below alone.
vec2 push_from(vec4 bender, vec3 at) {
	if (bender.w <= 0.0) {
		return vec2(0.0);
	}
	vec3 away = at - bender.xyz;
	float reach = 1.0 - smoothstep(0.35, 1.0, length(away) / bender.w);
	return away.xz / max(length(away.xz), 0.05) * reach;
}

void vertex() {
	if (sway > 0.0 || bend > 0.0) {
		float h = clamp(VERTEX.y / model_height, 0.0, 1.0);
		vec3 origin = MODEL_MATRIX[3].xyz;
		vec3 instance_origin = origin + world_origin_offset;
		float phase = dot(instance_origin.xz, vec2(0.37, 0.23));
		float gust = 0.65 + 0.35 * sin(TIME * wind.w + phase);
		float flutter = 0.15 * sin(TIME * wind.w * 2.7 + phase * 3.1);
		vec3 world_offset = vec3(wind.x, 0.0, wind.y) * wind.z * sway * (gust + flutter);
		if (bend > 0.0) {
			vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
			at.y = origin.y;
			vec2 push = push_from(bender_0, at) + push_from(bender_1, at)
					+ push_from(bender_2, at) + push_from(bender_3, at);
			push *= bend / max(length(push), 1.0);
			// Tips go sideways and down, about as if the stem kept its length.
			float height = model_height * length(MODEL_MATRIX[1].xyz);
			float drop = 1.0 - sqrt(max(1.0 - dot(push, push), 0.0));
			world_offset += vec3(push.x, -drop, push.y) * height;
		}
		VERTEX += inverse(mat3(MODEL_MATRIX)) * (world_offset * h * h);
	}
}

void fragment() {
	vec3 base = vertex_colors ? albedo * COLOR.rgb : albedo;
	ALBEDO = base * (1.0 - 0.15 * wetness);
	ROUGHNESS = roughness_value;
}
