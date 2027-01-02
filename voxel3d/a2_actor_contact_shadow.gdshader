shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

// A soft contact approximation, not a baked silhouette or an actual light shadow.
// Black compositing is order-independent between these patches. Depth testing stays on.
uniform float opacity = 0.3;
void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float d = dot(q, q);
	ALBEDO = vec3(0.0);
	ALPHA = opacity * (1.0 - smoothstep(0.10, 1.0, d));
}
