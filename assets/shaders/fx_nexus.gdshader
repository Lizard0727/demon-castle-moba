shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_premul_alpha;
// Patterns of the NEXUS crossover heroes (VfxExtG): AEGIS hexagons, RIFT tears / crescents / crackles, ECHO data cells / glitch blocks.
// Same conventions as fx_ground / fx_shell: premultiplied alpha (alpha 0 = additive), all animation from `age` (one tween per node).
// Quads are 2x2 (PlaneMesh) or 1x1 (QuadMesh); everything is computed from UV so the mesh only sets the footprint.
// bb: 0 none, 1 fixed-Y billboard, 2 full billboard (keeps the node scale).
uniform vec4 color : source_color = vec4(1.0);
uniform vec4 accent : source_color = vec4(1.0);
uniform int mode = 0;
uniform int bb = 0;
uniform float age = 0.0;
uniform float life = 1.0;
uniform float fade = 0.3;
uniform float alpha = 0.8;
uniform float glow = 1.0;
uniform float lowq = 0.0;
uniform float grow = 0.0;       // seconds to build out from the centre (0 = at once)
uniform float collapse = -1.0;  // hex grid: seconds at which it contracts to the centre (< 0 never)
uniform float cell = 6.0;       // grid density
uniform float seed = 0.0;
uniform float flow = 1.0;       // data cells: loop direction / speed; ring: spin
uniform int rmode = 0;          // ring: 0 static, 1 expand, 2 contract
uniform float hexm = 0.0;       // ring: 1 = hexagon outline instead of circle
uniform int glyph = 0;          // glyph: 0 bent arrow, 1 square, 2 u-turn
uniform float r0 = 0.25;       // ring: start radius of an expanding ring
uniform float rv = 0.0;         // shell reveal: 0 radial from the top (dome), 1 from the middle of the arc (shield)

varying vec3 v_pos;

void vertex() {
	v_pos = VERTEX;
	if (bb == 1) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)), 0.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(normalize(cross(INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0), MODEL_MATRIX[3]);
		MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	} else if (bb == 2) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 17.13) * 43758.5453);
}

float noise1(float x) {
	float i = floor(x);
	float f = fract(x);
	float a = fract(sin(i * 91.7 + seed) * 43758.5453);
	float b = fract(sin((i + 1.0) * 91.7 + seed) * 43758.5453);
	return mix(a, b, f * f * (3.0 - 2.0 * f));
}

// distance from the centre of the hexagon cell (0 centre .. 0.5 edge) and the cell id
vec4 hexcell(vec2 p) {
	const vec2 s = vec2(1.0, 1.7320508);
	vec4 hc = floor(vec4(p, p - vec2(0.5, 1.0)) / s.xyxy) + 0.5;
	vec4 h = vec4(p - hc.xy * s, p - (hc.zw + 0.5) * s);
	return dot(h.xy, h.xy) < dot(h.zw, h.zw) ? vec4(h.xy, hc.xy) : vec4(h.zw, hc.zw + 0.5);
}

float hexd(vec2 p) {
	p = abs(p);
	return max(dot(p, vec2(0.5, 0.8660254)), p.x);
}

// thin hexagon grid lines (1 on the line) plus the per-cell id hash
vec2 hexlines(vec2 p, float w) {
	vec4 h = hexcell(p);
	float d = hexd(h.xy);
	return vec2(smoothstep(0.5 - w, 0.5, d), hash(h.zw));
}

float band(float x, float c, float w) {
	return 1.0 - smoothstep(w * 0.5, w * 0.5 + 0.02, abs(x - c));
}

float seg(vec2 p, vec2 a, vec2 b, float w) {
	vec2 pa = p - a, ba = b - a;
	float t = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return 1.0 - smoothstep(w, w + 0.04, length(pa - ba * t));
}

void fragment() {
	float fo = 1.0 - smoothstep(max(life - fade, 0.0), life, age);
	float fi = smoothstep(0.0, 0.06, age);
	float env = fo * fi;
	float a = 0.0;     // body cover
	float h = 0.0;     // highlight
	float dark = 0.0;  // black cover (RIFT cores): blended in, not added
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float gk = grow > 0.0 ? clamp(age / grow, 0.0, 1.0) : 1.0;
	gk = 1.0 - pow(1.0 - gk, 3.0);
	if (mode == 0) {
		// AEGIS ground hex matrix: expands to the rim, then (collapse >= 0) contracts to the centre
		float ck = collapse >= 0.0 ? clamp((age - collapse) / 0.35, 0.0, 1.0) : 0.0;
		ck = ck * ck;
		float sc = max(1.0 - ck, 0.04);
		vec2 q = p / sc;
		float rq = length(q);
		float inside = 1.0 - smoothstep(gk - 0.04, gk, rq);
		inside *= 1.0 - smoothstep(0.96, 1.0, rq);
		vec2 hl = hexlines(q * cell, 0.07);
		float tw = 0.55 + 0.45 * sin(age * 4.0 + hl.y * 6.2831);
		float cellfill = step(0.82, hl.y) * (0.35 + 0.35 * sin(age * 5.0 + hl.y * 30.0));
		a = inside * (0.12 + cellfill * 0.5) * mix(0.6, 1.0, rq);
		h = inside * (hl.x * tw * 0.75 + cellfill * 0.25);
		float rimv = band(rq, min(gk, 0.97), 0.05) * step(rq, 1.0);
		h = max(h, rimv);
		h += ck * (1.0 - smoothstep(0.0, 0.25, rq)) * 1.2;   // bright knot where the lines meet
	} else if (mode == 1) {
		// AEGIS hex energy shell (dome / curved shield): fresnel + hex lines, builds outward, gentle pulse
		float f = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 1.5);
		float rev = rv < 0.5 ? length(v_pos.xz) : abs(UV.x - 0.5) * 2.0;
		float built = 1.0 - smoothstep(gk - 0.06, gk, rev);
		float edge = band(rev, gk, 0.06) * (1.0 - step(0.999, gk));
		vec2 g = rv < 0.5 ? vec2(UV.x * cell * 4.0, UV.y * cell * 1.6) : vec2(UV.x * cell, UV.y * cell * 0.45);
		vec2 hl = hexlines(g, 0.08);
		float pul = 0.8 + 0.2 * sin(age * 5.0);
		float base = clamp((v_pos.y + 0.03) / 0.12, 0.0, 1.0);
		float top = rv > 0.5 ? (1.0 - smoothstep(0.85, 1.0, UV.y)) * smoothstep(0.0, 0.08, UV.y) : 1.0;
		float side = rv > 0.5 ? 1.0 - smoothstep(0.9, 1.0, abs(UV.x - 0.5) * 2.0) : 1.0;
		float m = built * base * top * side;
		float lit = step(0.9, hl.y) * (0.5 + 0.5 * sin(age * 6.0 + hl.y * 40.0));
		a = m * (0.08 + rv * 0.12 + 0.35 * f + lit * 0.2);
		h = m * ((hl.x * (lowq > 0.5 ? 0.35 : 0.7) + f * 0.4) * pul + lit * 0.4) + edge * base * 0.9;
	} else if (mode == 2) {
		// ECHO data field: square cells flowing round in a loop, expanding from the centre
		float inside = (1.0 - smoothstep(gk - 0.05, gk, r)) * (1.0 - smoothstep(0.95, 1.0, r));
		float ang = atan(p.y, p.x) / 6.2831853 + 0.5;
		vec2 g = vec2(ang * cell * 6.0 + age * flow * 1.5, r * cell * 2.0);
		vec2 id = floor(g);
		vec2 fr = fract(g);
		float sq = step(0.12, fr.x) * step(fr.x, 0.88) * step(0.12, fr.y) * step(fr.y, 0.88);
		float line = 1.0 - step(0.06, fr.x) * step(fr.x, 0.94) * step(0.06, fr.y) * step(fr.y, 0.94);
		float hv = hash(id + floor(age * 3.0) * vec2(0.0, 7.0));
		float on = step(0.72, hv);
		a = inside * (0.1 + on * sq * 0.45) * mix(0.5, 1.0, r);
		h = inside * (line * 0.35 + on * sq * 0.45 * (0.6 + 0.4 * sin(age * 9.0 + hv * 20.0)));
		h = max(h, band(r, min(gk, 0.97), 0.04) * step(r, 1.0));
		float sweep = band(fract(ang - age * flow * 0.25), 0.5, 0.04) * inside * 0.6;
		h += sweep * (1.0 - lowq);
	} else if (mode == 3) {
		// RIFT standing tear: jagged vertical slit, black core, red glow, closes in the last 0.25 s
		float shut = 1.0 - smoothstep(life - 0.3, life - 0.02, age);
		float open = smoothstep(0.0, 0.15, age) * shut;
		float y = UV.y;
		float prof = sin(clamp(y, 0.0, 1.0) * 3.14159);
		float wob = (noise1(y * 14.0 + age * 3.0) - 0.5) * 0.18 + (noise1(y * 37.0 - age * 9.0) - 0.5) * 0.08;
		float x = p.x - wob * prof;
		float w = 0.3 * prof * open;
		float core = 1.0 - smoothstep(w * 0.55, w, abs(x));
		float edge = (1.0 - smoothstep(w, w + 0.06, abs(x))) * prof * open;
		float halo = exp(-abs(x) * 3.5) * prof * open;
		dark = core * 0.95;
		h = edge * 1.1 + halo * 0.35;
		a = halo * 0.5;
	} else if (mode == 4) {
		// RIFT crescent (flat, +z forward): outer disc minus a disc shifted back -> half moon, black body, red lip
		float d1 = length(p);
		float d2 = length(p - vec2(0.0, -0.42));
		float moon = (1.0 - smoothstep(0.95, 1.0, d1)) * smoothstep(0.78, 0.86, d2);
		float lip = moon * (1.0 - smoothstep(0.0, 0.12, 1.0 - d1));
		float inner = moon * smoothstep(0.86, 0.9, d2) * (1.0 - smoothstep(0.9, 1.05, d2));
		dark = moon * 0.75;
		h = lip * 1.2 + inner * 0.5;
		a = moon * 0.3;
	} else if (mode == 5) {
		// ECHO glitch blocks: flickering pixel squares in a body silhouette (cell > 0) or a burst (cell < 0)
		float n = 12.0;
		vec2 id = floor(UV * n);
		float t = floor(age * 14.0);
		float jx = (hash(vec2(id.y, t)) - 0.5) * step(0.8, hash(vec2(t, 3.0))) * 0.25;
		vec2 uv2 = vec2(UV.x + jx, UV.y);
		id = floor(uv2 * n);
		vec2 c = (id + 0.5) / n - 0.5;
		float shape;
		if (cell > 0.0) {
			float body = step(abs(c.x), 0.24 - 0.09 * smoothstep(0.1, -0.45, c.y)) * step(-0.48, c.y) * step(c.y, 0.12);
			float head = step(length(c - vec2(0.0, 0.27)), 0.16);
			shape = max(body, head);
		} else {
			shape = step(length(c), 0.45 * gk + 0.05) * step(0.35, hash(id + t));
		}
		float on = step(cell > 0.0 ? 0.12 : 0.3, hash(id + t * 1.7)) * shape;
		vec2 fr = fract(uv2 * n);
		float sq = step(0.08, fr.x) * step(fr.x, 0.92) * step(0.08, fr.y) * step(fr.y, 0.92);
		float wh = step(0.85, hash(id * 1.3 + t));
		a = on * sq * 0.5;
		h = on * sq * (0.45 + wh * 0.6);
	} else if (mode == 6) {
		// ring (flat): circle or hexagon outline with ticks; static (spins via the node), expanding or contracting
		float k = clamp(age / max(life, 0.001), 0.0, 1.0);
		float e = 1.0 - pow(1.0 - k, 3.0);
		float rr = rmode == 1 ? mix(r0, 1.0, e) : (rmode == 2 ? mix(1.0, 0.02, k * k) : 0.9);
		float d = hexm > 0.5 ? hexd(p) / 0.8660254 : r;
		float w = rmode == 0 ? 0.05 : mix(0.12, 0.035, e);
		float ring = band(d, rr, w);
		float ang = atan(p.y, p.x);
		float ticks = rmode == 0 ? band(d, rr - 0.1, 0.06) * step(0.5, fract(ang * cell / 6.2831853)) : 0.0;
		float inner = rmode == 0 ? band(d, rr - 0.22, 0.015) : 0.0;
		float trail = rmode == 2 ? (1.0 - smoothstep(rr, rr + 0.35, d)) * step(rr, d) * 0.35 : (rmode == 1 ? smoothstep(rr - 0.3, rr, d) * step(d, rr) * 0.35 : 0.0);
		h = ring + ticks * 0.8 + inner * 0.6;
		a = trail + ring * 0.3;
		if (rmode != 0) {
			h *= (1.0 - k * 0.6);
			env = rmode == 2 ? 1.0 - smoothstep(0.85, 1.0, k) : 1.0;
		}
	} else if (mode == 7) {
		// glyph (full billboard): 0 bent arrow, 1 square, 2 u-turn arrow, in a thin frame
		float w = 0.07;
		float g = 0.0;
		if (glyph == 0) {
			g = max(seg(p, vec2(-0.55, -0.5), vec2(-0.05, 0.05), w), seg(p, vec2(-0.05, 0.05), vec2(0.5, 0.05), w));
			g = max(g, max(seg(p, vec2(0.5, 0.05), vec2(0.25, 0.3), w), seg(p, vec2(0.5, 0.05), vec2(0.25, -0.2), w)));
		} else if (glyph == 1) {
			vec2 q = abs(p);
			float sd = max(q.x, q.y);
			g = band(sd, 0.45, 0.12) + step(sd, 0.18) * 0.8;
		} else {
			g = max(seg(p, vec2(0.3, 0.5), vec2(0.3, -0.15), w), seg(p, vec2(-0.3, -0.15), vec2(-0.3, 0.35), w));
			float arc = band(length(p - vec2(0.0, -0.15)), 0.3, w * 2.0) * step(p.y, -0.15);
			g = max(g, arc);
			g = max(g, max(seg(p, vec2(-0.3, 0.45), vec2(-0.52, 0.2), w), seg(p, vec2(-0.3, 0.45), vec2(-0.08, 0.2), w)));
		}
		vec2 q = abs(p);
		float frame = band(max(q.x, q.y), 0.85, 0.04) * step(0.5, fract((p.x + p.y) * 3.0 + age * 2.0));
		float pop = smoothstep(0.0, 0.12, age);
		h = (clamp(g, 0.0, 1.0) + frame * 0.6) * pop;
		a = (1.0 - smoothstep(0.8, 1.0, max(q.x, q.y))) * 0.25 * pop;
	} else if (mode == 8) {
		// crackling energy line (flat, UV.y along the length, uses TIME so re-issued pieces line up seamlessly)
		float t = floor(TIME * 20.0);
		float y = UV.y;
		float j = (noise1(y * 9.0 + t * 1.7) - 0.5) * 0.9 + (noise1(y * 31.0 - t * 2.3) - 0.5) * 0.4;
		float x = p.x - j * 0.6;
		float ends = smoothstep(0.0, 0.04, y) * (1.0 - smoothstep(0.96, 1.0, y));
		float core = exp(-x * x * 60.0);
		float halo = exp(-x * x * 6.0);
		h = (core + halo * 0.25) * ends;
		a = halo * 0.3 * ends;
		dark = exp(-p.x * p.x * 3.0) * 0.25 * ends;
	} else if (mode == 9) {
		// AEGIS pulse wavefront (flat, +z forward): bowed band with hex fill
		float bow = p.y - 0.35 * (1.0 - p.x * p.x);
		float front = band(bow, 0.1, 0.22) * (1.0 - smoothstep(0.85, 1.0, abs(p.x)));
		float tail = smoothstep(-0.9, 0.1, bow) * step(bow, 0.1) * (1.0 - smoothstep(0.8, 1.0, abs(p.x)));
		vec2 hl = hexlines(p * vec2(cell, cell * 0.5), 0.1);
		h = front * (0.8 + hl.x * 0.4) + tail * hl.x * 0.35;
		a = tail * 0.3 + front * 0.3;
	} else {
		// hex burst (mode 10): hexagonal rings expanding from the centre (blocked-shot ripple)
		float k = clamp(age / max(life, 0.001), 0.0, 1.0);
		float d = hexd(p) / 0.8660254;
		float r1 = band(d, mix(0.1, 0.95, k), 0.08);
		float r2 = band(d, mix(0.0, 0.6, k), 0.05) * 0.6;
		vec2 hl = hexlines(p * 5.0, 0.1);
		float fill = (1.0 - smoothstep(0.0, mix(0.2, 0.95, k), d)) * hl.x * 0.5;
		h = (r1 + r2 + fill) * (1.0 - k * 0.5);
		a = h * 0.3;
	}
	vec3 hi = mix(accent.rgb, vec3(1.0), 0.35);
	float lit = clamp((a * 0.55 + h) * alpha * env, 0.0, 1.0);
	float dk = clamp(dark * alpha * env, 0.0, 1.0);
	vec3 rgb = (color.rgb * a * 0.8 + hi * h * 0.9) * alpha * env;
	// premultiplied: emitted light + a black layer that covers what is behind (dk), additive-heavy on high effects
	ALBEDO = rgb * mix(0.6, 1.0, glow) * (1.0 - dk * 0.6);
	ALPHA = clamp(lit * (1.0 - glow * 0.85) + dk, 0.0, 1.0);
}
