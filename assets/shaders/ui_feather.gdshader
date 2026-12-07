shader_type canvas_item;
// Fades the edges of a texture (concept art) into the background.
uniform float edge_x = 0.28;
uniform float edge_top = 0.12;
uniform float edge_bottom = 0.35;

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float m = smoothstep(0.0, edge_x, UV.x) * smoothstep(0.0, edge_x, 1.0 - UV.x);
	m *= smoothstep(0.0, edge_top, UV.y) * smoothstep(0.0, edge_bottom, 1.0 - UV.y);
	COLOR = vec4(c.rgb, c.a * m) * COLOR;
}
