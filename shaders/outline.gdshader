shader_type spatial;
render_mode cull_front, unshaded, fog_disabled;

// Friendly Fire & Brimstone — inverted-hull outline.
// Second pass on a duplicate mesh: back faces pushed out along their
// normals read as a chunky ink outline. Apply as material_override on
// a copy of the mesh (see map_builder._outline_copy / weapon.gd).

uniform vec4 outline_color : source_color = vec4(0.07, 0.06, 0.12, 1.0);
uniform float outline_width = 0.03;

void vertex() {
	VERTEX += NORMAL * outline_width;
}

void fragment() {
	ALBEDO = outline_color.rgb;
}
