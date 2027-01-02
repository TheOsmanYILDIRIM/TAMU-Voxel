shader_type spatial;
render_mode unshaded,cull_disabled,fog_disabled,depth_draw_opaque;
uniform sampler2D cutout_tex : filter_nearest,repeat_enable;
uniform bool cutout=false;
uniform bool vertex_alpha=false;
uniform float cutoff=0.5;
uniform float alpha_factor=1.0;
uniform vec2 uv_scale=vec2(1.0);
uniform vec2 uv_offset=vec2(0.0);
void fragment(){
 if(cutout && texture(cutout_tex,UV*uv_scale+uv_offset).a*alpha_factor*(vertex_alpha?COLOR.a:1.0)<cutoff) discard;
 float code=floor(clamp(-VERTEX.z/256.0,0.0,0.99997)*65535.0+0.5);
 ALBEDO=vec3(floor(code/256.0),mod(code,256.0),0.0)/255.0;
}