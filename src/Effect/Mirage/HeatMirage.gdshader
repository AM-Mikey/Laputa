shader_type canvas_item;
render_mode blend_premul_alpha;

#include "res://src/Effect/EmptySky.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest, repeat_disable;

uniform bool skip_empty = false; //World rect: pixels still marked as empty sky (EmptySky.gdshaderinc)
uniform float strength : hint_range(0.0, 1.0) = 1.0;
uniform vec2 rect_size = vec2(16.0);
uniform float edge_fade : hint_range(0.0, 16.0) = 4.0;

uniform float rise_px : hint_range(0.0, 16.0) = 3.0; //how far up pixels get smeared
uniform int rise_samples : hint_range(1, 8) = 4; //copies blended along the smear
uniform float rise_flicker : hint_range(0.0, 1.0) = 0.4; //how much the smear length wavers across the column

uniform float shimmer_px : hint_range(0.0, 4.0) = 1.0; //sideways wiggle
uniform float shimmer_wavelength : hint_range(2.0, 64.0) = 12.0; //px between wiggles, vertically
uniform float shimmer_rise_speed : hint_range(0.0, 64.0) = 10.0; //px/s the wiggles drift upwards

varying vec2 world_pos;
varying float screen_px_per_world_px;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	//camera zoom (resolution scale): world px -> screen px
	screen_px_per_world_px = length((CANVAS_MATRIX * MODEL_MATRIX)[0].xy);
}

vec4 sample_world_offset(vec2 screen_uv, vec2 offset_px, vec2 screen_pixel_size) {
	vec4 c = texture(screen_tex, screen_uv + round(offset_px) * screen_px_per_world_px * screen_pixel_size);
	if (skip_empty && is_empty_sky(c.rgb)) {
		return vec4(0.0);
	}
	return vec4(c.rgb, 1.0);
}

void fragment() {
	vec2 local = UV * rect_size;
	vec2 edge = min(local, rect_size - local);
	float f = strength * smoothstep(0.0, max(edge_fade, 0.001), edge.x) * smoothstep(0.0, max(edge_fade, 0.001), edge.y);

	//snap to the world px grid
	vec2 p = floor(world_pos);
	float phase = (p.y + TIME * shimmer_rise_speed) / shimmer_wavelength * TAU;
	float shimmer = sin(phase + p.x * 0.35) * 0.7 + sin(phase * 1.7 - p.x * 0.6 + 1.3) * 0.3;
	float shift_x = shimmer * shimmer_px * f;

	float rise = rise_px * f * (1.0 - rise_flicker * (0.5 + 0.5 * sin(p.x * 0.8 + TIME * 3.1)));

	vec4 sum = vec4(0.0);
	float total = 0.0;
	int n = max(rise_samples, 1);
	for (int i = 0; i < n; i++) {
		float t = n > 1 ? float(i) / float(n - 1) : 0.0;
		float w = 1.0 - 0.6 * t;
		sum += sample_world_offset(SCREEN_UV, vec2(shift_x, t * rise), SCREEN_PIXEL_SIZE) * w;
		total += w;
	}
	COLOR = (sum / total) * f;
}
