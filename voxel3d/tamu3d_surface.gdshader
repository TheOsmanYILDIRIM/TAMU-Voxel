// Copyright © 2023-2026 Cory Petkovsek, Roope Palmroos, and Contributors.
// This shader is the minimum needed to allow the terrain to function, without any texturing.

shader_type spatial;
render_mode blend_mix,depth_draw_opaque,cull_back,diffuse_lambert,specular_disabled,skip_vertex_transform;

// Defined Constants
#define MAX_REGIONS 128 // Match Terrain3DMaterial.max_regions. Set to 64-256 for mobile

// Inline Functions
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
    #define fma(a, b, c) ((a) * (b) + (c))
    #define dFdxCoarse(a) dFdx(a)
    #define dFdyCoarse(a) dFdy(a)
#endif

// Private uniforms
// Commented uniforms aren't needed for this shader, but are available for your own needs.
group_uniforms private;
uniform vec3 _target_pos = vec3(0.f);
uniform float _mesh_size = 48.f;
uniform float _subdiv = 1.f;
uniform uint _background_mode = 1u; // NONE = 0, FLAT = 1, NOISE = 2
uniform uint _mouse_layer = 0x80000000u; // Layer 32
uniform float _vertex_spacing = 1.0;
uniform float _vertex_density = 1.0; // = 1./_vertex_spacing
uniform float _region_size = 1024.0;
uniform float _region_texel_size = 0.0009765625; // = 1./region_size
uniform int _region_map_size = 32;
uniform int _region_map[1024];
//uniform vec2 _region_locations[MAX_REGIONS];
//uniform float _texture_normal_depth_array[32];
//uniform float _texture_ao_strength_array[32];
//uniform float _texture_ao_affect_array[32];
//uniform float _texture_roughness_mod_array[32];
//uniform float _texture_uv_scale_array[32];
//uniform vec2 _texture_detile_array[32];
//uniform vec4 _texture_color_array[32];
uniform highp sampler2DArray _height_maps : repeat_disable;
uniform highp sampler2DArray _control_maps : repeat_disable;
//uniform highp sampler2DArray _color_maps : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
//uniform highp sampler2DArray _texture_array_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
//uniform highp sampler2DArray _texture_array_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
group_uniforms;

// Public uniforms
group_uniforms general_uniforms;
uniform bool flat_terrain_normals = false;
group_uniforms;

uniform sampler2D grass_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D soil_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D sand_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D mud_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D gravel_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D moss_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D ore_mask : filter_linear_mipmap, repeat_enable;
uniform sampler2D snow_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D ice_detail : filter_linear_mipmap, repeat_enable;
uniform bool terrain_v4=false;
uniform bool diagnostic_simple=false;
uniform float grass_detail_strength : hint_range(0.0,1.0)=0.0;
uniform float grass_tile_metres : hint_range(0.5,8.0)=2.0;

uniform highp sampler2DArray a1_material_ids : filter_nearest, repeat_disable;
uniform vec2 a1_page_keys[25];
uniform int a1_page_count = 0;
uniform vec2 a1_origin_m = vec2(0.0);
float a1_id(vec2 local_xz) {
    vec2 page=floor((local_xz+vec2(32.0))/64.0);
    ivec2 pixel=ivec2(clamp(floor((local_xz-page*64.0+vec2(32.0))/0.2),vec2(0.0),vec2(319.0)));
    for (int i=0;i<25;i++) {
        if (i>=a1_page_count) break;
        if (all(equal(page,a1_page_keys[i]))) return floor(texelFetch(a1_material_ids,ivec3(pixel,i),0).r*255.0+0.5);
    }
    return 25.0;
}
float hash21(vec2 p) {
	vec3 q=fract(vec3(p.xyx)*0.1031);
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float soft_noise(vec2 p) {
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(hash21(i),hash21(i+vec2(1.0,0.0)),f.x),mix(hash21(i+vec2(0.0,1.0)),hash21(i+1.0),f.x),f.y);
}
vec3 palette_color(float id) {
	vec3 authored=vec3(105.0,115.0,68.0)/255.0;
	if (id==2.0) { authored=vec3(116.0,86.0,62.0)/255.0; }
	else if (id==3.0) { authored=vec3(115.0,117.0,109.0)/255.0; }
	else if (id==4.0) { authored=(terrain_v4 ? vec3(97.0,87.0,68.0) : vec3(136.0,121.0,87.0))/255.0; }
	else if (id==5.0) { authored=vec3(82.0,84.0,94.0)/255.0; }
	else if (id==6.0) { authored=vec3(77.0,98.0,65.0)/255.0; }
	else if (id==7.0) { authored=vec3(140.0,114.0,80.0)/255.0; }
	else if (id==8.0) { authored=vec3(151.0,144.0,84.0)/255.0; }
	else if (id==9.0) { authored=vec3(152.0,108.0,80.0)/255.0; }
	else if (id==10.0) { authored=vec3(181.0,163.0,123.0)/255.0; }
	else if (id==11.0) { authored=vec3(150.0,146.0,135.0)/255.0; }
	else if (id==12.0) { authored=vec3(145.0,139.0,131.0)/255.0; }
	else if (id==13.0) { authored=vec3(73.0,77.0,80.0)/255.0; }
	else if (id==14.0) { authored=vec3(165.0,161.0,139.0)/255.0; }
	else if (id==15.0) { authored=vec3(164.0,138.0,101.0)/255.0; }
	else if (id==16.0) { authored=vec3(98.0,110.0,77.0)/255.0; }
	else if (id==17.0) { authored=vec3(54.0,57.0,58.0)/255.0; }
	else if (id==18.0) { authored=vec3(135.0,101.0,78.0)/255.0; }
	else if (id==19.0) { authored=vec3(102.0,135.0,122.0)/255.0; }
	else if (id==20.0) { authored=vec3(118.0,159.0,166.0)/255.0; }
	else if (id==21.0) { authored=vec3(54.0,52.0,62.0)/255.0; }
	else if (id==22.0) { authored=vec3(216.0,222.0,219.0)/255.0; }
	else if (id==23.0) { authored=vec3(148.0,186.0,196.0)/255.0; }
	else if (id==24.0) { authored=vec3(116.0,119.0,115.0)/255.0; }
	else if (id==25.0) { authored=vec3(0.0,0.0,0.0)/255.0; }
	return authored;
}

// Varyings & Types
// Some are required for editor functions
varying vec3 v_vertex;
varying float v_vertex_xz_dist;
varying vec3 v_camera_pos;

////////////////////////
// Vertex
////////////////////////

// Takes in world space XZ (UV) coordinates
// Returns ivec3 with:
// XY: (0 to _region_size - 1) coordinates within a region
// Z: layer index used for texturearrays, -1 if not in a region
ivec3 get_index_coord(const vec2 uv) {
	vec2 r_uv = round(uv);
	ivec2 pos = ivec2(floor(r_uv * _region_texel_size)) + (_region_map_size / 2);
	int bounds = int(uint(pos.x | pos.y) < uint(_region_map_size));
	int map_val = _region_map[pos.y * _region_map_size + pos.x];
	int raw_index = map_val - 1;
	// Real regions limited by max_regions
	int is_region = bounds * int(raw_index >= 0) * int(raw_index < MAX_REGIONS);
	// Editor dummies are negative; keep them != -1 so the shader still sees a region
	int is_dummy = bounds * int(map_val < 0);
	int layer_index = is_region * raw_index
	               + is_dummy * (map_val - 1)
	               - (1 - is_region - is_dummy);
	return ivec3(ivec2(mod(r_uv, _region_size)), layer_index);
}

// Takes in world space XZ (UV) and returns if the coordinate should be part of the NONE background.
bool is_none_bg(const vec2 uv) {
	ivec4 regions = ivec4(
		get_index_coord(uv - vec2(0.5, 0.0)).z,
		get_index_coord(uv - vec2(0.0, 0.5)).z,
		get_index_coord(uv + vec2(1.0, 0.0)).z,
		get_index_coord(uv + vec2(0.0, 1.0)).z);
	return any(equal(regions, ivec4(-1)));
}

float interpolated_height(vec2 pos) {
	const vec2 offsets = vec2(0, 1);
	vec2 index_id = floor(pos);
	ivec3 index[4];
	index[0] = get_index_coord(index_id + offsets.xy);
	index[1] = get_index_coord(index_id + offsets.yy);
	index[2] = get_index_coord(index_id + offsets.yx);
	index[3] = get_index_coord(index_id + offsets.xx);
	float h0 = texelFetch(_height_maps, index[0], 0).r;
	float h1 = texelFetch(_height_maps, index[1], 0).r;
	float h2 = texelFetch(_height_maps, index[2], 0).r;
	float h3 = texelFetch(_height_maps, index[3], 0).r;
	vec2 f = fract(pos);
	vec2 i = 1.0 - f;
	vec4 w = vec4(i.x * f.y, f.x * f.y, f.x * i.y, i.x * i.y);
	float h = h0 * w[0] + h1 * w[1] + h2 * w[2] + h3 * w[3];
	return h;
}

void vertex() {
	// Save Camera Position to varying for access in later functions
	v_camera_pos = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;

	// Get vertex of flat plane in world coordinates and set world UV
	v_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;

	// Distance from target node to vertex on a flat plane
	v_vertex_xz_dist = length(v_vertex.xz - _target_pos.xz);

	// Geomorph vertex across clipmap LODs, set end and start for linear height interpolate
	float scale = MODEL_MATRIX[0][0];
	float inv_scale = 1.0 / scale;
	float max_xz = max(abs(v_vertex.x - _target_pos.x), abs(v_vertex.z - _target_pos.z));
	float vertex_lerp = smoothstep(0.0, 1.0, (max_xz * inv_scale - _mesh_size - 4.0) / (_mesh_size - 4.0));
	vec2 vertex_fract = fract(VERTEX.xz * 0.5) * 2.0;
	// For LOD0 morph from a regular grid to an alternating grid to align with LOD1+
	vec2 shift = (scale < _vertex_spacing / _subdiv + 1e-6) ? // LOD0 or not
		// Shift from regular to symmetric
		mix(vertex_fract, vec2(vertex_fract.x, -vertex_fract.y),
			round(fract(round(mod(v_vertex.z * inv_scale, 4.0)) *
			round(mod(v_vertex.x * inv_scale, 4.0)) * 0.25))) :
		// Symmetric shift
		vertex_fract * round((fract(v_vertex.xz * 0.25 * inv_scale) - 0.5) * 4.0);
	vec2 start_pos = v_vertex.xz * _vertex_density;
	vec2 end_pos = (v_vertex.xz - shift * scale) * _vertex_density;
	v_vertex.xz -= shift * scale * vertex_lerp;

	// UV coordinates in region space. 0-1 covers 1 region, 1-2 is the next region, etc.
	UV = v_vertex.xz * _vertex_density;

	// UV coordinates in region space + texel offset. Values are 0 to 1 within regions
	UV2 = fma(UV, vec2(_region_texel_size), vec2(0.5 * _region_texel_size));

	// Discard vertices for Holes. 1 lookup
	ivec3 v_region = get_index_coord(start_pos);
	uint control = floatBitsToUint(texelFetch(_control_maps, v_region, 0)).r;
	bool hole = bool(control >>2u & 0x1u);

	// Show holes to all cameras except mouse camera (on exactly 1 layer)
	if ( !(CAMERA_VISIBLE_LAYERS == _mouse_layer) &&
			(hole || (_background_mode == 0u && is_none_bg(UV)))) {
		v_vertex.x = 0. / 0.;
	} else {
		// Set final vertex height.
		float h;
		// This branch is static for each of the clipmap segments
		// Interpolated reads only occur where sub-texel values are required.
		if (scale < _vertex_spacing) {
			h = interpolated_height(UV);
		} else {
			ivec3 coord_a = get_index_coord(start_pos);
			ivec3 coord_b = get_index_coord(end_pos);
			h = mix(texelFetch(_height_maps, coord_a, 0).r,texelFetch(_height_maps, coord_b, 0).r,vertex_lerp);
		}
		v_vertex.y = h;
	}

	// Convert model space to view space w/ skip_vertex_transform render mode
	VERTEX = (VIEW_MATRIX * vec4(v_vertex, 1.0)).xyz;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	BINORMAL = normalize((MODELVIEW_MATRIX * vec4(BINORMAL, 0.0)).xyz);
	TANGENT = normalize((MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz);
}

////////////////////////
// Fragment
////////////////////////

void fragment() {
	// Recover UVs
	vec2 uv = UV;
	//vec2 uv2 = UV2;

	// Lookup offsets, ID and blend weight
	const vec3 offsets = vec3(0, 1, 2);
	vec2 index_id = floor(uv);
	vec2 weight = min(fract(uv), 1.0 - 1e-7);
	vec2 invert = 1.0 - weight;
	vec4 weights = vec4(
		invert.x * weight.y, // 0
		weight.x * weight.y, // 1
		weight.x * invert.y, // 2
		invert.x * invert.y  // 3
	);

	vec3 base_ddx = dFdxCoarse(v_vertex);
	vec3 base_ddy = dFdyCoarse(v_vertex);
	//vec4 base_derivatives = vec4(base_ddx.xz, base_ddy.xz);
	// Calculate the effective mipmap for regionspace, and if less than 0,
	// skip all extra lookups required for bilinear blend.
	float region_mip = log2(max(length(base_ddx.xz), length(base_ddy.xz)) * _vertex_density);
	bool bilerp = region_mip < 4.0;

	ivec3 index[4];
	// control map lookups, used for some normal lookups as well
	index[0] = get_index_coord(index_id + offsets.xy);
	index[1] = get_index_coord(index_id + offsets.yy);
	index[2] = get_index_coord(index_id + offsets.yx);
	index[3] = get_index_coord(index_id + offsets.xx);

	// Terrain normals
	vec3 index_normal[4];
	float h[4];
	// allows additional derivatives, eg world noise, brush previews etc
	float u = 0.0;
	float v = 0.0;

	// Re-use index[] for the first lookups, skipping some math. 3 lookups
	h[3] = texelFetch(_height_maps, index[3], 0).r; // 0 (0,0)
	h[2] = texelFetch(_height_maps, index[2], 0).r; // 1 (1,0)
	h[0] = texelFetch(_height_maps, index[0], 0).r; // 2 (0,1)
	index_normal[3] = normalize(vec3(h[3] - h[2] + u, _vertex_spacing, h[3] - h[0] + v));

	// Set flat world normal - overriden if bilerp is true
	vec3 w_normal = index_normal[3];

	// Branching smooth normals must be done seperatley for correct normals at all 4 index ids
	if (bilerp) {
		// 5 lookups
		// Fetch the additional required height values for smooth normals
		h[1] = texelFetch(_height_maps, index[1], 0).r; // 3 (1,1)
		float h_4 = texelFetch(_height_maps, get_index_coord(index_id + offsets.yz), 0).r; // 4 (1,2)
		float h_5 = texelFetch(_height_maps, get_index_coord(index_id + offsets.zy), 0).r; // 5 (2,1)
		float h_6 = texelFetch(_height_maps, get_index_coord(index_id + offsets.zx), 0).r; // 6 (2,0)
		float h_7 = texelFetch(_height_maps, get_index_coord(index_id + offsets.xz), 0).r; // 7 (0,2)

		// Calculate the normal for the remaining index ids.
		index_normal[0] = normalize(vec3(h[0] - h[1] + u, _vertex_spacing, h[0] - h_7 + v));
		index_normal[1] = normalize(vec3(h[1] - h_5 + u, _vertex_spacing, h[1] - h_4 + v));
		index_normal[2] = normalize(vec3(h[2] - h_6 + u, _vertex_spacing, h[2] - h[1] + v));

		// Set interpolated world normal
		w_normal =
			index_normal[0] * weights[0] +
			index_normal[1] * weights[1] +
			index_normal[2] * weights[2] +
			index_normal[3] * weights[3] ;
	}

	// Apply terrain normals
	vec3 w_tangent = normalize(cross(w_normal, vec3(0.0, 0.0, 1.0)));
	vec3 w_binormal = normalize(cross(w_normal, w_tangent));
	NORMAL = mat3(VIEW_MATRIX) * w_normal;
	TANGENT = mat3(VIEW_MATRIX) * w_tangent;
	BINORMAL = mat3(VIEW_MATRIX) * w_binormal;

	if (flat_terrain_normals) {
		NORMAL = normalize(cross(dFdyCoarse(VERTEX),dFdxCoarse(VERTEX)));
		TANGENT = normalize(cross(NORMAL, VIEW_MATRIX[2].xyz));
		BINORMAL = normalize(cross(NORMAL, TANGENT));
	}

	// Apply PBR
	vec3 world_pos=v_vertex+vec3(a1_origin_m.x,0.0,a1_origin_m.y);
    vec3 world_normal=normalize(w_normal);
    float terrain_id=a1_id(v_vertex.xz);
    
	float variation=1.0;
	if (!diagnostic_simple) {
		float broad=soft_noise(world_pos.xz*0.64);
		float grain=soft_noise(world_pos.xz*5.2+world_pos.y*1.9);
		variation=0.87+0.16*broad+0.045*(grain-0.5);
	}
	float top=clamp(world_normal.y,0.0,1.0);
	// Voxel palette is authored in sRGB; diffuse output uses the renderer color space.
	vec3 authored=palette_color(terrain_id);
	// Preserve the original V3 grass-only detail behavior. V4 samples a
	// single world-space detail texture per material (two only for ores).
	float detail_factor=1.0;
	bool grass_top=top>0.99 && (terrain_id==1.0 || terrain_id==6.0 || terrain_id==8.0);
	vec3 n=abs(world_normal);
	vec2 detail_uv=world_pos.xz;
	if(n.x>0.9) detail_uv=world_pos.zy;
	else if(n.z>0.9) detail_uv=world_pos.xy;
	float detail=128.0/255.0;
	float strength=0.0;
	if (!diagnostic_simple && grass_detail_strength>0.0 && grass_top) {
		detail=texture(grass_detail,world_pos.xz/grass_tile_metres).r;
		strength=grass_detail_strength;
	} else if (!diagnostic_simple && terrain_v4) {
		if (terrain_id==1.0 || terrain_id==2.0 || terrain_id==6.0 || terrain_id==7.0 || terrain_id==8.0) {
			detail=texture(soil_detail,detail_uv/1.2).r;
			strength=0.95;
		} else if (terrain_id==4.0 || terrain_id==9.0) {
			detail=texture(mud_detail,detail_uv/1.2).r;
			strength=0.85;
		} else if (terrain_id==10.0) {
			detail=texture(sand_detail,detail_uv/1.4).r;
			strength=0.95;
		} else if (terrain_id==11.0) {
			detail=texture(gravel_detail,detail_uv/0.8).r;
			strength=1.0;
		} else if (terrain_id==16.0) {
			detail=texture(moss_detail,detail_uv/1.0).r;
			strength=1.0;
		} else if (terrain_id==22.0 || terrain_id==24.0) {
			detail=texture(snow_detail,detail_uv/1.4).r;
			strength=terrain_id==22.0 ? 0.80 : 0.55;
		} else if (terrain_id==23.0) {
			detail=texture(ice_detail,detail_uv/1.2).r;
			strength=0.90;
		} else if (terrain_id==3.0 || terrain_id==5.0 || (terrain_id>=12.0 && terrain_id<=15.0) || (terrain_id>=17.0 && terrain_id<=21.0)) {
			detail=texture(rock_detail,detail_uv/0.7).r;
			strength=0.65;
			if (terrain_id>=17.0 && terrain_id<=21.0) {
				float coverage=texture(ore_mask,detail_uv/0.7).r;
				vec3 host=vec3(82.0,84.0,94.0)/255.0;
				// The existing ID palette is the mineral tint, not the host rock.
				authored=mix(host,authored,coverage);
			}
		}
	}
	detail_factor=1.0+strength*2.0*(detail-128.0/255.0);
	vec3 matte=OUTPUT_IS_SRGB ? palette_color(terrain_id) : pow(palette_color(terrain_id),vec3(2.2));
	if (terrain_id>=17.0 && terrain_id<=21.0) matte=OUTPUT_IS_SRGB ? authored : pow(authored,vec3(2.2));
	ALBEDO=matte*variation*mix(0.88,1.0,top)*detail_factor;
	if(terrain_id==25.0) ALBEDO=vec3(0.0);
	ROUGHNESS=1.0;

}
