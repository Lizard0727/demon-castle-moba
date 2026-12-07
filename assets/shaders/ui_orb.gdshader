shader_type canvas_item;
// Liquid-filled gauge orb (health / sanity). fill 0..1, col = liquid colour.
uniform vec4 col : source_color = vec4(0.8, 0.1, 0.15, 1.0);
uniform float fill = 1.0;
uniform float t = 0.0;
uniform float alarm = 0.0;   // 0..1 pulsing warning (low value)

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float aa = fwidth(r) * 1.5;
	float inside = smoothstep(1.0, 1.0 - aa * 2.0, r);
	// glass background
	vec3 c = mix(vec3(0.03, 0.02, 0.05), vec3(0.09, 0.07, 0.13), smoothstep(-1.0, 1.0, -p.y));
	// liquid
	float surface = 1.0 - 2.0 * fill;
	float wave = sin(p.x * 5.0 + t * 2.2) * 0.035 + sin(p.x * 9.0 - t * 1.4) * 0.018;
	float in_liquid = smoothstep(surface + wave - aa, surface + wave + aa, p.y) * step(0.001, fill);
	float depth = clamp((p.y - surface) * 0.7, 0.0, 1.0);
	vec3 liq = col.rgb * mix(1.35, 0.5, depth);
	liq += 0.07 * sin(p.x * 7.0 + p.y * 5.0 + t * 1.3);
	liq += col.rgb * alarm * (0.4 + 0.4 * sin(t * 9.0));
	float edge = smoothstep(0.05, 0.0, abs(p.y - (surface + wave)));
	liq += vec3(0.5) * edge * 0.6;
	c = mix(c, liq, in_liquid);
	// glass specular
	float spec = smoothstep(0.45, 0.0, length((p - vec2(-0.35, -0.5)) * vec2(1.0, 1.7)));
	c += vec3(1.0) * spec * 0.22;
	// rim
	float rim = smoothstep(0.86, 0.93, r) * (1.0 - smoothstep(0.97, 1.0, r));
	vec3 gold = vec3(0.82, 0.64, 0.3) * (0.7 + 0.5 * (1.0 - UV.y));
	c = mix(c, gold, rim);
	c *= 1.0 - 0.35 * smoothstep(0.6, 0.95, r) * (1.0 - rim);
	COLOR = vec4(c, inside);
}
