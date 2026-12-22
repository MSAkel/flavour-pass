shader_type canvas_item;

// The Station badge's color, wiped from old_color to new_color left to right. Every colored part of the
// badge shares progress and the badge's own x range, so the edge lines up across them. A part's own
// color (a grey) darkens it; lighten does the opposite for the text.

uniform vec4 old_color = vec4(0.78, 0.72, 0.66, 1.0);
uniform vec4 new_color = vec4(0.85, 0.35, 0.3, 1.0);
// Brightness: 1 is the plain color, below 1 a setup that isn't met, above 1 the flash when it is.
uniform float old_shade = 1.0;
uniform float new_shade = 1.0;
// How far the color is moved toward white (the badge's text).
uniform float lighten : hint_range(0.0, 1.0) = 0.0;
// 0 shows the old color, 1 the new one.
uniform float progress : hint_range(0.0, 1.0) = 1.0;
// The badge's left edge and width, in canvas units.
uniform float badge_left = 0.0;
uniform float badge_width = 250.0;

varying float canvas_x;

void vertex() {
	canvas_x = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).x;
}

void fragment() {
	bool wiped = progress >= 1.0 || canvas_x < badge_left + badge_width * progress;
	vec3 color = wiped ? new_color.rgb : old_color.rgb;
	float shade = wiped ? new_shade : old_shade;
	COLOR.rgb *= mix(color, vec3(1.0), lighten) * shade;
}
