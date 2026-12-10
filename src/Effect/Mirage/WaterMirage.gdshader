shader_type canvas_item;
render_mode blend_disabled;

#include "res://src/Effect/EmptySky.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest, repeat_disable;

//set by PhysWater.gd
uniform bool skip_empty = false;
uniform bool apply_tint = false;
uniform vec4 tint : source_color = vec4(0.0, 0.65, 0.83, 0.3);

uniform float calm_wobble_px : hint_range(0.0, 4.0) = 1.0;
uniform float active_wobble_px : hint_range(0.0, 8.0) = 2.0; //extra sway under an active surface
uniform float active_depth_px : hint_range(1.0, 128.0) = 24.0; //how deep the extra sway reaches (fades with depth)
uniform float wavelength_px : hint_range(4.0, 128.0) = 28.0; //px between wobble crests, vertically
uniform float wave_period : hint_range(0.1, 8.0) = 1.6; //s for a crest to move one wavelength down

uniform float pinch_px : hint_range(0.0, 8.0) = 2.0;
uniform float pinch_active_px : hint_range(0.0, 8.0) = 1.0; //extra pinch under an active surface
uniform float pinch_depth_px : hint_range(1.0, 32.0) = 8.0; //px below the surface where the pinch has eased out

//per vertex from PhysWater: COLOR.r = surface activity (0 still .. 1 splashing), UV.y = px below the surface
varying float activity;
varying float depth;
varying vec2 world_pos;
varying float screen_px_per_world_px;

void vertex() {
	activity = COLOR.r;
	depth = UV.y;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	screen_px_per_world_px = length((CANVAS_MATRIX * MODEL_MATRIX)[0].xy);
}

vec4 sample_px(vec2 screen_uv, vec2 offset_px, vec2 screen_pixel_size) {
	vec4 c = texture(screen_tex, screen_uv + offset_px * screen_px_per_world_px * screen_pixel_size);
	if (skip_empty && is_empty_sky(c.rgb)) {
		return vec4(0.0);
	}
	return vec4(c.rgb, 1.0);
}

void fragment() {
	float y = floor(world_pos.y);
	float t = TIME / max(wave_period, 0.01);
	float w = sin(TAU * (y / wavelength_px - t)) * 0.7
		+ sin(TAU * (y / (wavelength_px * 0.43) - t * 1.37) + 1.7) * 0.3;
	float near_surface = exp(-max(depth, 0.0) / active_depth_px);
	float amp = calm_wobble_px + active_wobble_px * clamp(activity, 0.0, 1.0) * near_surface;
	float shift = round(w * amp);

	//pinch eases out quadratically + moves whole rows
	float d = max(depth + (y + 0.5 - world_pos.y), 0.0);
	float pinch_max = min(pinch_px + pinch_active_px * clamp(activity, 0.0, 1.0), pinch_depth_px * 0.45);
	float k = clamp(1.0 - d / pinch_depth_px, 0.0, 1.0);
	float pinch = round(pinch_max * k * k);

	vec4 c = sample_px(SCREEN_UV, vec2(shift, pinch), SCREEN_PIXEL_SIZE);
	if (apply_tint) {
		c = vec4(tint.rgb * tint.a, tint.a) + c * (1.0 - tint.a);
	}
	COLOR = skip_empty ? keep_empty_sky(c) : c;
}
