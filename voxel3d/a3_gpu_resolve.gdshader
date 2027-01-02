shader_type canvas_item;
render_mode unshaded,blend_disabled;
uniform sampler2D hmap : filter_nearest,repeat_disable;
uniform sampler2D d0 : filter_nearest,repeat_disable;
uniform sampler2D d1 : filter_nearest,repeat_disable;
uniform sampler2D d2 : filter_nearest,repeat_disable;
uniform vec3 pos0;
uniform vec3 pos1;
uniform vec3 pos2;
uniform vec3 right0;
uniform vec3 right1;
uniform vec3 right2;
uniform vec3 up0;
uniform vec3 up1;
uniform vec3 up2;
uniform vec3 back0;
uniform vec3 back1;
uniform vec3 back2;
uniform vec2 page_min;
uniform float span=128.0;
uniform int res=640;
uniform int layers=1;
uniform float layer_step=0.5;
uniform float receiver_step=0.1;
float height_at(vec2 p){
 vec2 q=(p-page_min)*2.0+vec2(1.0);
 ivec2 i=ivec2(floor(q));
 vec2 t=fract(q);
 float a=texelFetch(hmap,i,0).r;
 float b=texelFetch(hmap,i+ivec2(1,0),0).r;
 float c=texelFetch(hmap,i+ivec2(0,1),0).r;
 float d=texelFetch(hmap,i+ivec2(1,1),0).r;
 return t.x+t.y<=1.0?a+(b-a)*t.x+(c-a)*t.y:d+(c-d)*(1.0-t.x)+(b-d)*(1.0-t.y);
}
float visibility(sampler2D tex,vec3 p,vec3 pos,vec3 r,vec3 u,vec3 b){
 vec3 q=p-pos;
 vec2 uv=vec2(dot(q,r)/span+0.5,0.5-dot(q,u)/span);
 if(any(lessThan(uv,vec2(0.0)))||any(greaterThanEqual(uv,vec2(1.0)))) return 1.0;
 vec2 encoded=texture(tex,uv).rg;
 float z=dot(floor(encoded*255.0+0.5),vec2(256.0,1.0))*256.0/65535.0;
 return step(-dot(q,b)-0.035,z);
}
void fragment(){
 int pitch=res+2;
 ivec2 pixel=ivec2(floor(UV*vec2(float(pitch),float(pitch*layers))));
 int layer=pixel.y/pitch;
 vec2 xz=page_min+(vec2(float(pixel.x),float(pixel.y-layer*pitch))-vec2(0.5))*receiver_step;
 vec3 sum=vec3(0.0);
 for(int y=0;y<2;y++){
  for(int x=0;x<2;x++){
   vec2 p=xz+(vec2(float(x),float(y))-vec2(0.5))*receiver_step*0.5;
   vec3 w=vec3(p.x,height_at(p)+float(layer)*layer_step+0.012,p.y);
   sum+=vec3(visibility(d0,w,pos0,right0,up0,back0),visibility(d1,w,pos1,right1,up1,back1),visibility(d2,w,pos2,right2,up2,back2));
  }
 }
 COLOR=vec4(sum*0.25,0.5);
}