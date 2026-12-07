shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled;
// Gothic health bar drawn entirely in the shader: chamfered frame, segment ticks,
// lagging damage trail, shield strip and (for heroes) a thin sanity strip underneath.

uniform vec4 team_col : source_color = vec4(0.3, 0.8, 0.4, 1.0);
uniform float hp = 1.0;
uniform float trail = 1.0;
uniform float shield = 0.0;     // shield as fraction of max hp
uniform float sanity = 1.0;
uniform float hero = 0.0;       // 1 = hero bar (gold frame + sanity strip)
uniform float seg = 0.0;        // number of tick segments, 0 = none
uniform float aspect = 6.0;     // bar width / bar height
uniform float t = 0.0;
uniform float low_sanity = 0.0;

float chamfer_sd(vec2 p, vec2 size, float c) {
	vec2 q = p - size * 0.5;
	float d = max(abs(q.x) - size.x * 0.5, abs(q.y) - size.y * 0.5);
	float dc = (abs(q.x) + abs(q.y) - (size.x * 0.5 + size.y * 0.5 - c)) * 0.7071;
	return max(d, dc);
}

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 p = vec2(UV.x * aspect, UV.y);          // bar height (total) = 1.0
	float mh = hero > 0.5 ? 0.68 : 1.0;           // main bar height
	float b = 0.11 * mh;                          // border thickness
	float aa = fwidth(UV.y) * 1.0;
	vec3 col = vec3(0.0);
	float alpha = 0.0;

	float outer = chamfer_sd(p, vec2(aspect, mh), mh * 0.35);
	float inner = chamfer_sd(p - vec2(b), vec2(aspect - 2.0 * b, mh - 2.0 * b), mh * 0.35 - b * 0.4);
	float a_out = smoothstep(aa, -aa, outer);
	float a_in = smoothstep(aa, -aa, inner);

	vec3 frame_col = hero > 0.5 ? mix(vec3(0.86, 0.68, 0.34), team_col.rgb, 0.25) : team_col.rgb * 0.7 + vec3(0.12);
	// frame
	col = frame_col * (0.8 + 0.4 * (1.0 - UV.y));
	alpha = a_out;
	// inner background
	vec3 bg = vec3(0.05, 0.04, 0.07);
	col = mix(col, bg, a_in);

	// fill
	float fx = (p.x - b) / (aspect - 2.0 * b);
	float fy = (p.y - b) / (mh - 2.0 * b);
	vec3 fill = team_col.rgb * mix(1.35, 0.55, clamp(fy, 0.0, 1.0));
	fill += 0.12 * smoothstep(0.35, 0.0, fy);          // top highlight
	fill += 0.08 * sin(fx * 18.0 - t * 2.0) * smoothstep(0.7, 0.0, fy);
	float in_hp = step(fx, hp) * a_in;
	float in_trail = step(hp, fx) * step(fx, trail) * a_in;
	col = mix(col, vec3(0.95, 0.85, 0.55), in_trail * 0.85);
	col = mix(col, fill, in_hp);
	// shield strip
	float sh = step(fx, min(shield, 1.0)) * step(fy, 0.28) * a_in * step(0.001, shield);
	col = mix(col, vec3(0.6, 0.9, 1.0), sh * 0.9);
	// segment ticks
	if (seg > 0.5) {
		float f = fract(fx * seg);
		float tick = (1.0 - smoothstep(0.0, 0.018 * seg * 0.6, min(f, 1.0 - f))) * step(0.02, fx) * step(fx, 0.98);
		col = mix(col, vec3(0.04, 0.03, 0.05), tick * 0.85 * a_in);
	}

	// hero sanity strip
	if (hero > 0.5) {
		vec2 sp = vec2(p.x, p.y - 0.78);
		float s_out = chamfer_sd(sp, vec2(aspect, 0.2), 0.08);
		float a_s = smoothstep(aa, -aa, s_out);
		float s_in = smoothstep(aa, -aa, chamfer_sd(sp - vec2(0.03), vec2(aspect - 0.06, 0.14), 0.04));
		vec3 pcol = vec3(0.55, 0.3, 0.9);
		pcol = mix(pcol, vec3(0.95, 0.25, 0.7), low_sanity * (0.5 + 0.5 * sin(t * 8.0)));
		float sfx = (sp.x - 0.03) / (aspect - 0.06);
		vec3 scol = mix(vec3(0.04, 0.03, 0.08), pcol, step(sfx, sanity) * s_in);
		scol = mix(frame_col * 0.55, scol, s_in);
		col = mix(col, scol, a_s);
		alpha = max(alpha, a_s);
	}
	ALBEDO = col;
	ALPHA = alpha;
}
