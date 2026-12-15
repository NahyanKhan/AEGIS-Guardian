// Inverted-hull outline. Attach as next_pass on a character's toon material.
// Expands the mesh along its normals and draws only the back faces.
shader_type spatial;
render_mode cull_front, unshaded, shadows_disabled;

uniform float outline_width : hint_range(0.0, 0.1) = 0.02;
uniform vec4 outline_color : source_color = vec4(0.07, 0.05, 0.05, 1.0);

void vertex() {
	VERTEX += NORMAL * outline_width;
}

void fragment() {
	ALBEDO = outline_color.rgb;
}
