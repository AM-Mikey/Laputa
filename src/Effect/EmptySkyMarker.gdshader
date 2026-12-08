shader_type canvas_item;
render_mode blend_disabled, unshaded;

//Fills RenderAlign's world viewport with the empty sky marker, before anything else is drawn (see EmptySky.gdshaderinc)

#include "res://src/Effect/EmptySky.gdshaderinc"

void fragment() {
	COLOR = vec4(EMPTY_SKY, 0.0);
}
