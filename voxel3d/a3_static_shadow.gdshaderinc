// Candidate only, for a unique terrain-top page material. No sRGB conversion.
// Never attach to actors, cave, water, structure/rock/tree or wall receivers.
// Page min is canonical world XZ (not camera-relative).
uniform sampler2D a3_static_visibility : filter_nearest, repeat_disable;
uniform bool a3_static_ready = false;
uniform vec2 a3_static_page_min = vec2(0.0);
uniform float a3_static_clock = 0.0;
varying float a3_static_direct_visibility;
float a3_static_sample(vec2 world_xz, float top) {
	vec2 uv=(world_xz-a3_static_page_min)/64.0;
	if (!a3_static_ready || top<=0.1 || any(lessThan(uv,vec2(0.0))) || any(greaterThanEqual(uv,vec2(1.0)))) return 1.0;
	vec4 vis=texture(a3_static_visibility,uv);
	float phase=fract(a3_static_clock)*4.0;
	int a=int(floor(phase));
	int b=(a+1)%4;
	return mix(vis[a],vis[b],fract(phase));
}
// Lambert directional term only; keep ambient and dynamic actor attenuation.
// Godot LIGHT_COLOR includes PI. No ALBEDO darkening/double contact shadow.
void light() {
	float vis=LIGHT_IS_DIRECTIONAL ? a3_static_direct_visibility : 1.0;
	DIFFUSE_LIGHT+=max(dot(NORMAL,LIGHT),0.0)*ATTENUATION*LIGHT_COLOR*(vis/PI);
}
