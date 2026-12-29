// Birds and insects with one continuous skin (assets/critters, tools/make_critters.py): wings
// that open, beat and bend at the wrist, legs that step, paddle or trail behind, and a head that
// pecks and looks about. All on the GPU, from per-instance data. Each kind sets the uniforms it needs
// (model_motion in CritterKind, BirdSettings, SoarerSettings and FlitterKind).
//
// Vertices: UV = the joint a leg turns about (Y, Z); UV2.x = the limb (2 legs, 6 open wings);
// UV2.y = on a wing, how far out along it (0 … 1), on the body, how much it takes the flock's
// colour; COLOR.a = 1 − how much it follows the head.
// INSTANCE_CUSTOM: x = how open the wings are (0 folded, unseen … 1 flying), y = the instance's
// own phase (0 … 1), plus 1 while swimming, z = progress of a step (0 … 1; negative: it stands
// still and does not peck), w = index of the flock's colour in tints.
shader_type spatial;

// Wingbeats: speed (radians per second), swing at the shoulder and at the wrist (radians), and
// how far the wings are raised on average.
uniform float flap_rate = 20.0;
uniform vec2 flap = vec2(0.8, 0.5);
uniform float raised = 0.1;
// The shoulder (X, Y, Z in metres) and how far out along the wing the wrist is (0 … 1).
uniform vec3 shoulder = vec3(0.02, 0.08, 0.0);
uniform float wrist = 0.45;
// How much later the hind wings beat than the fore ones (radians; dragonflies).
uniform float hind_lag = 0.0;
// Whether the wings take the flock's colour (a dragonfly's are clear).
uniform bool tints_wings = true;
// Always flying (birds that soar).
uniform bool soars = false;
// How far the body leans forward in flight, and the legs trail behind it (radians).
uniform float fly_pitch = 0.0;
uniform float leg_trail = 1.2;
// Swing of the legs in a step (radians) and steps per move.
uniform float leg_swing = 0.5;
uniform float strides = 1.0;
// How far the head dips to peck, how far it turns to look about (radians), and the neck it turns
// about (Y, Z in metres).
uniform float nibble_dip = 0.0;
uniform float look_turn = 0.5;
uniform vec2 neck = vec2(0.08, -0.02);
// Colours of the flocks.
uniform vec3 tints[8];
// 0 holds it still (portraits).
uniform float liveliness = 1.0;

// Turns (y, z) about a joint: positive swings a leg forwards and lifts the head.
vec2 turned(vec2 yz, vec2 joint, float angle) {
	vec2 rel = yz - joint;
	float c = cos(angle);
	float s = sin(angle);
	return joint + vec2(rel.x * c - rel.y * s, rel.x * s + rel.y * c);
}

void vertex() {
	float open = soars ? 1.0 : INSTANCE_CUSTOM.x;
	float swim = step(1.0, INSTANCE_CUSTOM.y);
	float phase = fract(INSTANCE_CUSTOM.y);
	float moving = max(INSTANCE_CUSTOM.z, 0.0);
	float pecks = step(0.0, INSTANCE_CUSTOM.z) * (1.0 - open) * liveliness;
	int limb = int(UV2.x + 0.5);
	float side = sign(VERTEX.x);
	float beat = TIME * flap_rate + phase * TAU;

	if (limb == 6) {
		if (tints_wings && tints[0].r > 0.0) {
			COLOR.rgb *= tints[int(INSTANCE_CUSTOM.w + 0.5)];
		}
		beat -= hind_lag * step(shoulder.z, VERTEX.z);
		// The hand follows the arm a little later, so the wing bends.
		vec2 at = vec2(abs(VERTEX.x), VERTEX.y);
		vec2 up = vec2(NORMAL.x * side, NORMAL.y);
		float hand = flap.y * sin(beat - 0.9) * smoothstep(wrist - 0.12, wrist + 0.12, UV2.y);
		vec2 joint = vec2(abs(VERTEX.x) / max(UV2.y, 0.001) * min(UV2.y, wrist), shoulder.y);
		at = turned(at, joint, hand);
		up = turned(up, vec2(0.0), hand);
		float arm = raised + flap.x * sin(beat);
		at = turned(at, shoulder.xy, arm);
		up = turned(up, vec2(0.0), arm);
		VERTEX = vec3(at.x * side, at.y, VERTEX.z);
		VERTEX = mix(vec3(shoulder.x * 0.5 * side, shoulder.yz), VERTEX, open);
		NORMAL = vec3(up.x * side, up.y, NORMAL.z);
	} else {
		if (UV2.y > 0.0 && limb == 0) {
			COLOR.rgb *= mix(vec3(1.0), tints[int(INSTANCE_CUSTOM.w + 0.5)], UV2.y);
		}
		if (limb == 2) {
			float stride = leg_swing * side * sin(moving * strides * TAU) * (1.0 - open);
			float paddle = 0.6 * sin(TIME * 5.0 + phase * TAU + side * 1.57);
			float leg = mix(stride, paddle, swim * liveliness) - leg_trail * open;
			VERTEX.yz = turned(VERTEX.yz, UV, leg * UV2.y);
			NORMAL.yz = turned(NORMAL.yz, vec2(0.0), leg * UV2.y);
		}
		// The head: pecking now and then in quick dips, else turning to look about in jerks; in
		// flight it stays level.
		float head = 1.0 - COLOR.a;
		float graze = smoothstep(0.25, 0.5, sin(TIME * 0.8 + phase * TAU)) * pecks;
		float peck = 0.75 + 0.25 * sin(TIME * 9.0 + phase * 40.0);
		float dip = (fly_pitch * open - nibble_dip * graze * peck) * head;
		float glance = sin(TIME * 0.7 + phase * 31.0) + 0.6 * sin(TIME * 1.13 + phase * 17.0);
		glance = smoothstep(0.35, 0.5, glance) - smoothstep(0.35, 0.5, -glance);
		float look = look_turn * glance * head * (1.0 - open) * (1.0 - graze) * liveliness;
		VERTEX.xz = turned(VERTEX.xz, vec2(0.0, neck.y), look);
		NORMAL.xz = turned(NORMAL.xz, vec2(0.0), look);
		VERTEX.yz = turned(VERTEX.yz, neck, dip);
		NORMAL.yz = turned(NORMAL.yz, vec2(0.0), dip);
		VERTEX.yz = turned(VERTEX.yz, shoulder.yz, -fly_pitch * open);
		NORMAL.yz = turned(NORMAL.yz, vec2(0.0), -fly_pitch * open);
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.9;
}
