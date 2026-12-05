shader_type canvas_item;
// Recolours parts of a character (skin, hair, outfit...) for the avatar
// creator. Each part is found by colour (hue, saturation, brightness) and
// by height inside the frame; the first part that matches a pixel wins.
// The shading stays: only hue is replaced, saturation and brightness scaled.
// See AvatarLook and data/avatars/colours.json.

const int PARTS = 8;
// Per part: hue from/to (degrees), saturation from/to, brightness from/to,
// height in the frame from/to (0 = top).
uniform vec4 lo[PARTS];
uniform vec4 hi[PARTS];
// Per part: new hue (-1 = keep), saturation x, saturation +, brightness x.
uniform vec4 change[PARTS];
// Per part: the part's own hue, so hue differences inside it are kept.
uniform float base_hue[PARTS];
uniform int count = 0;
// Frames stacked vertically in the texture (4 for a walk sheet, 1 for a portrait).
uniform float rows = 4.0;

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

void fragment() {
	vec4 c = COLOR;  // the texture times the modulate colour
	vec3 hsv = rgb2hsv(c.rgb);
	float hue = hsv.x * 360.0;
	float y = fract(UV.y * rows);
	for (int i = 0; i < PARTS; i++) {
		if (i >= count) {
			break;
		}
		bool in_hue = lo[i].x <= hi[i].x ? (hue >= lo[i].x && hue <= hi[i].x) : (hue >= lo[i].x || hue <= hi[i].x);
		if (in_hue && hsv.y >= lo[i].y && hsv.y <= hi[i].y && hsv.z >= lo[i].z && hsv.z <= hi[i].z && y >= lo[i].w && y <= hi[i].w) {
			vec4 k = change[i];
			if (k.x >= 0.0) {
				float offset = clamp(mod(hue - base_hue[i] + 540.0, 360.0) - 180.0, -20.0, 20.0);
				hsv.x = fract((k.x + offset) / 360.0 + 1.0);
			}
			hsv.y = clamp(hsv.y * k.y + k.z, 0.0, 1.0);
			hsv.z = clamp(hsv.z * k.w, 0.0, 1.0);
			c.rgb = hsv2rgb(hsv);
			break;
		}
	}
	COLOR = c;
}
