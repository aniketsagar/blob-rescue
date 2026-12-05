shader_type canvas_item;
// Blob Rescue (SESSION-023): draws the blob's material mask (one texel per grid cell,
// sampled with linear filtering) as one smooth translucent shape. The interpolated
// material is thresholded at 0.5 (BlobField.SOLID), so damaged cells pull the outline
// in and empty cells make holes. A slow UV wobble and an inner gradient give the
// fluid look; the blob does not move physically.

uniform vec4 body_color : source_color = vec4(0.45, 0.78, 1.0, 0.34);
uniform vec4 deep_color : source_color = vec4(0.25, 0.45, 0.95, 0.5);
uniform vec4 rim_color : source_color = vec4(0.85, 0.96, 1.0, 0.9);
uniform float wobble = 0.006;
uniform float rim_width = 0.09;

void fragment() {
	vec2 uv = UV + wobble * vec2(sin(TIME * 1.3 + UV.y * 21.0), cos(TIME * 1.1 + UV.x * 19.0));
	float m = texture(TEXTURE, uv).r;
	float inside = smoothstep(0.46, 0.54, m);
	// Deeper material (further from the edge) is a little denser.
	float depth = smoothstep(0.55, 1.0, m);
	vec4 fill = mix(body_color, deep_color, depth * 0.6);
	float rim = smoothstep(0.46, 0.5, m) * (1.0 - smoothstep(0.5, 0.5 + rim_width, m));
	vec4 c = fill;
	c.a *= inside;
	c = mix(c, rim_color, rim * 0.85);
	COLOR = c;
}
