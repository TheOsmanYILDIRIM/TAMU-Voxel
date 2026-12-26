shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled, world_vertex_coords;
uniform sampler2DArray tree_images : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 shadow_x=vec3(1.0,0.0,0.0);
uniform vec3 shadow_y=vec3(0.0,1.0,0.0);
uniform vec3 shadow_z=vec3(0.0,0.0,1.0);
varying flat float tree_layer;
void vertex() {
	// The CPU transform retains the exact original center and span in world
	// axes. Rotate only the offset, independent of the shadow-pass view matrix.
	vec3 origin=MODEL_MATRIX[3].xyz;
	mat3 basis=mat3(shadow_x,shadow_y,shadow_z);
	VERTEX=origin+basis*(VERTEX-origin);
	NORMAL=basis*NORMAL;
	tree_layer=floor(INSTANCE_CUSTOM.r*255.0+0.5);
}
void fragment() {
	vec4 tex=texture(tree_images,vec3(UV,tree_layer));
	ALBEDO=tex.rgb;
	ALPHA=tex.a;
	ALPHA_SCISSOR_THRESHOLD=0.45;
}
