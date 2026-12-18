// Shared body of fxk_particle_add / fxk_particle_mix (src/gameplay/fx_kit.gd).
// Textured CPUParticles3D quads: atlas frame per particle (INSTANCE_CUSTOM.z = anim offset),
// rotation (INSTANCE_CUSTOM.x), and noise erosion over the particle's life (INSTANCE_CUSTOM.y = phase),
// so shapes break up at the edges instead of fading out as flat discs.
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform int hframes = 1;
uniform int vframes = 1;
uniform int mode = 0;            // 0 camera-facing, 1 stretched along velocity, 2 lying on the ground
uniform float erode = 0.6;       // 0 = plain fade, 1 = eaten away completely by the end of life
uniform float soft = 0.18;
uniform float intensity = 1.0;
uniform float stretch = 1.0;     // mode 1: extra length along the velocity

varying float v_phase;
varying vec2 v_nofs;

void vertex() {
	v_phase = INSTANCE_CUSTOM.y;
	float total = float(hframes * vframes);
	float frame = mod(floor(INSTANCE_CUSTOM.z * total), total);
	v_nofs = vec2(fract(INSTANCE_CUSTOM.z * 7.31), fract(INSTANCE_CUSTOM.z * 3.17));
	UV = UV / vec2(float(hframes), float(vframes));
	UV += vec2(mod(frame, float(hframes)) / float(hframes), floor((frame + 0.5) / float(hframes)) / float(vframes));
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float a = INSTANCE_CUSTOM.x;
	mat4 rot = mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	if (mode == 0) {
		mat4 w = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
		MODELVIEW_MATRIX = VIEW_MATRIX * w * rot * mat4(vec4(sx, 0.0, 0.0, 0.0), vec4(0.0, sx, 0.0, 0.0), vec4(0.0, 0.0, sx, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	} else if (mode == 1) {
		vec3 axis = normalize(MODEL_MATRIX[1].xyz);
		vec3 to_cam = normalize(INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz);
		vec3 side = cross(axis, to_cam);
		side = length(side) < 0.001 ? normalize(INV_VIEW_MATRIX[0].xyz) : normalize(side);
		vec3 fwd = cross(side, axis);
		mat4 w = mat4(vec4(side * sx, 0.0), vec4(axis * sx * stretch * 2.5, 0.0), vec4(fwd, 0.0), MODEL_MATRIX[3]);
		MODELVIEW_MATRIX = VIEW_MATRIX * w;
	} else {
		mat4 w = mat4(vec4(cos(a) * sx, 0.0, sin(a) * sx, 0.0), vec4(-sin(a) * sx, 0.0, cos(a) * sx, 0.0), vec4(0.0, 1.0, 0.0, 0.0), MODEL_MATRIX[3]);
		MODELVIEW_MATRIX = VIEW_MATRIX * w;
	}
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec4 t = texture(tex, UV);
	float n = texture(noise_tex, UV * 1.7 + v_nofs).r;
	float thr = pow(v_phase, 1.4) * erode;
	float e = mix(t.a, n, 0.55);
	float a = t.a * smoothstep(thr, thr + soft, e);
	ALBEDO = COLOR.rgb * t.rgb * intensity;
	ALPHA = clamp(a * COLOR.a, 0.0, 1.0);
}
