shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_disabled;
uniform sampler2D pose_atlas : filter_nearest, repeat_disable;
uniform sampler2D skin_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D instance_poses : filter_nearest, repeat_disable;
uniform int atlas_width = 1024;
uniform int frame_rows = 2;
vec3 sample_pose(int index, int frame) {
 return texelFetch(pose_atlas, ivec2(index % atlas_width, frame * frame_rows + index / atlas_width), 0).xyz;
}
vec3 blend_pose(int index, vec4 c, vec4 p) {
 vec3 a = mix(sample_pose(index,int(c.x)),sample_pose(index,int(c.y)),c.z);
 if (p.w >= 0.9999) { return a; }
 vec3 b = mix(sample_pose(index,int(p.x)),sample_pose(index,int(p.y)),p.z);
 return mix(b,a,p.w);
}
void vertex() {
 // Full 32-bit floats; no INSTANCE_CUSTOM half-precision phase/frame IDs.
 vec4 c = texelFetch(instance_poses, ivec2(0,INSTANCE_ID),0);
 vec4 p = texelFetch(instance_poses, ivec2(1,INSTANCE_ID),0);
 VERTEX = blend_pose(int(UV2.x + 0.5),c,p);
 NORMAL = normalize(blend_pose(int(UV2.y + 0.5),c,p));
}
void fragment() {
 ALBEDO = texture(skin_atlas, UV).rgb;
 ROUGHNESS = 1.0;
}
