shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled, vertex_lighting, shadows_disabled;
varying vec2 world_xz;
void vertex() { world_xz=(MODEL_MATRIX*vec4(VERTEX,1.0)).xz; }
void fragment() {
	float depth=clamp(COLOR.r,0.0,1.0);
	float ripple=0.5+0.5*sin(dot(world_xz,vec2(3.8,2.1))-TIME*0.7);
	ALBEDO=mix(vec3(0.17,0.38,0.35),vec3(0.045,0.19,0.21),depth)+vec3(ripple*0.018+COLOR.g*0.025);
	if(COLOR.b>0.5) {
		vec3 lava=mix(vec3(0.52,0.075,0.015),vec3(1.0,0.39,0.055),ripple);
		ALBEDO=lava; EMISSION=lava*0.6;
	}
	ROUGHNESS=1.0;
}
