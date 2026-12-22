shader_type canvas_item;

// Draws the card art with smooth edges at any tilt. The art is about three times larger than it is
// drawn, and its border runs up to the edge of the image, so a tilted card showed stair steps on the
// inner and outer border lines. Each screen pixel averages GRID x GRID points of the art, and points
// outside the image count as clear.

// Size of the Background rect, in pixels.
uniform vec2 rect_size = vec2(214.0, 317.0);

// Extra room around the art, in pixels, so the outer edge can fade over a full screen pixel.
const float PAD = 3.0;
const int GRID = 4;

varying vec4 tint;

void vertex() {
	vec2 outward = sign(UV - 0.5) * PAD;
	VERTEX += outward;
	UV += outward / rect_size;
	tint = COLOR;
}

void fragment() {
	vec2 step_x = dFdx(UV);
	vec2 step_y = dFdy(UV);
	vec4 sum = vec4(0.0);
	for (int x = 0; x < GRID; x++) {
		for (int y = 0; y < GRID; y++) {
			vec2 spot = (vec2(float(x), float(y)) + 0.5) / float(GRID) - 0.5;
			vec2 uv = UV + step_x * spot.x + step_y * spot.y;
			vec2 inside = step(vec2(0.0), uv) * step(uv, vec2(1.0));
			vec4 texel = textureLod(TEXTURE, uv, 0.0);
			texel.a *= inside.x * inside.y;
			sum += vec4(texel.rgb * texel.a, texel.a);
		}
	}
	COLOR = vec4(sum.rgb / max(sum.a, 0.0001), sum.a / float(GRID * GRID)) * tint;
}
