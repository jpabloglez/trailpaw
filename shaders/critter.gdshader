// Small animals with one continuous skin (assets/critters, tools/make_critters.py): legs that
// bound, walk or paddle, ears laid back when fleeing, tails, heads that nibble, sitting up and
// curling into a ball. All on the GPU, from per-instance data, so moving them costs no CPU.
// Each kind sets the uniforms it needs (CritterKind.model_motion).
//
// Vertices: UV = the joint a limb turns about (Y, Z); UV2.x = the limb (1 fore legs, 2 hind
// legs, 3 ears, 4 tail, 5 spines), UV2.y = how much the vertex follows it (spines: its height
// on the skin); COLOR.a = 1 − how much it follows the head.
// INSTANCE_CUSTOM: x = progress of the move (0 … 1), y = its strength (0 standing … 1 fleeing),
// z = the instance's own phase (0 … 1), plus 1 while swimming, w = its mood: 1 scared (ears
// back, or curled up), −1 sitting up.
shader_type spatial;

// Swing of the legs at full strength, and pitch of the body in a bound (radians).
uniform float fore_swing = 1.15;
uniform float hind_swing = 1.25;
uniform float body_pitch = 0.28;
uniform float ears_back = 1.0;
// Legs in turn (true) or together, in bounds (false); how many steps or bounds a calm move and a
// fleeing one take, and how high the extra bounds are (m).
uniform bool walks = false;
uniform vec2 strides = vec2(1.0, 1.0);
uniform float bounce = 0.0;
// Legs that stick out sideways swing level, about a hip this far from the spine (m; 0: legs
// under the body, swinging about UV).
uniform float splayed = 0.0;
// The body waving from side to side: how far at the nose and at the tail (m), waves along it
// (radians per metre) and its speed (radians per second; 0: with the steps).
uniform vec2 sway = vec2(0.0, 0.0);
uniform float sway_length = 20.0;
uniform float sway_rate = 0.0;
// How far the head draws back when scared (m), how far it turns to look about (radians) and how
// far the throat swells (m).
uniform float tuck = 0.0;
uniform float look_turn = 0.0;
uniform float throat = 0.0;
// How far the head dips to nibble (radians) and the neck it turns about (Y, Z in metres).
uniform float nibble_dip = 0.85;
uniform vec2 neck = vec2(0.14, -0.075);
// The tail: straightening in a bound, and waving (radians) while swimming and on land.
uniform float tail_stretch = 0.0;
uniform vec2 tail_wave = vec2(0.0, 0.0);
// Sitting up: how far (radians) and about which point (Y, Z).
uniform float sit_angle = 0.0;
uniform vec2 sit_hip = vec2(0.03, 0.1);
// Curling into a ball: its centre (Y, Z), its radius (0: does not curl) and its colour.
uniform vec2 curl_centre = vec2(0.06, 0.01);
uniform float curl_radius = 0.0;
uniform vec3 curl_colour : source_color = vec3(0.5);

// Turns (y, z) about a joint: positive swings a leg forwards, lays ears back, lifts the head.
vec2 turned(vec2 yz, vec2 joint, float angle) {
	vec2 rel = yz - joint;
	float c = cos(angle);
	float s = sin(angle);
	return joint + vec2(rel.x * c - rel.y * s, rel.x * s + rel.y * c);
}

void vertex() {
	float strength = INSTANCE_CUSTOM.y;
	float swim = step(1.0, INSTANCE_CUSTOM.z);
	float phase = fract(INSTANCE_CUSTOM.z);
	float scared = max(INSTANCE_CUSTOM.w, 0.0);
	float sit = max(-INSTANCE_CUSTOM.w, 0.0) * sit_angle;
	float calm = 1.0 - scared;
	float moves = INSTANCE_CUSTOM.x * (strength > 0.7 ? strides.y : strides.x);
	float t = fract(moves);
	// Zero at both ends of a move, so one runs into the next.
	float stretch = walks ? 0.0 : sin(t * PI) * strength * (1.0 - swim);
	int limb = int(UV2.x + 0.5);
	float follow = limb == 5 ? 0.0 : UV2.y;
	float side = sign(VERTEX.x);
	float stroke = sin(TIME * mix(4.0, 9.0, strength) + phase * TAU + side * 1.57);

	float angle = 0.0;
	if (limb == 1 || limb == 2) {
		float hind = limb == 2 ? -1.0 : 1.0;
		float swing = hind > 0.0 ? fore_swing : hind_swing;
		float on_land = hind * swing * stretch;
		if (walks) {
			on_land = swing * side * hind * sin(moves * TAU) * min(1.0, strength * 1.6);
		}
		if (limb == 1) {
			on_land -= 0.55 * sit;
		}
		float in_water = -0.7 + 0.45 * stroke * hind * mix(0.5, 1.0, strength);
		angle = mix(on_land, in_water, swim);
	} else if (limb == 3) {
		// Now and then one ear flicks.
		float beat = fract(TIME * 0.23 + phase + side * 0.17);
		float flick = smoothstep(0.0, 0.02, beat) * (1.0 - smoothstep(0.03, 0.07, beat));
		angle = ears_back * scared + 0.35 * stretch + 0.3 * flick * calm;
	} else if (limb == 4) {
		float wave = sin(TIME * mix(1.6, 6.0, max(swim, strength)) + phase * TAU - follow * 1.8);
		angle = tail_stretch * stretch + mix(tail_wave.y, tail_wave.x, swim) * wave;
		VERTEX.yz = turned(VERTEX.yz, UV, -sit);  // it stays on the ground
		NORMAL.yz = turned(NORMAL.yz, vec2(0.0), -sit);
	}
	angle *= follow;
	if (splayed > 0.0 && (limb == 1 || limb == 2)) {
		// Forwards is −Z on both sides; the foot leaves the ground as it comes forward.
		vec2 out_back = turned(vec2(abs(VERTEX.x), VERTEX.z), vec2(splayed, UV.y), -angle);
		float lifts = max(0.0, cos(moves * TAU) * side * (limb == 1 ? 1.0 : -1.0));
		VERTEX.xz = vec2(out_back.x * side, out_back.y);
		VERTEX.y += 0.25 * splayed * lifts * follow * min(1.0, strength * 1.6);
		vec2 facing = turned(vec2(NORMAL.x * side, NORMAL.z), vec2(0.0), -angle);
		NORMAL.xz = vec2(facing.x * side, facing.y);
	} else {
		VERTEX.yz = turned(VERTEX.yz, UV, angle);
		NORMAL.yz = turned(NORMAL.yz, vec2(0.0), angle);
	}

	// The head: dipping to nibble for a while, with small quick bites; level when sitting up,
	// tucked in when curled up.
	float graze = smoothstep(0.25, 0.6, sin(TIME * 0.55 + phase * TAU));
	graze *= calm * (1.0 - strength) * (1.0 - swim);
	float bite = 0.06 * sin(TIME * 13.0 + phase * 40.0);
	float curl = curl_radius > 0.0 ? scared : 0.0;
	float dip = -(nibble_dip + bite) * graze * (sit > 0.0 ? 0.3 : 1.0) - 0.75 * sit - 1.5 * curl;
	dip *= 1.0 - COLOR.a;
	float glance = sin(TIME * 0.7 + phase * 31.0) + 0.6 * sin(TIME * 1.13 + phase * 17.0);
	glance = smoothstep(0.35, 0.5, glance) - smoothstep(0.35, 0.5, -glance);
	float look = look_turn * glance * (1.0 - COLOR.a) * calm * (1.0 - strength);
	VERTEX.xz = turned(VERTEX.xz, vec2(0.0, neck.y), look);
	NORMAL.xz = turned(NORMAL.xz, vec2(0.0), look);
	VERTEX.z += tuck * scared * (1.0 - COLOR.a);
	float gulp = max(0.0, sin(TIME * 7.0 + phase * TAU)) * (1.0 - COLOR.a);
	VERTEX += NORMAL * throat * gulp * smoothstep(0.2, 0.8, -NORMAL.y);
	VERTEX.yz = turned(VERTEX.yz, neck, dip);
	NORMAL.yz = turned(NORMAL.yz, vec2(0.0), dip);

	// The whole body: nose up leaving the ground, nose down landing; upright when sitting, the
	// hind feet staying where they are.
	float pitch = walks ? 0.0 : body_pitch * sin(t * TAU) * strength * (1.0 - swim);
	VERTEX.yz = turned(VERTEX.yz, vec2(0.1, 0.0), pitch);
	NORMAL.yz = turned(NORMAL.yz, vec2(0.0), pitch);
	VERTEX.y += bounce * stretch;
	float upright = limb == 2 ? sit * (1.0 - follow) : sit;
	VERTEX.yz = turned(VERTEX.yz, sit_hip, upright);
	NORMAL.yz = turned(NORMAL.yz, vec2(0.0), upright);

	if (sway != vec2(0.0)) {
		float along = smoothstep(-0.15, 0.2, VERTEX.z);
		float wave = sway_rate > 0.0 ? TIME * sway_rate + phase * TAU : moves * TAU;
		float much = sway_rate > 0.0 ? 1.0 : min(1.0, strength * 1.6);
		VERTEX.x += mix(sway.x, sway.y, along) * sin(wave - VERTEX.z * sway_length) * much;
	}

	if (curl > 0.0) {
		vec3 centre = vec3(0.0, curl_centre);
		vec3 away = VERTEX - centre;
		float reach = curl_radius + (limb == 5 ? UV2.y - 0.004 : 0.0);  // spines rooted in it
		VERTEX = centre + normalize(away) * mix(length(away), reach, curl);
		if (limb != 5) {
			NORMAL = normalize(mix(NORMAL, normalize(away), curl));
			COLOR.rgb = mix(COLOR.rgb, curl_colour, curl);
		}
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.9;
}
