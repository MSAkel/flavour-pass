shader_type canvas_item;
render_mode blend_mul, unshaded;

// Night tint: the whole screen behind the HUD is multiplied by one blue, like moonlight. Whites turn
// periwinkle, warm colours darken and blues stay bright. Even across the screen, no vignette.
// The ShadowLift child then adds a little navy, so blacks turn navy: white ends at night_color + lift.

uniform vec4 night_color : source_color = vec4(0.53, 0.66, 0.77, 1.0);
// 0 is day (no tint), 1 is full night. night_vignette.gd fades it; multiply blending ignores alpha.
uniform float strength : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	COLOR = vec4(mix(vec3(1.0), night_color.rgb, strength), 1.0);
}
