shader_type canvas_item;
render_mode blend_mix, unshaded;

// Inner golden glow for upgraded cards: brightest at the card's edge, fading toward the middle,
// with a slow pulse. Drawn over a ColorRect that covers the card frame.
uniform vec4 glow_color : source_color = vec4(1.0, 0.82, 0.25, 1.0);
uniform float corner_radius : hint_range(0.0, 0.5) = 0.14;
uniform float glow_width : hint_range(0.02, 0.5) = 0.2;
uniform float intensity : hint_range(0.0, 2.0) = 0.9;
uniform float pulse_amount : hint_range(0.0, 1.0) = 0.25;
uniform float pulse_speed = 2.0;

void fragment() {
	vec2 p = UV - vec2(0.5);
	vec2 q = abs(p) - vec2(0.5 - corner_radius);
	float dist_out = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner_radius;
	float depth = -dist_out;
	float glow = 1.0 - smoothstep(0.0, glow_width, depth);
	glow *= glow;
	float pulse = 1.0 - pulse_amount * (0.5 + 0.5 * sin(TIME * pulse_speed));
	float inside = step(0.0, depth);
	COLOR = vec4(glow_color.rgb, glow * intensity * pulse * inside);
}
