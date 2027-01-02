shader_type canvas_item;
render_mode unshaded,blend_disabled;
uniform sampler2D hmap : filter_nearest,repeat_disable;
uniform highp sampler2D d0 : filter_nearest,repeat_disable;
uniform vec3 pos0;
uniform vec3 right0;
uniform vec3 up0;
uniform vec3 back0;
uniform vec2 page_min;
uniform float span=128.0;
uniform int res=640;
uniform int layers=1;
uniform float layer_step=0.5;
uniform float receiver_step=0.1;
vec3 height_plane(vec2 p){
 vec2 q=(p-page_min)*2.0+vec2(1.0);
 ivec2 i=ivec2(floor(q));
 vec2 t=fract(q);
 float a=texelFetch(hmap,i,0).r;
 float b=texelFetch(hmap,i+ivec2(1,0),0).r;
 float c=texelFetch(hmap,i+ivec2(0,1),0).r;
 float d=texelFetch(hmap,i+ivec2(1,1),0).r;
 return t.x+t.y<=1.0?vec3(a+(b-a)*t.x+(c-a)*t.y,2.0*(b-a),2.0*(c-a)):vec3(d+(c-d)*(1.0-t.x)+(b-d)*(1.0-t.y),2.0*(d-c),2.0*(d-b));
}
float visibility(highp sampler2D tex,vec3 p,vec3 n,vec3 pos,vec3 r,vec3 u,vec3 b){
 vec3 q=p-pos;
 vec2 uv=vec2(dot(q,r)/span+0.5,0.5-dot(q,u)/span);
 if(any(lessThan(uv,vec2(0.0)))||any(greaterThanEqual(uv,vec2(1.0)))) return 1.0;
 vec2 dims=vec2(textureSize(tex,0));
 ivec2 pixel=ivec2(floor(uv*dims));
 vec2 delta=((vec2(pixel)+vec2(0.5))/dims-uv)*span;
 // Packed high/low bytes MUST NOT be interpolated across a wrap.
 vec2 encoded=texelFetch(tex,pixel,0).rg;
 float z=dot(floor(encoded*255.0+0.5),vec2(256.0,1.0))*256.0/65535.0;
 // Compare receiver depth at the actual sampled light-space pixel center.
 float nd=dot(n,b);
 float correction=(dot(n,r)*delta.x-dot(n,u)*delta.y)/max(nd,0.15);
 float receiver=-dot(q,b)+clamp(correction,-0.15,0.15);
 return step(receiver-0.018,z);
}
void fragment(){
 int pitch=res+2;
 ivec2 pixel=ivec2(floor(UV*vec2(float(pitch),float(pitch*layers))));
 int layer=pixel.y/pitch;
 vec2 xz=page_min+(vec2(float(pixel.x),float(pixel.y-layer*pitch))-vec2(0.5))*receiver_step;
 float sum=0.0;
 for(int y=0;y<2;y++){
  for(int x=0;x<2;x++){
   vec2 p=xz+(vec2(float(x),float(y))-vec2(0.5))*receiver_step*0.5;
   vec3 plane=height_plane(p);
   vec3 normal=normalize(vec3(-plane.y,1.0,-plane.z));
   vec3 w=vec3(p.x,plane.x+float(layer)*layer_step+0.003,p.y);
   sum+=visibility(d0,w,normal,pos0,right0,up0,back0);
  }
 }
 COLOR=vec4(vec3(sum*0.25),0.5);
}