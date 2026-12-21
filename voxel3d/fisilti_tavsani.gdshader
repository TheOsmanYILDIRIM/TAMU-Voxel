shader_type spatial;
render_mode cull_back;
uniform sampler2D skin_atlas : source_color, filter_linear, repeat_disable;
uniform sampler2D blink_atlas : source_color, filter_linear, repeat_disable;
instance uniform float blink_level = 0.0;
void fragment() {
	vec4 base = texture(skin_atlas, UV);
	vec4 lid = texture(blink_atlas, vec2(UV2.x, (UV2.y + clamp(floor(blink_level + 0.5), 0.0, 8.0)) / 9.0));
	ALBEDO = mix(base.rgb, lid.rgb, lid.a);
	ROUGHNESS = 1.0;
}
