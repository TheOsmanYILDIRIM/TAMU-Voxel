extends MultiMeshInstance3D
## Opt-in Kabuk herd VAT draw batching, no actor/physics/pose authority.
## Owns only the mesh display while eligible. One bounded group per provider.
const Visual=preload("res://voxel3d/kabuk_sirti.gd")
const BATCH_SHADER=preload("res://voxel3d/a2_kabuk_batch.gdshader")
const CAPACITY:int=16
const MAX_SPAN:float=12.0
static var live_enabled:bool=false
var members:Array[Visual]=[]
var pose_texture:ImageTexture
var batch_material:ShaderMaterial
var last_poses:=PackedFloat32Array()
var last_transforms:=PackedFloat32Array()
var last_count:int=0
var upload_bytes:int=0
var upload_count:int=0
var native_draws:int=0
var batch_draws:int=0

func _ready()->void:
	hide()

func _exit_tree()->void:
	restore()

func restore()->void:
	hide()
	for v:Visual in members:
		if is_instance_valid(v) and is_instance_valid(v.model): v.model.show()
	members.clear()
	last_count=0
	batch_draws=0
	cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON

func _init_batch()->bool:
	if multimesh!=null: return true
	if not Visual.load_source(): return false
	var mm:=MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.mesh=Visual.shared_mesh
	mm.instance_count=CAPACITY
	mm.visible_instance_count=0
	multimesh=mm
	last_poses.resize(CAPACITY*8)
	last_transforms.resize(CAPACITY*12)
	pose_texture=ImageTexture.create_from_image(Image.create_from_data(2,CAPACITY,false,Image.FORMAT_RGBAF,last_poses.to_byte_array()))
	batch_material=ShaderMaterial.new()
	batch_material.shader=BATCH_SHADER
	batch_material.set_shader_parameter("pose_atlas",Visual.pose_texture)
	batch_material.set_shader_parameter("skin_atlas",Visual.skin_texture)
	batch_material.set_shader_parameter("atlas_width",int(Visual.data["width"]))
	batch_material.set_shader_parameter("frame_rows",int(Visual.data["rows"]))
	batch_material.set_shader_parameter("instance_poses",pose_texture)
	material_override=batch_material
	return true

func eligible(v:Visual,contact_members:Array[MeshInstance3D]=[])->bool:
	if not is_instance_valid(v) or not is_instance_valid(v.model) or not v.is_visible_in_tree(): return false
	var m:=v.model
	# External per-animal material/geometry overrides are not batched.
	if m.mesh!=Visual.shared_mesh or m.material_override!=v.material or v.material==null or v.material.shader!=Visual.SHADER: return false
	if not m.visible and not members.has(v): return false
	var expected:=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if contact_members.has(m) else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if m.layers!=1 or m.cast_shadow!=expected or m.transparency!=0.0: return false
	if m.material_overlay!=null or m.extra_cull_margin!=0.0 or m.visibility_range_begin!=0.0 or m.visibility_range_end!=0.0: return false
	if m.gi_mode!=GeometryInstance3D.GI_MODE_STATIC: return false
	return v.published_current.is_finite() and v.published_previous.is_finite() and is_finite(v.published_transition)

# Call after the existing provider render, including root interpolation and
# traversal/death poses. Never advances time or changes any body or hitbox.
func sync(actors:Array[Visual],enabled:bool,contact_members:Array[MeshInstance3D]=[])->void:
	var selected:Array[Visual]=[]
	var bounds:=AABB()
	native_draws=0
	var inverse:=global_transform.affine_inverse()
	for v:Visual in actors:
		if not is_instance_valid(v) or not is_instance_valid(v.model) or not v.is_visible_in_tree(): continue
		if v.model.visible or members.has(v): native_draws+=1
		if not enabled or not eligible(v,contact_members): continue
		# Mixed cast modes cannot share one instance draw. Preserve the first
		# eligible mode; other actors retain their own native display.
		if not selected.is_empty() and v.model.cast_shadow!=selected[0].model.cast_shadow: continue
		var t:=inverse*v.model.global_transform
		var aabb: AABB=t*Visual.shared_mesh.custom_aabb
		bounds=aabb if selected.is_empty() else bounds.merge(aabb)
		selected.append(v)
	# Preserve individual culling for dispersed herds and singleton/overflow.
	if not enabled or selected.size()<2 or selected.size()>CAPACITY or bounds.size.length()>MAX_SPAN or not _init_batch():
		restore()
		return
	var poses:=PackedFloat32Array(); poses.resize(CAPACITY*8)
	var transforms:=PackedFloat32Array(); transforms.resize(CAPACITY*12)
	for i:int in range(selected.size()):
		var v:=selected[i]
		var t:=inverse*v.model.global_transform
		var c:=v.published_current; var p:=v.published_previous
		var k:=i*8
		poses[k]=c.x; poses[k+1]=c.y; poses[k+2]=c.z
		poses[k+4]=p.x; poses[k+5]=p.y; poses[k+6]=p.z; poses[k+7]=v.published_transition
		k=i*12
		transforms[k]=t.basis.x.x; transforms[k+1]=t.basis.y.x; transforms[k+2]=t.basis.z.x; transforms[k+3]=t.origin.x
		transforms[k+4]=t.basis.x.y; transforms[k+5]=t.basis.y.y; transforms[k+6]=t.basis.z.y; transforms[k+7]=t.origin.y
		transforms[k+8]=t.basis.x.z; transforms[k+9]=t.basis.y.z; transforms[k+10]=t.basis.z.z; transforms[k+11]=t.origin.z
	if poses!=last_poses or last_count==0:
		pose_texture.update(Image.create_from_data(2,CAPACITY,false,Image.FORMAT_RGBAF,poses.to_byte_array()))
		last_poses=poses; upload_bytes+=CAPACITY*32; upload_count+=1
	if transforms!=last_transforms or last_count==0:
		multimesh.buffer=transforms
		last_transforms=transforms; upload_bytes+=CAPACITY*48; upload_count+=1
	if bounds!=multimesh.custom_aabb: multimesh.custom_aabb=bounds
	multimesh.visible_instance_count=selected.size()
	if cast_shadow!=selected[0].model.cast_shadow: cast_shadow=selected[0].model.cast_shadow
	for old:Visual in members:
		if is_instance_valid(old) and is_instance_valid(old.model) and not selected.has(old): old.model.show()
	for v:Visual in selected:
		if v.model.visible: v.model.hide()
	members=selected
	last_count=selected.size()
	batch_draws=native_draws-selected.size()+1
	show()
