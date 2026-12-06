shader_type canvas_item;
// Ground of a map, drawn from a grid of ground types (see terrain.gd).
// Each pixel looks at the 4 nearest cells; a ground type shows where it
// covers more than half of them, so edges are rounded, and a little noise
// makes them wavy. Order (bottom to top): water, sand, grass, forest, dirt,
// paving, rock; bridges and piers sit over the water.

// Smoothed masks, one channel per ground type (see terrain.gd CHANNELS).
uniform sampler2D mask_0 : filter_linear, repeat_disable;
uniform sampler2D mask_1 : filter_linear, repeat_disable;
uniform sampler2D mask_2 : filter_linear, repeat_disable;
uniform vec2 map_size = vec2(2400.0, 1600.0);
uniform sampler2D grass_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D dirt_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D paving_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D sand_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D rock_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D water_tex : repeat_enable, filter_linear_mipmap;
// Season look (same as season_look.gdshader).
uniform vec3 tint = vec3(1.0);
uniform float amount = 0.0;

// How many world units one copy of each texture covers.
const float GRASS_SPAN = 128.0;
const float DIRT_SPAN = 112.0;
const float PAVING_SPAN = 96.0;
const float SAND_SPAN = 160.0;
const float ROCK_SPAN = 112.0;
const float WATER_SPAN = 56.0;
// How far apart the blur taps are, in world units.
const float BLUR = 9.0;
// Cliff face height below the edge of rock, in world units.
const float FACE = 28.0;

varying vec2 world;

void vertex() {
	world = VERTEX;
}

// A random number in 0..1 for each point. No sin(): the usual
// fract(sin(x) * 43758) hash breaks on GPUs whose sin() is inexact for large
// x (Apple, and Direct3D under ANGLE in browsers on Windows). It then returns
// nearly the same high value everywhere, a glint lights every water pixel,
// and the water turns white (GitHub #24, #28).
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

struct Mix { vec4 a; vec4 b; vec4 c; };

// A soft blur (3 x 3 taps, 1-2-1 weights) so edges curve instead of
// following the cell grid.
Mix sample_at(vec2 p) {
	Mix m;
	m.a = vec4(0.0);
	m.b = vec4(0.0);
	m.c = vec4(0.0);
	for (int i = -1; i <= 1; i++) {
		for (int j = -1; j <= 1; j++) {
			float wt = (2.0 - abs(float(i))) * (2.0 - abs(float(j))) / 16.0;
			vec2 uv = (p + vec2(float(i), float(j)) * BLUR) / map_size;
			m.a += texture(mask_0, uv) * wt;
			m.b += texture(mask_1, uv) * wt;
			m.c += texture(mask_2, uv) * wt;
		}
	}
	return m;
}

// Deep water, blurred much more widely, so the deep sea fades in gradually.
float deep_wide(vec2 p) {
	float total = 0.0;
	for (int i = -2; i <= 2; i++) {
		for (int j = -2; j <= 2; j++) {
			total += texture(mask_0, (p + vec2(float(i), float(j)) * 14.0) / map_size).g;
		}
	}
	return total / 25.0;
}

float rock_at(vec2 p) {
	return texture(mask_1, p / map_size).a;
}

vec2 wobble(vec2 p) {
	return p + (vec2(noise(p * 0.09), noise(p * 0.09 + 31.7)) - 0.5) * 9.0;
}

vec3 tex(sampler2D t, vec2 p, float span) {
	return texture(t, p / span).rgb;
}

void fragment() {
	vec2 p = world;
	vec2 pn = wobble(p);
	Mix k = sample_at(pn);
	float deep = k.a.g;
	float bridge = k.c.r;
	float pier = k.c.g;
	float water = clamp(k.a.r + deep + bridge + pier, 0.0, 1.0);
	float sand = k.a.b;
	float thicket = k.b.r;
	float forest = clamp(k.a.a + thicket, 0.0, 1.0);
	float dirt = k.b.g;
	float paving = k.b.b;
	float rock = k.b.a;
	float land = 1.0 - water;

	// Water: two drifting copies of the texture; lighter in the shallows.
	vec2 drift = vec2(TIME * 7.0, TIME * 4.0);
	vec3 col = mix(tex(water_tex, p + drift, WATER_SPAN), tex(water_tex, p * 0.83 - drift * 0.7, WATER_SPAN), 0.5);
	float deepness = smoothstep(0.05, 0.95, deep_wide(p + (vec2(noise(p * 0.03), noise(p * 0.03 + 7.0)) - 0.5) * 40.0));
	col = mix(col * vec3(1.05, 1.18, 1.12) + vec3(0.02, 0.07, 0.06), col * 0.72, deepness);
	// Glints that come and go on the surface.
	float glint = step(0.993, hash(floor(p / 3.0) + floor(TIME * 2.0 + hash(floor(p / 3.0)) * 4.0)));
	col += vec3(0.5, 0.6, 0.65) * glint * (1.0 - deepness * 0.6);
	// Foam along the shore.
	float shore = smoothstep(0.22, 0.42, land) * (1.0 - smoothstep(0.42, 0.5, land));
	float wave = 0.65 + 0.35 * sin(TIME * 2.0 + noise(p * 0.15) * 6.0);
	col = mix(col, vec3(0.93, 0.97, 1.0), shore * wave * 0.85);

	// Land: sand, then grass over it, then forest floor.
	float on_land = smoothstep(0.47, 0.53, land);
	vec3 ground = tex(sand_tex, p, SAND_SPAN);
	ground = mix(ground, ground * 0.86, smoothstep(0.5, 0.6, land) * (1.0 - smoothstep(0.6, 0.75, land)));  // wet sand
	float green = land - sand;
	vec3 grass = tex(grass_tex, p, GRASS_SPAN);
	float on_green = smoothstep(0.47, 0.53, green);
	ground = mix(ground, grass, on_green);
	ground = mix(ground, grass * vec3(0.62, 0.78, 0.6), smoothstep(0.35, 0.65, forest));
	ground = mix(ground, grass * vec3(0.42, 0.58, 0.42), smoothstep(0.35, 0.65, thicket));
	// Grass edge over sand or water: a darker lip.
	float lip = on_green * (1.0 - smoothstep(0.53, 0.62, green)) * (1.0 - smoothstep(0.4, 0.6, sand) * 0.6);
	ground *= 1.0 - 0.28 * lip;

	// Dirt paths and stone paving, each with a dark outline.
	float on_dirt = smoothstep(0.48, 0.52, dirt);
	ground = mix(ground, tex(dirt_tex, p, DIRT_SPAN), on_dirt);
	ground *= 1.0 - 0.25 * on_dirt * (1.0 - smoothstep(0.52, 0.6, dirt));
	float on_paving = smoothstep(0.48, 0.52, paving);
	ground = mix(ground, tex(paving_tex, p, PAVING_SPAN), on_paving);
	ground *= 1.0 - 0.35 * on_paving * (1.0 - smoothstep(0.52, 0.58, paving));

	// Rock: a plateau, with a cliff face along its southern edge.
	float on_rock = smoothstep(0.48, 0.52, rock);
	if (on_rock > 0.0) {
		vec3 top = tex(rock_tex, p, ROCK_SPAN) * 1.06;
		float below = FACE;
		for (float d = 4.0; d <= FACE; d += 4.0) {
			if (rock_at(wobble(p + vec2(0.0, d))) < 0.5) {
				below = d;
				break;
			}
		}
		vec3 rocky = top;
		if (below < FACE) {
			vec3 face = texture(rock_tex, vec2(p.x / ROCK_SPAN, p.y / (ROCK_SPAN * 0.45))).rgb;
			float shade = mix(0.5, 0.82, below / FACE);
			rocky = face * shade;
			rocky *= 1.0 - 0.45 * (1.0 - smoothstep(0.0, 4.0, below));  // dark foot
		}
		// Dark rim where the plateau starts.
		rocky *= 1.0 - 0.3 * (1.0 - smoothstep(0.52, 0.6, rock));
		ground = mix(ground, rocky, on_rock);
	}
	col = mix(col, ground, on_land);

	// Bridges and piers are drawn by their own pictures; under them is water.

	// Season look on green pixels.
	float g = smoothstep(0.02, 0.12, col.g - max(col.r, col.b));
	float brightness = dot(col, vec3(0.3, 0.59, 0.11));
	col = mix(col, clamp(brightness * tint, 0.0, 1.0), amount * g);
	COLOR = vec4(col, 1.0);
}
