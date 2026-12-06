shader_type canvas_item;
// Moving water in a picture (fountain, waterfall, foam round rocks): only
// watery pixels (blue or white-blue) ripple sideways a little and get bright
// bands running down them, so the water seems to flow. Other pixels stay.

uniform float speed = 1.0;
uniform float ripple = 0.004;   // sideways wobble, in UV
uniform float shine = 0.18;     // how bright the moving bands get

bool watery(vec3 c) {
	return c.b > 0.45 && c.b > c.r + 0.12 && c.b >= c.g - 0.05;
}

// A random number in 0..1 for each point, without sin() (see terrain.gdshader).
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	if (c.a > 0.05 && watery(c.rgb)) {
		float t = TIME * speed;
		vec2 uv = UV + vec2(sin(UV.y * 70.0 + t * 5.0) * ripple, 0.0);
		vec4 w = texture(TEXTURE, uv);
		if (w.a > 0.05 && watery(w.rgb)) {
			c.rgb = w.rgb;
		}
		float band = pow(max(0.0, sin(UV.y * 55.0 - t * 7.0 + sin(UV.x * 18.0) * 2.0)), 6.0);
		float sparkle = step(0.985, hash(floor(UV * 90.0) + floor(t * 3.0)));
		c.rgb = min(c.rgb + vec3(0.85, 0.95, 1.0) * (band * shine + sparkle * 0.25), vec3(1.0));
	}
	COLOR = c * COLOR;
}
