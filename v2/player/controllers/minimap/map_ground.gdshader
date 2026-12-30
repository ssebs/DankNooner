shader_type canvas_item;
// Colours MapBaker's texture (red land, green buildings, blue road). Only the roads glow, outwards,
// so there's dark space inside and between them.

uniform vec3 water_color : source_color;
uniform vec3 land_color : source_color;
uniform vec3 building_color : source_color;
uniform vec3 road_color : source_color;
uniform vec3 edge_color : source_color;
uniform vec2 size_metres = vec2(1.0);
uniform float line_radius = 3.0;
uniform float glow_radius = 12.0;
uniform float glow_strength = 0.9;

const int TAPS = 12;

// Average road around a point: 0.5 on its edge, 0 or 1 once `radius` away from it.
float road_around(sampler2D map, vec2 uv, float radius, float lod) {
	float sum = 0.0;
	for (int i = 0; i < TAPS; i++) {
		float angle = TAU * float(i) / float(TAPS);
		vec2 dir = vec2(cos(angle), sin(angle)) * radius / size_metres;
		sum += textureLod(map, uv + dir, lod).b + textureLod(map, uv + dir * 0.5, lod).b;
	}
	return sum / float(TAPS * 2);
}

void fragment() {
	vec3 map = smoothstep(0.3, 0.7, textureLod(TEXTURE, UV, 0.0).rgb);
	vec3 surface = mix(water_color, land_color, map.r);
	surface = mix(surface, building_color, map.g);
	surface = mix(surface, road_color, map.b);
	float edge = road_around(TEXTURE, UV, line_radius, 1.5);
	float line = smoothstep(0.7, 0.97, 4.0 * edge * (1.0 - edge));
	float glow = smoothstep(0.0, 1.0, road_around(TEXTURE, UV, glow_radius, 3.0));
	glow *= glow_strength * (1.0 - map.b);
	COLOR = vec4(mix(surface, edge_color, max(line, glow)), 1.0);
}
