shader_type canvas_item;

// Night tint: a dark blue veil that is strongest at the screen's edges and corners and fades to clear
// toward the middle, so the board stays readable.

uniform vec4 night_color : source_color = vec4(0.03, 0.05, 0.16, 1.0);
// Alpha at the screen's edge (the corners go a little darker).
uniform float edge_alpha : hint_range(0.0, 1.0) = 0.6;
// Alpha over the middle of the screen (a faint overall dusk).
uniform float center_alpha : hint_range(0.0, 1.0) = 0.06;
// Where the veil starts and where it reaches edge_alpha: 0 is the centre, 1 the middle of an edge.
uniform float inner_radius : hint_range(0.0, 1.5) = 0.55;
uniform float outer_radius : hint_range(0.0, 1.5) = 1.0;
// Shape of the falloff: 2 is an ellipse, higher follows the screen's rectangle more closely.
uniform float squareness : hint_range(2.0, 12.0) = 4.0;

void fragment() {
	vec2 p = abs((UV - vec2(0.5)) * 2.0);
	float d = pow(pow(p.x, squareness) + pow(p.y, squareness), 1.0 / squareness);
	float veil = smoothstep(inner_radius, outer_radius, d);
	COLOR = vec4(night_color.rgb, mix(center_alpha, edge_alpha, veil));
}
