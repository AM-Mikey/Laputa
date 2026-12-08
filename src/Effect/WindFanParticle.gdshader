shader_type canvas_item;
render_mode blend_premul_alpha;

uniform int particles_anim_h_frames = 1;
uniform int particles_anim_v_frames = 1;
uniform bool particles_anim_loop = false;

uniform vec4 column_rect = vec4(0.0);
uniform vec2 column_axis = vec2(1.0, 0.0);
uniform vec2 column_dir = vec2(1.0, 0.0);
uniform float side_fade : hint_range(0.0, 16.0) = 3.0;
uniform float end_fade : hint_range(0.0, 16.0) = 2.0;
uniform float start_fade : hint_range(0.0, 64.0) = 6.0;
uniform float far_fade : hint_range(0.0, 64.0) = 12.0;

uniform bool use_color_ramp = false;
uniform sampler2D color_ramp : repeat_disable, filter_linear;

uniform bool use_gusts = true;
uniform sampler2D gust_ramp : repeat_disable, filter_linear, source_color;
uniform float gust_length : hint_range(4.0, 512.0) = 80.0;
uniform float gust_contrast : hint_range(0.0, 4.0) = 1.0;
uniform float gust_bias : hint_range(-1.0, 1.0) = 0.0;
uniform float gust_detail : hint_range(0.0, 0.5) = 0.12;
uniform float gust_clock = 0.0;
uniform float gust_seed = 0.0;
uniform float particle_speed = 100.0;
uniform float particle_lifetime = 1.0;

uniform float wobble_amplitude = 4.0;
uniform float wobble_strength_min : hint_range(0.0, 1.0) = 0.5;
uniform float wobble_wavelength = 56.0;
uniform float wobble_wavelength_jitter : hint_range(0.0, 0.5) = 0.15;
uniform float wobble_phase = 0.0;
uniform float wobble_phase_randomness : hint_range(0.0, 1.0) = 0.0;
uniform float wobble_grow = 0.5;

uniform float fade_additive : hint_range(0.0, 1.0) = 0.7;
uniform bool dither_fade = false;
const float BAYER_4X4[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

varying vec2 world_pos;
varying float ramp_t;
varying float gust;
varying vec2 travel_px;

float gust_hash(float n) {
	return fract(sin(n * 127.1 + gust_seed * 311.7) * 43758.5453);
}

//smooth 1D value noise, two octaves, 0..1
float gust_noise(float x) {
	float i = floor(x);
	float f = fract(x);
	float u = f * f * (3.0 - 2.0 * f);
	float a = mix(gust_hash(i), gust_hash(i + 1.0), u);
	float x2 = x * 2.37 + 19.1;
	float i2 = floor(x2);
	float f2 = fract(x2);
	float u2 = f2 * f2 * (3.0 - 2.0 * f2);
	float b = mix(gust_hash(i2 + 1000.0), gust_hash(i2 + 1001.0), u2);
	return mix(a, b, gust_detail);
}

void vertex() {
	float h_frames = float(particles_anim_h_frames);
	float v_frames = float(particles_anim_v_frames);
	VERTEX.xy /= vec2(h_frames, v_frames);
	float particle_total_frames = float(particles_anim_h_frames * particles_anim_v_frames);
	float particle_frame = floor(INSTANCE_CUSTOM.z * particle_total_frames);
	if (!particles_anim_loop) {
		particle_frame = clamp(particle_frame, 0.0, particle_total_frames - 1.0);
	} else {
		particle_frame = mod(particle_frame, particle_total_frames);
	}
	UV /= vec2(h_frames, v_frames);
	UV += vec2(mod(particle_frame, h_frames) / h_frames, floor((particle_frame + 0.5) / h_frames) / v_frames);

	//ParticleProcessMaterial: CUSTOM.y = time alive, CUSTOM.w = its lifetime scale, so y / w = lifetime fraction
	ramp_t = INSTANCE_CUSTOM.w > 0.0 ? clamp(INSTANCE_CUSTOM.y / INSTANCE_CUSTOM.w, 0.0, 1.0) : 0.0;

	float age = ramp_t * particle_lifetime;
	travel_px = vec2(age, particle_lifetime - age) * particle_speed;
	float spawn_px = (gust_clock - age) * particle_speed;

	float id = float(INSTANCE_ID);
	float r_phase = gust_hash(id * 1.37 + 501.0);
	float r_drift = gust_hash(id * 2.11 + 733.0);
	float r_strength = gust_hash(id * 0.73 + 911.0);
	float r_length = gust_hash(id * 1.91 + 1307.0);
	float phase = wobble_phase + wobble_phase_randomness * (r_phase + spawn_px * mix(0.002, 0.01, r_drift));
	float wavelength = max(wobble_wavelength * (1.0 + wobble_wavelength_jitter * (2.0 * r_length - 1.0)), 1.0);
	float wiggles = travel_px.x / wavelength;
	float swing = wobble_amplitude * mix(wobble_strength_min, 1.0, r_strength)
		* smoothstep(0.0, max(wobble_grow, 0.001), wiggles)
		* (sin(TAU * (phase + wiggles)));
	vec2 side = vec2(-column_axis.y, column_axis.x);
	mat2 basis = mat2(MODEL_MATRIX[0].xy, MODEL_MATRIX[1].xy);
	if (abs(determinant(basis)) > 0.0001) {
		VERTEX += inverse(basis) * (side * swing);
	}

	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;

	float g = gust_noise(spawn_px / gust_length);
	gust = clamp((g - 0.5) * gust_contrast + 0.5 + gust_bias, 0.0, 1.0);
}

void fragment() {
	float fade = 1.0;
	if (use_gusts) {
		vec4 gust_color = texture(gust_ramp, vec2(gust, 0.5));
		COLOR.rgb *= gust_color.rgb;
		fade *= gust_color.a;
		if (column_rect.z > 0.0 && column_rect.w > 0.0) {
			float edge_a = dot(column_rect.xy, column_dir);
			float edge_b = dot(column_rect.xy + column_rect.zw, column_dir);
			float here = dot(world_pos, column_dir);
			fade *= smoothstep(0.0, max(start_fade, 0.001), here - min(edge_a, edge_b));
			fade *= smoothstep(0.0, max(far_fade, 0.001), max(edge_a, edge_b) - here);
		}
	} else if (use_color_ramp) {
		vec4 life_color = texture(color_ramp, vec2(ramp_t, 0.5));
		COLOR.rgb *= life_color.rgb;
		fade *= life_color.a;
	}
	if (column_rect.z > 0.0 && column_rect.w > 0.0) {
		//distance from this pixel to the nearest rect edge, per axis (negative = outside)
		vec2 dist = min(world_pos - column_rect.xy, column_rect.xy + column_rect.zw - world_pos);
		float along = dot(dist, column_axis);
		float across = dot(dist, vec2(1.0) - column_axis);
		fade *= smoothstep(0.0, max(side_fade, 0.001), across) * smoothstep(0.0, max(end_fade, 0.001), along);
	}

	if (dither_fade) {
		ivec2 texel = ivec2(floor(UV / TEXTURE_PIXEL_SIZE));
		float threshold = (BAYER_4X4[(texel.y % 4) * 4 + (texel.x % 4)] + 0.5) / 16.0;
		COLOR.a = fade > threshold ? COLOR.a : 0.0;
	} else {
		COLOR.a *= fade;
	}
	float a = COLOR.a;
	COLOR.rgb *= a;
	COLOR.a = a * (1.0 - fade_additive * (1.0 - a));
}
