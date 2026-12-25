shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;
uniform sampler2DArray tree_images : source_color, filter_linear_mipmap, repeat_disable;
uniform float light_factor : hint_range(0.2, 1.2) = 1.0;
uniform bool use_instance_layer=false;
uniform float individual_layer=0.0;
varying flat float tree_layer;
void vertex() {
	tree_layer=use_instance_layer ? floor(INSTANCE_CUSTOM.r*255.0+0.5) : individual_layer;
}
void fragment() {
	vec4 tex=texture(tree_images,vec3(UV,tree_layer));
	ALBEDO=tex.rgb*light_factor;
	ALPHA=tex.a;
	ALPHA_SCISSOR_THRESHOLD=0.45;
}
