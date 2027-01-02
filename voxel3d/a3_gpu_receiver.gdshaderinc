// Baked receiver visibility only. No depth texture/ray or static caster pass at runtime.
uniform sampler2D a3_ground : filter_linear,repeat_disable;
uniform sampler2D a3_volume : filter_linear,repeat_disable;
uniform sampler2D a3_heights : filter_nearest,repeat_disable;
uniform vec2 a3_page_min;
uniform vec2 a3_rebase=vec2(0.0);
uniform float a3_clock=0.0;
// Opt-in nearest profile: compare discontinuity with original crossfade.
uniform bool a3_nearest_profile=false;
uniform bool a3_ready=false;
uniform bool a3_terrain_receiver=false;
varying vec3 a3_world;
varying float a3_visibility;
float a3_height(vec2 p){
 vec2 q=(p-a3_page_min)*2.0+vec2(1.0);
 ivec2 i=ivec2(floor(q));vec2 t=fract(q);
 float a=texelFetch(a3_heights,i,0).r;
 float b=texelFetch(a3_heights,i+ivec2(1,0),0).r;
 float c=texelFetch(a3_heights,i+ivec2(0,1),0).r;
 float d=texelFetch(a3_heights,i+ivec2(1,1),0).r;
 return t.x+t.y<=1.0?a+(b-a)*t.x+(c-a)*t.y:d+(c-d)*(1.0-t.x)+(b-d)*(1.0-t.y);
}
float a3_phase(vec4 v){
 float phase=fract(a3_clock)*4.0;
 int a=int(floor(phase));int b=(a+1)%4;
 if(a3_nearest_profile)return v[fract(phase)<0.5?a:b];
 return mix(v[a],v[b],fract(phase));
}
float a3_sample(vec3 p){
 if(!a3_ready)return 1.0;
 vec2 offset=p.xz-a3_page_min;
 if(any(lessThan(offset,vec2(0.0)))||any(greaterThanEqual(offset,vec2(64.0))))return 1.0;
 if(a3_terrain_receiver)return a3_phase(texture(a3_ground,(offset*10.0+1.0)/642.0));
 float y=(p.y-a3_height(p.xz))*2.0;
 if(y<0.0||y>15.0)return 1.0;
 float a=floor(y),b=min(a+1.0,15.0);
 vec2 q=offset*2.5+1.0;
 vec4 v0=texture(a3_volume,vec2(q.x/162.0,(q.y+a*162.0)/2592.0));
 vec4 v1=texture(a3_volume,vec2(q.x/162.0,(q.y+b*162.0)/2592.0));
 return a3_phase(mix(v0,v1,fract(y)));
}
void light(){
 float visibility=LIGHT_IS_DIRECTIONAL?a3_visibility:1.0;
 DIFFUSE_LIGHT+=max(dot(NORMAL,LIGHT),0.0)*ATTENUATION*LIGHT_COLOR*(visibility/PI);
}
