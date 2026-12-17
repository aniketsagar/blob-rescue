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
// Explosion ripples (BlobRenderer): xy = centre in px from the top left, z = age 0..1,
// w = 1 while running. size_px is the size of the drawn rectangle.
uniform vec4 ripples[4];
uniform vec2 size_px = vec2(416.0, 416.0);
uniform float ripple_reach = 190.0; // px travelled by the end
uniform float ripple_width = 22.0;
uniform float ripple_push = 9.0; // px the outline is bent at the start

void fragment() {
	vec2 uv = UV + wobble * vec2(sin(TIME * 1.3 + UV.y * 21.0), cos(TIME * 1.1 + UV.x * 19.0));
	float glint = 0.0;
	for (int i = 0; i < 4; i++) {
		if (ripples[i].w <= 0.0) {
			continue;
		}
		vec2 d = UV * size_px - ripples[i].xy;
		float len = max(length(d), 0.001);
		float x = (len - ripples[i].z * ripple_reach) / ripple_width;
		float band = exp(-x * x) * (1.0 - ripples[i].z);
		uv -= d / len * band * ripple_push / size_px;
		glint += band;
	}
	float m = texture(TEXTURE, uv).r;
	float inside = smoothstep(0.46, 0.54, m);
	// Deeper material (further from the edge) is a little denser.
	float depth = smoothstep(0.55, 1.0, m);
	vec4 fill = mix(body_color, deep_color, depth * 0.6);
	float rim = smoothstep(0.46, 0.5, m) * (1.0 - smoothstep(0.5, 0.5 + rim_width, m));
	vec4 c = fill;
	c.a *= inside;
	c = mix(c, rim_color, rim * 0.85);
	// A bright band where a ripple is passing, so it reads inside the blob too.
	c.rgb = mix(c.rgb, vec3(1.0), clamp(glint, 0.0, 1.0) * 0.55);
	c.a = min(c.a * (1.0 + 0.5 * glint), 1.0);
	COLOR = c;
}
