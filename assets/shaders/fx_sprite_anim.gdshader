shader_type spatial;
render_mode unshaded, cull_disabled, depth_prepass_alpha;
// Billboarded painted character with a "puppet" vertex rig.
//
// The quad (QuadMesh subdivided ~12x20) stands on the ground, origin at the feet. The sprite is a single
// cut-out, so the rig deforms it by zones of the normalised height h (0 feet .. 1 head) and of the
// screen-space x (xs -1..1): legs scissor-step (left/right halves in antiphase, with foot lift), the torso
// rolls and counter-leans, the head lags behind, and an "arm" region (front half of the torso band)
// swings around a shoulder pivot for attacks and casts. Poses are NOT decided here: UnitAnim
// (src/gameplay/unit_anim.gd) runs the state machine and feeds eased channels through the packed
// vec4 uniforms below; per-character feel comes from assets/data/unit_anim.json (p_* uniforms, static).
//
// Channel layout (dynamic, set every frame by UnitAnim):
//   u_a = (time, moving 0..1.3, walk phase rad, lateral facing -1..1)
//   u_b = (atk -1..1 [-windup, +strike], atk_dir +-1, hit 0..1, hit_dir +-1)
//   u_c = (arm -1..1 [-raised back, +extended forward], cast_raise, cast_thrust, cast_crouch)
//   u_d = (cast_shake, stun, recall, victory)
//   u_e = (death stagger, flip -1..1, whiten, spawn 0..1)
//   u_f = (fall 0..1, melt 0..1, dissolve 0..1, fall_dir +-1)
//   u_g = (lift (world units), squash_pulse (footfall), glow, 0)

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 size = vec2(1.0, 2.0);   // world width/height of the quad
uniform vec4 tint : source_color = vec4(1.0);
// Blender frame sheet: (cell_u, cell_v, columns, frame index); cell_u 0 = plain sprite
uniform vec4 sheet = vec4(0.0);

uniform vec4 u_a = vec4(0.0);
uniform vec4 u_b = vec4(0.0, 1.0, 0.0, 1.0);
uniform vec4 u_c = vec4(0.0);
uniform vec4 u_d = vec4(0.0);
uniform vec4 u_e = vec4(0.0, 1.0, 0.0, 1.0);
uniform vec4 u_f = vec4(0.0, 0.0, 0.0, 1.0);
uniform vec4 u_g = vec4(0.0);

// profile (static per character)
uniform vec4 p_idle = vec4(0.014, 0.012, 1.8, 0.0);    // breath, sway, sway_speed, float_amp
uniform vec4 p_wave = vec4(0.006, 2.0, 0.0, 0.0);      // wave amp, wave speed, slither amp, glow pulse
uniform vec4 p_walk1 = vec4(0.05, 0.07, 0.022, 0.06);  // foot lift, leg swing, body bob, lean
uniform vec4 p_walk2 = vec4(0.02, 0.7, 0.0, 0.0);      // hip sway, head lag (rad), stomp, gait id
uniform vec4 p_walk3 = vec4(0.04, 0.0, 0.0, 0.0);      // torso roll, quad pitch, hop height, hop stretch
uniform vec4 p_atk1 = vec4(0.07, 0.2, 0.06, 0.04);     // lunge, lean, dip, reach
uniform vec4 p_atk2 = vec4(0.5, 0.1, 0.0, 0.0);        // arm swing (rad), arm lift (H), recoil, kick
uniform vec4 p_cast = vec4(0.05, 0.16, 0.05, 0.5);     // rise, arm raise, crouch, glow
uniform vec4 p_hit = vec4(0.12, 0.07, 0.09, 0.0);      // recoil, squash, head snap
uniform vec4 p_stun = vec4(0.05, 0.04, 0.0, 0.0);      // wobble, slump
uniform vec4 p_zone = vec4(0.34, 0.70, 0.0, 0.0);      // leg zone top, torso zone top
uniform vec4 p_death = vec4(0.0, 1.4, 0.0, 0.4);       // style, spin (rad factor), -, dissolve bias (+1 feet first)
uniform vec4 p_fx : source_color = vec4(0.5, 0.9, 0.8, 1.0);   // ember / spawn glow colour
uniform vec4 p_rig = vec4(0.0, 0.0, 0.0, 0.0);         // rigidity (0 puppet .. 1 stiff), rest reserved

varying float v_h;
varying vec2 v_x;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x), mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

vec2 rot_about(vec2 p, vec2 pivot, float a) {
	float c = cos(a);
	float s = sin(a);
	vec2 r = p - pivot;
	return pivot + vec2(r.x * c - r.y * s, r.x * s + r.y * c);
}

void vertex() {
	float H = size.y;
	float W = size.x;
	float t = u_a.x;
	float m = u_a.y;
	float ph = u_a.z;
	float fdx = u_a.w;
	float atk = u_b.x;
	float ad = u_b.y;
	float hit = u_b.z;
	float hd = u_b.w;
	float arm = u_c.x;
	float c_raise = u_c.y;
	float c_thrust = u_c.z;
	float c_crouch = u_c.w;
	float c_shake = u_d.x;
	float stun = u_d.y;
	float recall = u_d.z;
	float vic = u_d.w;
	float flip = u_e.y;
	float spawn = u_e.w;
	float stag = u_e.x;
	float fall = u_f.x;
	float melt = u_f.y;
	float dis = u_f.z;
	float fdir = u_f.w;

	float zl = max(p_zone.x, 0.04);
	float zt = max(p_zone.y, zl + 0.08);
	float gait = p_walk2.w;
	float amp = 1.0 - p_rig.x;

	vec2 p = VERTEX.xy;
	float h = clamp(p.y / H, 0.0, 1.0);
	v_h = h;
	v_x = vec2(UV.x, h);

	// ---- turn (mirror) around the vertical axis; deformation below works in screen space
	p.x *= flip;
	float xs = p.x / (W * 0.5);

	float ox = 0.0;
	float oy = 0.0;
	float sy = 1.0;

	// ---- idle: breathing, weight shift, floating, cloth / tentacle wave
	sy += p_idle.x * sin(t * 2.2);
	ox += p_idle.y * H * h * h * sin(t * p_idle.z) * amp;
	oy += p_idle.w * sin(t * 1.7) + p_idle.w * 0.35 * sin(t * 2.9 + 1.0);
	ox += p_wave.x * H * sin(t * p_wave.y + h * 7.0) * (0.25 + 0.75 * (1.0 - h)) * (0.4 + 0.6 * h);
	ox += p_wave.z * H * sin(t * 3.2 - h * 5.0 + ph * 0.5) * h * h * (0.35 + 0.65 * min(m, 1.0));

	// ---- walking / running
	if (m > 0.001) {
		float lw = 1.0 - smoothstep(0.0, zl, h);              // leg weight: full at the feet, 0 at the hip
		float up = smoothstep(0.0, zl * 1.25, h);             // everything above the hips
		float sideR = smoothstep(-0.2, 0.2, xs);
		float sA = sin(ph);
		float cA = cos(ph);
		float fs = clamp(fdx * 2.5, -1.0, 1.0);
		float sdir = fs >= 0.0 ? 1.0 : -1.0;
		float stride_k = (0.3 + 0.7 * abs(fs)) * sdir;      // steps swing along the screen only when moving sideways
		if (gait < 1.5) {   // 0 biped, 1 quadruped
			float liftR = max(sA, 0.0);
			float liftL = max(-sA, 0.0);
			oy += mix(liftL, liftR, sideR) * p_walk1.x * H * lw * m;
			ox += mix(cA, -cA, sideR) * p_walk1.y * H * lw * m * stride_k;
			oy += abs(sA) * p_walk1.z * H * up * m;
			ox += sA * p_walk2.x * H * up * m * amp;
			ox += sA * p_walk3.x * H * (h - zl) * up * m * amp;           // torso roll (waddle)
			float hw = smoothstep(zt - 0.12, zt + 0.1, h);                 // head lags behind the torso
			ox += p_walk2.x * 0.9 * H * (sin(ph - p_walk2.y) - sA) * hw * m;
			oy += p_walk1.z * 0.7 * H * (abs(sin(ph - p_walk2.y)) - abs(sA)) * hw * m;
			oy += p_walk3.y * H * sA * xs * sdir * m;                      // quadruped pitch
			sy -= p_walk2.z * pow(1.0 - abs(sA), 5.0) * m;                 // heavy footfall squash
		} else if (gait < 2.5) {   // float / glide: no legs, hem trails, gentle bob
			oy += sin(ph * 0.5) * p_walk1.z * H * m;
			ox -= fdx * 0.05 * H * (1.0 - h) * m;
			ox += sA * p_walk2.x * 0.5 * H * h * m;
		} else if (gait < 3.5) {   // rigid / rolling: tiny jitter
			oy += abs(sA) * p_walk1.z * H * m * 0.5;
			ox += sA * p_walk3.x * H * h * m * 0.3;
		} else if (gait < 4.5) {   // slither (handled by p_wave.z), small bob
			oy += abs(sA) * p_walk1.z * H * m * 0.4;
			ox += sA * p_walk2.x * H * h * m;
		} else {                    // hop
			float hp = max(sin(ph * 0.5), 0.0);
			oy += hp * p_walk3.z * H * m;
			sy += (hp - 0.3) * p_walk3.w * m;
		}
		ox += p_walk1.w * H * pow(h, 1.6) * fdx * m;                       // forward lean
	}

	// ---- attack body channel: windup pulls back, strike lunges
	float apos = max(atk, 0.0);
	float aneg = max(-atk, 0.0);
	ox += ad * H * p_atk1.x * atk * (0.25 + 0.75 * h);
	ox += ad * H * p_atk1.y * atk * h * h;
	sy -= p_atk1.z * (aneg * 0.9 + apos * 0.45);
	ox -= ad * H * p_atk2.z * apos * (0.3 + 0.7 * h);                      // ranged recoil
	oy += p_atk2.w * H * apos * h * h;                                     // upward kick

	// ---- cast channels
	oy += p_cast.x * H * c_raise;
	sy -= c_crouch * p_cast.z;
	ox -= ad * H * 0.03 * c_raise * h * h;
	oy += c_shake * 0.0;
	ox += c_shake * 0.01 * H * sin(t * 53.0 + h * 9.0) * h;

	// ---- hit recoil
	ox -= hd * hit * p_hit.x * H * pow(h, 1.3);
	ox -= hd * hit * p_hit.z * H * smoothstep(zt - 0.1, 1.0, h);
	oy -= hit * p_hit.z * 0.5 * H * smoothstep(zt, 1.0, h);
	sy -= hit * p_hit.y;

	// ---- stun wobble / slump, recall levitation, victory hop
	ox += stun * p_stun.x * H * sin(t * 8.5 + h * 2.0) * h * h;
	oy += stun * p_stun.x * 0.4 * H * cos(t * 8.5) * smoothstep(zt, 1.0, h);
	sy -= stun * p_stun.y;
	oy += recall * (0.2 * H + 0.04 * H * sin(t * 3.0)) * (p_stun.z > 0.0 ? p_stun.z : 1.0);
	oy += vic * abs(sin(t * 6.0)) * 0.09 * H;

	// ---- spawn: rises out of the ground
	float se = clamp(spawn, 0.0, 1.0);
	oy -= (1.0 - se) * 0.18 * H;
	sy *= 0.9 + 0.1 * se;

	// ---- death: stagger, melt, fall around the feet
	ox += stag * H * 0.11 * h * h * fdir;
	sy *= 1.0 - 0.92 * melt;
	p.x *= 1.0 + 0.85 * melt * (1.0 - 0.6 * h);
	oy += dis * 0.18 * H * h;

	// ---- apply squash / stretch about the feet, keep volume roughly
	p.y *= max(sy, 0.05);
	p.x *= 1.0 - (sy - 1.0) * 0.55;
	p.x += ox;
	p.y += oy + u_g.x;

	// ---- arm region: the outer ~third of the torso band swings about a shoulder pivot.
	// p_rig.y = weapon-arm side in IMAGE space (-1 left, +1 right, 0 = the side facing the target).
	float aside = p_rig.y == 0.0 ? ad : p_rig.y * (flip < 0.0 ? -1.0 : 1.0);
	float band = smoothstep(zl, zl + 0.1, h) * (1.0 - smoothstep(zt + 0.08, zt + 0.2, h));
	float frontw = smoothstep(0.1, 0.7, xs * aside);
	// strike = arm drops on its own side; windup = arm rises (arm channel -1..1)
	float theta = -aside * arm * p_atk2.x * band * frontw;
	// thrusting cast arm: reach forward and tilt up
	theta += aside * c_thrust * p_atk2.x * 0.5 * band * frontw;
	vec2 pivot = vec2(aside * W * 0.2 + ox, (zt + 0.06) * H * sy + oy);
	p = rot_about(p, pivot, theta);
	p.y -= H * p_atk2.y * arm * band * frontw;      // arm rises on windup, drops on the strike
	p.x += ad * H * p_atk1.w * arm * band * frontw;
	p.x += ad * H * p_atk1.w * c_thrust * 1.3 * band * frontw;
	// both arms rise for casting / victory
	float sides = smoothstep(0.2, 0.8, abs(xs)) * band;
	float raise_amt = clamp(c_raise + vic * 0.8, 0.0, 1.0);
	p.y += raise_amt * p_cast.y * H * sides;
	p.x += sign(xs) * raise_amt * 0.03 * H * sides;

	// ---- fall: rotate about the foot on the fall side, then flatten
	if (fall > 0.001) {
		float a = fdir * fall * 1.5;
		vec2 fp = vec2(fdir * W * 0.18, 0.0);
		p = rot_about(p, fp, -a * p_death.y / 1.4);
		p.y *= 1.0 - 0.42 * fall;
		p.y = max(p.y, -0.02 * H);
	}

	// the billboard drops the node's basis, so carry its scale over by hand (giant / frenzy forms tween Unit.scale)
	VERTEX.xy = p * length(MODEL_MATRIX[1].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	float t = u_a.x;
	vec2 suv = UV;
	if (sheet.x > 0.0) {
		float fr = floor(sheet.w + 0.5);
		float cx = mod(fr, sheet.z);
		float cy = floor(fr / sheet.z);
		suv = (vec2(cx, cy) + clamp(UV, vec2(0.002), vec2(0.998))) * sheet.xy;
	}
	vec4 c = texture(tex, suv);
	float lum = dot(c.rgb, vec3(0.3, 0.59, 0.11));
	float cast_amt = clamp(u_c.y + abs(u_c.z) * 0.6 + u_d.w * 0.5, 0.0, 1.5);
	float glow = p_wave.w * (0.5 + 0.5 * sin(t * 3.1)) * lum * lum * 1.6 + cast_amt * p_cast.w * lum + u_g.z * lum;
	vec3 col = c.rgb * (1.0 + glow) * tint.rgb;
	float rc = u_d.z;
	col += vec3(0.25, 0.6, 1.0) * rc * (0.5 + 0.5 * sin(t * 7.0)) * 0.3 * (0.3 + lum);
	col = mix(col, vec3(1.0), u_e.z);
	float alpha = c.a * tint.a;

	float sp = u_e.w;
	if (sp < 0.999) {
		float n = vnoise(vec2(UV.x * 14.0, UV.y * 20.0) + 3.1);
		float key = mix(n, 1.0 - v_h, 0.62) ;
		float th = (1.0 - sp) * 1.25 - 0.12;
		// reveal grows from the feet upward: key small near the feet
		float vis = th - key;
		if (vis > 0.0) {
			alpha = 0.0;
		} else if (vis > -0.12) {
			col = mix(col, p_fx.rgb * 2.2, 0.85);
		}
		col += p_fx.rgb * (1.0 - sp) * 0.5 * lum;
	}
	float ds = u_f.z;
	if (ds > 0.001) {
		float n = vnoise(vec2(UV.x * 16.0, UV.y * 24.0) + 7.7);
		float hv = mix(1.0 - v_h, v_h, step(0.0, p_death.w));
		float key = mix(n, hv, abs(p_death.w));
		float th = ds * 1.3 - 0.08;
		float d = key - th;
		if (d < 0.0) {
			alpha = 0.0;
		} else if (d < 0.11) {
			col = mix(col, p_fx.rgb * 2.4, 0.9);
		}
		col *= 1.0 - 0.35 * ds;
	}
	ALBEDO = col;
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.08;
}
