// How every plant moves: wind sway and bending away from animals. Shared by foliage.gdshader
// (plain colours) and foliage_textured.gdshader (models with textures). Sway grows with the square
// of the height above the model's base, so trunks and stems stay planted; the phase comes from the
// instance's absolute position (steady across floating-origin rebases), and the offset is applied
// along the world wind direction despite each instance's random yaw.

global uniform vec3 world_origin_offset;
// xy = world wind direction (unit, XZ plane), z = strength (m), w = speed (rad/s).
global uniform vec4 wind;
// The fox and up to three animals near it (GrassBender): xyz = position in the scene, w = how
// far around it plants bend (m, 0 = nobody).
global uniform vec4 bender_0;
global uniform vec4 bender_1;
global uniform vec4 bender_2;
global uniform vec4 bender_3;

// Per-type sway multiplier (0 = rigid).
uniform float sway = 0.0;
// How far it leans away from animals (0 = never, 1 = almost to the ground).
uniform float bend = 0.0;
// Model height (model units) the sway is normalised by.
uniform float model_height = 1.0;
// Distance from the camera at which the plant has shrunk to nothing (m, 0 = never shrinks). Each
// plant has its own, so a meadow grows in bit by bit and not chunk by chunk.
uniform float draw_distance = 0.0;

// Size (0..1) of the plant whose foot is at `origin` (scene), seen from `camera`.
float size_at_distance(vec3 origin, vec3 camera) {
	if (draw_distance <= 0.0) {
		return 1.0;
	}
	vec2 place = floor((origin.xz + world_origin_offset.xz) * 4.0 + 0.5);
	float own = fract(sin(dot(mod(place, 1024.0), vec2(12.9898, 78.233))) * 43758.5453);
	float gone = draw_distance * mix(0.8, 1.0, own);
	return 1.0 - smoothstep(gone * 0.7, gone, distance(origin, camera));
}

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

// `vertex` (model space) moved by the wind and by the animals near it, and shrunk with distance.
vec3 moved_by_wind_and_animals(vec3 vertex, mat4 model, float time, vec3 camera) {
	float size = size_at_distance(model[3].xyz, camera);
	if (size <= 0.0) {
		return vec3(0.0);
	}
	if (sway > 0.0 || bend > 0.0) {
		float h = clamp(vertex.y / model_height, 0.0, 1.0);
		vec3 origin = model[3].xyz;
		vec3 instance_origin = origin + world_origin_offset;
		float phase = dot(instance_origin.xz, vec2(0.37, 0.23));
		float gust = 0.65 + 0.35 * sin(time * wind.w + phase);
		float flutter = 0.15 * sin(time * wind.w * 2.7 + phase * 3.1);
		vec3 world_offset = vec3(wind.x, 0.0, wind.y) * wind.z * sway * (gust + flutter);
		if (bend > 0.0) {
			vec3 at = (model * vec4(vertex, 1.0)).xyz;
			at.y = origin.y;
			vec2 push = push_from(bender_0, at) + push_from(bender_1, at)
					+ push_from(bender_2, at) + push_from(bender_3, at);
			push *= bend / max(length(push), 1.0);
			// Tips go sideways and down, about as if the stem kept its length.
			float height = model_height * length(model[1].xyz);
			float drop = 1.0 - sqrt(max(1.0 - dot(push, push), 0.0));
			world_offset += vec3(push.x, -drop, push.y) * height;
		}
		vertex += inverse(mat3(model)) * (world_offset * h * h);
	}
	return vertex * size;
}
