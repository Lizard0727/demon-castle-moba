shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_premul_alpha;
// Ground effect quad for SkillVfx / SkillZone: soft-edged disc, expanding shockwave ring, cone / line telegraphs.
// The quad (PlaneMesh 2x2, centred) is scaled to the effect radius so local UV (-1..1) == radius units.
// Premultiplied alpha: ALBEDO is the glow, ALPHA the cover, so alpha 0 is additive and alpha 1 is opaque.
// All animation comes from the `age` uniform (driven by one tween / the zone's _process), no per-vertex work.
uniform vec4 color : source_color = vec4(1.0);
uniform vec4 accent : source_color = vec4(1.0);
uniform int mode = 0;            // 0 disc, 1 shockwave, 2 cone (+z forward), 3 line (+z forward, x = half width)
uniform float age = 0.0;         // seconds since spawn
uniform float life = 1.0;        // total seconds (fade out over the last `fade`)
uniform float fade = 0.35;
uniform float alpha = 0.6;       // overall strength
uniform float glow = 1.0;        // 0 = plain alpha blend, 1 = additive-like
uniform float soft = 0.18;       // edge softness (radius fraction)
uniform float rim = 0.07;        // rim thickness (radius fraction)
uniform float fill = 1.0;        // 0..1 telegraph fill-up (area or length)
uniform float r0 = 0.15;         // shockwave start radius
uniform float runes = 6.0;       // rune ticks (0 = none)
uniform float spin = 0.35;       // rune rotation speed (turns / s)
uniform float pulse = 3.0;       // rim pulse speed
uniform float half_angle = 0.8;  // cone half angle (radians)
uniform float lowq = 0.0;        // 1: skip rune layers
uniform float body = 1.0;        // disc fill multiplier (large zones use ~0.3: faint fill, bright rim only)
uniform float runek = 1.0;       // rune tick strength multiplier (sparser on large zones)

float tick_ring(float r, float ang, float n, float ra, float rb, float duty) {
	float band = smoothstep(ra - 0.01, ra, r) * (1.0 - smoothstep(rb, rb + 0.01, r));
	float seg = fract(ang * n / 6.2831853);
	return band * (1.0 - smoothstep(duty, duty + 0.08, seg)) * smoothstep(0.0, 0.08, seg);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float fo = 1.0 - smoothstep(max(life - fade, 0.0), life, age);
	float fi = smoothstep(0.0, 0.1, age);
	float env = fo * fi;
	float a = 0.0;
	float h = 0.0;   // highlight (rim / rune) strength
	float pul = 0.85 + 0.15 * sin(age * pulse * 6.2831853);
	if (mode == 0) {
		float edge = 1.0 - smoothstep(1.0 - soft, 1.0, r);
		float fr = fill >= 0.999 ? 2.0 : fill;
		float inside = fill >= 0.999 ? 1.0 : 1.0 - smoothstep(fr - 0.05, fr, r);
		float body_a = mix(0.22, 0.85, smoothstep(0.1, 1.0, r)) * edge;
		a = body_a * (fill >= 0.999 ? 1.0 : (0.35 + 0.65 * inside)) * body;
		float rimv = smoothstep(1.0 - rim - soft * 0.5, 1.0 - rim, r) * (1.0 - smoothstep(1.0 - 0.01, 1.0, r));
		h = rimv * pul * (1.0 + (1.0 - body) * 0.7);   // big faint discs get a brighter rim
		if (lowq < 0.5 && runes > 0.5) {
			float rot = age * spin * 6.2831853;
			float t1 = tick_ring(r, ang + rot, runes * 2.0, 0.8, 0.88, 0.4);
			float t2 = tick_ring(r, ang - rot * 0.6, runes, 0.5, 0.58, 0.7);
			float thin = smoothstep(0.63, 0.64, r) * (1.0 - smoothstep(0.65, 0.66, r));
			h = max(h, max(t1, t2) * 0.55);
			h = max(h, thin * 0.35);
		}
		if (fill < 0.999) {
			float lead = smoothstep(0.04, 0.0, abs(r - fill)) * step(r, 1.0);
			h = max(h, lead * 0.9);
		}
	} else if (mode == 1) {
		float k = clamp(age / max(life, 0.001), 0.0, 1.0);
		float e = 1.0 - pow(1.0 - k, 3.0);
		float rr = mix(r0, 1.0, e);
		float w = mix(0.2, 0.04, e);
		float tail = smoothstep(rr - w * 3.5, rr, r) * (1.0 - smoothstep(rr, rr + 0.025, r));
		float lead = smoothstep(rr - w, rr, r) * (1.0 - smoothstep(rr, rr + 0.02, r));
		a = tail * 0.45 * (1.0 - k) * body;   // big shockwaves keep only the leading ring
		h = lead * (1.0 - k * 0.7);
		env = 1.0;
	} else if (mode == 2) {
		float aa = abs(atan(p.x, p.y));
		float inside_sector = 1.0 - smoothstep(half_angle - 0.04, half_angle, aa);
		float edge = 1.0 - smoothstep(1.0 - soft, 1.0, r);
		float fr = fill;
		float inside = 1.0 - smoothstep(fr - 0.05, fr, r);
		a = inside_sector * edge * (0.12 + 0.5 * inside);
		float side = smoothstep(half_angle - 0.07, half_angle - 0.02, aa) * inside_sector;
		float arc = smoothstep(1.0 - rim, 1.0 - rim * 0.3, r) * (1.0 - smoothstep(1.0 - 0.01, 1.0, r)) * inside_sector;
		float lead = smoothstep(0.05, 0.0, abs(r - fr)) * inside_sector;
		h = max(max(side * edge, arc), lead * 0.8);
	} else {
		float ax = abs(p.x);
		float zz = (UV.y);
		float inside_x = 1.0 - smoothstep(1.0 - soft, 1.0, ax);
		float edge_z = smoothstep(0.0, 0.03, zz) * (1.0 - smoothstep(0.97, 1.0, zz));
		float inside = 1.0 - smoothstep(fill - 0.03, fill, zz);
		a = inside_x * edge_z * (0.12 + 0.5 * inside);
		float side = smoothstep(1.0 - rim * 2.0, 1.0 - rim * 0.5, ax) * edge_z;
		float lead = smoothstep(0.04, 0.0, abs(zz - fill)) * inside_x;
		h = max(side, lead * 0.9);
	}
	vec3 base = color.rgb;
	vec3 hi = mix(accent.rgb, vec3(1.0), 0.35);
	float ca = clamp((a * 0.55 + h) * alpha * env, 0.0, 1.0);
	// glow = 1: all additive (alpha 0); glow = 0: normal blend (rgb premultiplied by cover)
	vec3 rgb = (base * a * 0.8 + hi * h * 0.85) * alpha * env;
	ALBEDO = rgb * mix(0.55, 1.0, glow);
	ALPHA = ca * (1.0 - glow * 0.85);
}
