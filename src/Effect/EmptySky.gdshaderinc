//Telling empty sky apart from art in RenderAlign's world viewport.
//No art can use this color \/
const vec3 EMPTY_SKY = vec3(1.0 / 255.0, 0.0, 1.0 / 255.0);

bool is_empty_sky(vec3 c) {
	return all(lessThan(abs(c - EMPTY_SKY), vec3(0.5 / 255.0)));
}

//For effects that write their result straight in (blend_disabled): where the result is fully empty, write the
//marker back instead of transparent black, so effects drawn after this one still see empty sky there
vec4 keep_empty_sky(vec4 premultiplied) {
	return premultiplied.a < 0.5 / 255.0 ? vec4(EMPTY_SKY, 0.0) : premultiplied;
}
