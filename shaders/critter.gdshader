// Small animals with one continuous skin (assets/critters, tools/make_critters.py): legs that
// stretch and gather in each hop, ears laid back when fleeing, nibbling and twitching while
// calm. All on the GPU, from per-instance data, so moving them costs no CPU.
//
// Vertices: UV = the joint a limb turns about (Y, Z); UV2.x = the limb (1 fore legs, 2 hind
// legs, 3 ears), UV2.y = how much the vertex follows it; COLOR.a = 1 − how much it follows the
// head.
// INSTANCE_CUSTOM: x = progress of the hop (0 … 1), y = its strength (0 standing … 1 fleeing),
// z = the instance's own phase, w = ears laid back (0 … 1).
shader_type spatial;

// Swing of the legs in a full-strength hop, and pitch of the body (radians).
uniform float fore_swing = 1.15;
uniform float hind_swing = 1.25;
uniform float body_pitch = 0.28;
uniform float ears_back = 1.0;
// How far the head dips to nibble (radians) and the neck it turns about (Y, Z in metres).
uniform float nibble_dip = 0.85;
uniform vec2 neck = vec2(0.14, -0.075);

// Turns (y, z) about a joint: positive swings a leg forwards, lays ears back, lifts the head.
vec2 turned(vec2 yz, vec2 joint, float angle) {
	vec2 rel = yz - joint;
	float c = cos(angle);
	float s = sin(angle);
	return joint + vec2(rel.x * c - rel.y * s, rel.x * s + rel.y * c);
}

void vertex() {
	float t = INSTANCE_CUSTOM.x;
	float strength = INSTANCE_CUSTOM.y;
	float phase = INSTANCE_CUSTOM.z;
	float calm = 1.0 - INSTANCE_CUSTOM.w;
	// Zero at both ends of a hop, so one hop runs into the next.
	float stretch = sin(t * PI) * strength;
	float limb = UV2.x;
	float follow = UV2.y;

	float angle = 0.0;
	if (limb > 2.5) {
		// Now and then one ear flicks.
		float side = sign(VERTEX.x);
		float beat = fract(TIME * 0.23 + phase + side * 0.17);
		float flick = smoothstep(0.0, 0.02, beat) * (1.0 - smoothstep(0.03, 0.07, beat));
		angle = ears_back * INSTANCE_CUSTOM.w + 0.35 * stretch + 0.3 * flick * calm;
	} else if (limb > 1.5) {
		angle = -hind_swing * stretch;
	} else if (limb > 0.5) {
		angle = fore_swing * stretch;
	}
	angle *= follow;
	VERTEX.yz = turned(VERTEX.yz, UV, angle);
	NORMAL.yz = turned(NORMAL.yz, vec2(0.0), angle);

	// The head: dipping to nibble for a while, with small quick bites.
	float graze = smoothstep(0.25, 0.6, sin(TIME * 0.55 + phase * 6.2832)) * calm * (1.0 - strength);
	float bite = 0.06 * sin(TIME * 13.0 + phase * 40.0);
	float dip = -(nibble_dip + bite) * graze * (1.0 - COLOR.a);
	VERTEX.yz = turned(VERTEX.yz, neck, dip);
	NORMAL.yz = turned(NORMAL.yz, vec2(0.0), dip);

	// The whole body: nose up leaving the ground, nose down landing.
	float pitch = body_pitch * sin(t * TAU) * strength;
	VERTEX.yz = turned(VERTEX.yz, vec2(0.1, 0.0), pitch);
	NORMAL.yz = turned(NORMAL.yz, vec2(0.0), pitch);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.9;
}
