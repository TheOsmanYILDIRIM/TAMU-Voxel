shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
uniform sampler2D atlas : filter_linear_mipmap, repeat_disable;
// All 15 atlas IDs share one topology/material; only their conservative
// per-row horizontal envelope differs. The original bent pool is untouched.
uniform bool trim_cards = false;
uniform vec2 trim_bounds[60];
// Independent four-triangle, orthographic-only mip-aware candidate.
uniform bool tight_cards = false;
uniform vec4 tight_bounds[150];
varying flat float family;
varying flat float palette;
varying vec2 atlas_uv;
varying flat vec3 leaf;
varying flat vec3 stem;
varying flat vec3 view_up;
void vertex() {
    // Camera-space up is constant over each primitive, not a per-pixel matrix multiply.
    view_up = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
    float id = floor(INSTANCE_CUSTOM.r * 255.0 + 0.5);
    family = floor(id / 5.0);
    palette = floor(INSTANCE_CUSTOM.g * 255.0 + 0.5);
    vec2 cell = vec2(mod(id, 5.0), family);
    vec2 source_uv = UV;
    if (trim_cards) {
        int row = int(floor(UV.y * 3.0 + 0.5));
        vec2 span = trim_bounds[int(id) * 4 + row];
        source_uv.x = mix(span.x, span.y, UV.x);
        VERTEX.xz += vec2(NORMAL.z, -NORMAL.x) * (source_uv.x - UV.x);
    }
    if (tight_cards && abs(PROJECTION_MATRIX[3][3] - 1.0) < 0.0001) {
        // Original UV axes projected to pixels; the inverse Jacobian gives
        // texture gradients of the uncropped affine card. Grazing/perspective
        // fall back to full coverage. A full extra mip guards raster precision.
        vec3 across = vec3(NORMAL.z, 0.0, -NORMAL.x);
        vec2 dx = (PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(across, 0.0)).xy * VIEWPORT_SIZE * 0.5;
        vec2 dy = (PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(0.0, -1.0, 0.0, 0.0)).xy * VIEWPORT_SIZE * 0.5;
        float det = dx.x * dy.y - dx.y * dy.x;
        if (abs(det) > 0.001) {
            float rho = 111.0 * max(length(vec2(dy.y, -dx.y)), length(vec2(-dy.x, dx.x))) / abs(det);
            int mip = int(clamp(ceil(log2(max(1.0, rho))) + 1.0, 0.0, 9.0));
            vec4 box = tight_bounds[int(id) * 10 + mip];
            source_uv = mix(box.xy, box.zw, UV);
            VERTEX += across * (source_uv.x - UV.x) + vec3(0.0, UV.y - source_uv.y, 0.0);
        }
    }
    atlas_uv = (cell * 128.0 + vec2(8.5) + source_uv * 111.0) / vec2(640.0, 384.0);
    vec3 short_base = vec3(122.0, 135.0, 64.0);
    vec3 tall_base = vec3(105.0, 125.0, 56.0);
    vec3 dry_base = vec3(169.0, 153.0, 81.0);
    if (palette > 0.5 && palette < 1.5) { short_base=vec3(127,141,70); tall_base=vec3(101,125,61); dry_base=vec3(177,157,79); }
    else if (palette > 1.5 && palette < 2.5) { short_base=vec3(126,139,68); tall_base=vec3(126,145,69); dry_base=vec3(185,165,86); }
    else if (palette > 2.5 && palette < 3.5) { short_base=vec3(125,139,67); tall_base=vec3(111,130,58); dry_base=vec3(196,166,77); }
    else if (palette > 3.5) { short_base=vec3(118,132,63); tall_base=vec3(120,142,64); dry_base=vec3(179,157,79); }
    leaf = family < 0.5 ? short_base : tall_base;
    stem = family < 1.5 ? dry_base : vec3(113,89,51);
    float bend = INSTANCE_CUSTOM.a;
    if (bend > 0.0) {
        float h = VERTEX.y;
        float a = INSTANCE_CUSTOM.b * 6.2831853;
        vec2 direction = vec2(cos(a), sin(a));
        float lateral = family < 0.5 ? 0.72 : (family < 1.5 ? 1.38 : 0.65);
        float squash = family < 0.5 ? 0.64 : (family < 1.5 ? 0.24 : 0.36);
        VERTEX.xz += direction * lateral * bend * h * h;
        VERTEX.y *= 1.0 - squash * bend * h;
    }
}
void fragment() {
    vec4 data = texture(atlas, atlas_uv);
    // Same cutout threshold as ALPHA_SCISSOR_THRESHOLD; avoid shading empty card pixels.
    if (data.a < 0.45) discard;
    float d = data.r;
    // The accepted five coherent meadow palettes (02–06); no per-blade noise.
    // Preserve full independent grayscale material contrast, not flat tints.
    float detail = mix(0.60, 1.42, d);
    vec3 c = mix(stem, leaf, data.g / max(0.001, data.g + data.b)) * detail * 0.96 / 255.0;
    ALBEDO = OUTPUT_IS_SRGB ? clamp(c, vec3(0.0), vec3(1.0)) : pow(clamp(c, vec3(0.0), vec3(1.0)), vec3(2.2));
    // Broad foliage lighting: soften camera-facing card orientation without losing texture detail.
    NORMAL = normalize(mix(NORMAL, view_up, 0.30));
    ROUGHNESS = 1.0;
    ALPHA = data.a;
    ALPHA_SCISSOR_THRESHOLD = 0.45;
}
