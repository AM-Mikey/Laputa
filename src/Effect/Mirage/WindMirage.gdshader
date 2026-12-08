shader_type canvas_item;
render_mode blend_disabled;

#include "res://src/Effect/EmptySky.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest, repeat_disable;

uniform bool skip_empty = false;
uniform vec2 rect_size = vec2(16.0);
uniform vec2 group_origin = vec2(0.0); //global px, top left of the group's bounds
uniform int column_count = 0;
uniform vec4 column_rects[32]; //size must match WindMirage.gd's MAX_COLUMNS
uniform float column_strengths[32];
uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform float flow_clock = 0.0;
uniform float flow_speed = 100.0;
uniform float gust_length = 80.0;
uniform float gust_contrast = 1.0;
uniform float gust_bias = 0.0;
uniform float gust_detail = 0.12;
uniform float gust_seed = 0.0;

uniform float push_px : hint_range(0.0, 12.0) = 3.5;
uniform float push_gust_min : hint_range(0.0, 1.0) = 0.45; //push in a gust gap, as a fraction of a full gust
uniform float build_px : hint_range(0.0, 64.0) = 20.0; //px from the fan face for the push to build up
uniform float far_fade_px : hint_range(0.0, 64.0) = 16.0; //px before the far end where it dies down
uniform float edge_feather_px : hint_range(0.0, 16.0) = 4.0; //px inside the group's sides where the whole effect fades out

uniform int streak_samples_max : hint_range(1, 12) = 8;
uniform float streak_px : hint_range(0.0, 16.0) = 5.0; //how far upwind the last copy is, in a full gust
uniform float streak_falloff : hint_range(0.0, 1.0) = 0.6; //how much fainter the last copy is than the first

uniform float turbulence_px : hint_range(0.0, 4.0) = 1.0;
uniform float turbulence_center : hint_range(0.0, 1.0) = 0.25; //at the middle, as a fraction of at the sides
uniform float turbulence_length : hint_range(2.0, 64.0) = 10.0; //px size of a blob along the wind
uniform float turbulence_churn : hint_range(0.0, 8.0) = 1.5; //how fast blobs change while they flow (per s)
uniform float side_fade_px : hint_range(0.0, 8.0) = 1.5; //px at the very sides where turbulence fades out

float hash11(float n) {
	return fract(sin(n * 127.1 + gust_seed * 311.7) * 43758.5453);
}

//smooth 1D value noise, 0..1
float noise1(float x, float salt) {
	float i = floor(x);
	float f = fract(x);
	float u = f * f * (3.0 - 2.0 * f);
	return mix(hash11(i + salt), hash11(i + 1.0 + salt), u);
}

//same curve as WindFanParticle.gdshader's gusts: 0..1 strength of the gust passing this point right now
float gust_at(float along_px) {
	//the air here left the fan along_px / speed s ago: the same spawn time as the particle chain passing here
	float spawn_px = flow_clock * flow_speed - along_px;
	float x = spawn_px / max(gust_length, 1.0);
	float a = noise1(x, 0.0);
	float b = noise1(x * 2.37 + 19.1, 1000.0);
	float g = mix(a, b, gust_detail);
	return clamp((g - 0.5) * gust_contrast + 0.5 + gust_bias, 0.0, 1.0);
}

vec4 sample_px(vec2 screen_uv, vec2 offset_px, vec2 screen_pixel_size, float px_scale) {
	vec4 c = texture(screen_tex, screen_uv + round(offset_px) * px_scale * screen_pixel_size);
	if (skip_empty && is_empty_sky(c.rgb)) {
		return vec4(0.0);
	}
	return vec4(c.rgb, 1.0);
}

varying float screen_px_per_world_px;

void vertex() {
	//camera zoom (resolution scale): world px -> screen px
	screen_px_per_world_px = length((CANVAS_MATRIX * MODEL_MATRIX)[0].xy);
}

void fragment() {
	vec2 dir = normalize(wind_dir);
	vec2 side = vec2(-dir.y, dir.x);
	//snapped to the world px grid so all screen px of one world px move together
	vec2 local = floor(UV * rect_size) + 0.5;
	vec2 p = group_origin + local; //global px

	//the column this pixel is in: its strength, and how far along it from its fan face
	float base = 0.0;
	float along = 0.0;
	for (int i = 0; i < column_count; i++) {
		vec4 r = column_rects[i];
		if (p.x >= r.x && p.y >= r.y && p.x < r.x + r.z && p.y < r.y + r.w) {
			float a0 = dot(r.xy, dir);
			float a1 = dot(r.xy + r.zw, dir);
			along = dot(p, dir) - min(a0, a1); //px from the fan face
			float len = abs(a1 - a0);
			float ends = smoothstep(0.0, max(build_px, 0.001), along) * smoothstep(0.0, max(far_fade_px, 0.001), len - along);
			base = column_strengths[i] * ends;
			break;
		}
	}

	float width = max(dot(rect_size, abs(side)), 1.0);
	float across = dot(local - rect_size * 0.5, side); //px from the group's middle line
	float s = clamp(abs(across) / (width * 0.5), 0.0, 1.0); //0 middle .. 1 side
	float side_dist = width * 0.5 - abs(across);
	base *= smoothstep(0.0, max(edge_feather_px, 0.001), side_dist);

	float gust = mix(push_gust_min, 1.0, gust_at(along));
	float push = push_px * gust * base;
	float streak = streak_px * gust * base;

	float flow_x = (along - flow_clock * flow_speed) / max(turbulence_length, 1.0);
	float lane = floor(across / 3.0); //neighbouring 3px lanes jitter apart
	float churn = flow_clock * turbulence_churn;
	float t1 = noise1(flow_x + churn, 300.0 + lane * 17.0);
	float t2 = noise1(flow_x * 1.9 - churn * 0.7, 700.0 + lane * 29.0);
	float jitter = (t1 * 0.65 + t2 * 0.35) * 2.0 - 1.0;
	float turb_weight = mix(turbulence_center, 1.0, s * s) * smoothstep(0.0, max(side_fade_px, 0.001), side_dist);
	float turb = turbulence_px * jitter * turb_weight * base;

	vec4 sum = vec4(0.0);
	float total = 0.0;
	int n = clamp(int(ceil(streak)) + 1, 1, max(streak_samples_max, 1));
	for (int i = 0; i < n; i++) {
		float t = n > 1 ? float(i) / float(n - 1) : 0.0;
		float w = 1.0 - streak_falloff * t;
		vec2 offset = -dir * (push + t * streak) + side * turb;
		sum += sample_px(SCREEN_UV, offset, SCREEN_PIXEL_SIZE, screen_px_per_world_px) * w;
		total += w;
	}
	//written as is (premultiplied, like the viewport's own pixels): the distorted copy, faded with the original
	//by strength so the fade in/out stays smooth. Where nothing moves the copy equals the original anyway
	vec4 original = sample_px(SCREEN_UV, vec2(0.0), SCREEN_PIXEL_SIZE, screen_px_per_world_px);
	COLOR = mix(original, sum / total, clamp(base * 4.0, 0.0, 1.0));
	if (skip_empty) {
		COLOR = keep_empty_sky(COLOR); //the water drawn later reads the sky here too
	}
}
