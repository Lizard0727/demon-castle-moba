shader_type spatial;
render_mode unshaded, cull_disabled, depth_prepass_alpha;
// Billboarded painted character with procedural per-character animation.
// The quad stands on the ground (origin at the feet). Profile uniforms come from
// assets/data/unit_models.json ("anim"); state uniforms are driven by Unit each frame.

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 size = vec2(1.0, 2.0);   // world width/height of the quad

// state (driven by code)
uniform vec4 tint : source_color = vec4(1.0);
uniform float whiten = 0.0;     // hit flash 0..1
uniform float t = 0.0;
uniform float moving = 0.0;     // 0..1
uniform float walk_phase = 0.0;
uniform float face = 0.0;       // -1..1 screen-space movement direction
uniform float atk = 0.0;        // attack curve 0..1..0
uniform float atk_dir = 1.0;    // screen-space direction of the target
uniform float cast = 0.0;       // cast curve 0..1..0
uniform float hit = 0.0;        // 0..1 just got hit
uniform float dead_fade = 0.0;

// profile (per character)
uniform float bob = 0.1;
uniform float sway = 0.02;
uniform float sway_speed = 2.0;
uniform float wave = 0.0;
uniform float wave_speed = 3.0;
uniform float breath = 0.015;
uniform float float_amp = 0.0;
uniform float lean_move = 0.1;
uniform float atk_lunge = 0.2;
uniform float atk_lean = 0.3;
uniform float atk_squash = 0.06;
uniform float cast_rise = 0.08;
uniform float pulse = 0.0;

varying float v_h;

void vertex() {
	float h = clamp(1.0 - UV.y, 0.0, 1.0);   // 0 at the feet, 1 at the head
	v_h = h;
	vec3 v = VERTEX;
	float H = size.y;
	float walk = abs(sin(walk_phase)) * moving;
	float sy = 1.0 + breath * sin(t * 2.2) - atk * atk_squash - hit * 0.1 + cast * 0.06 - walk * 0.03;
	v.y *= sy;
	v.x *= 1.0 - (sy - 1.0) * 0.6;
	float ox = 0.0;
	ox += sway * H * h * h * sin(t * sway_speed + 1.3 * sin(walk_phase) * moving);
	ox += lean_move * H * h * h * face * moving;
	ox += atk_lunge * H * atk_dir * atk * (0.3 + 0.7 * h);
	ox += atk_lean * H * h * h * atk_dir * atk;
	ox += wave * H * sin(t * wave_speed + UV.y * 7.0) * (0.25 + 0.75 * (1.0 - h)) * (0.4 + 0.6 * h);
	ox -= hit * 0.12 * atk_dir * h;
	float oy = float_amp * sin(t * 1.7) + bob * H * walk * 0.5 + cast_rise * H * cast;
	v.x += ox;
	v.y += oy;
	VERTEX = v;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec4 c = texture(tex, UV);
	float lum = dot(c.rgb, vec3(0.3, 0.59, 0.11));
	float glow = pulse * (0.5 + 0.5 * sin(t * 3.1)) * lum * lum * 1.6 + cast * 0.5 * lum;
	vec3 col = c.rgb * (1.0 + glow) * tint.rgb;
	col = mix(col, vec3(1.0), whiten);
	ALBEDO = col;
	ALPHA = c.a * tint.a * (1.0 - dead_fade);
	ALPHA_SCISSOR_THRESHOLD = 0.08;
}
