extends RefCounted
## Opt-in analytic contact coverage, one 320x320 float texel per terrain column.
## Four co-centered footprints maximum: STEP=.4 with +/- .11 jitter, columns=.2.
## No sampled low-resolution radial shape, no mip/filter bleed between columns.
const S=preload("res://voxel3d/scale.gd")
const SIDE:=S.SECTOR_VOXELS
var image:=Image.create_empty(SIDE,SIDE,false,Image.FORMAT_RGBAF)
var texture: ImageTexture
var cells: Dictionary={}
var key_cells: Dictionary={}
var revision:=0
var uploaded_revision:=-1
var uploads:=0

func add_record(key: Vector2i, item: Dictionary) -> bool:
	if key_cells.has(key): return false
	var tr: Transform3D=item["shadow_transform"]
	var cell:=S.voxel_at(tr.origin)
	var texel:=cell+Vector2i.ONE*S.VOXEL_HALF
	var diameter:=tr.basis.x.length()
	var height:=roundi((tr.origin.y-0.007)/S.VOXEL_M)
	if not Rect2i(0,0,SIDE,SIDE).has_point(texel) or diameter<=0.0 or diameter>=S.VOXEL_M or height<0 or absf(tr.origin.y-0.007-height*S.VOXEL_M)>0.0001: return false
	var entries: Dictionary=cells.get(cell,{})
	if entries.size()>=4: return false
	for value: Vector2 in entries.values():
		if int(value.y)!=height: return false
	entries[key]=Vector2(diameter,float(height))
	cells[cell]=entries
	key_cells[key]=cell
	write_cell(cell)
	return true

func remove_record(key: Vector2i) -> void:
	if not key_cells.has(key): return
	var cell: Vector2i=key_cells[key]
	key_cells.erase(key)
	var entries: Dictionary=cells[cell]
	entries.erase(key)
	if entries.is_empty(): cells.erase(cell)
	write_cell(cell)

func write_cell(cell: Vector2i) -> void:
	var pixel:=Color(0,0,0,0)
	var entries: Dictionary=cells.get(cell,{})
	var channel:=0
	for value: Vector2 in entries.values():
		# integer part = height in cells; fraction = authored diameter in metres.
		pixel[channel]=value.y+value.x
		channel+=1
	image.set_pixelv(cell+Vector2i.ONE*S.VOXEL_HALF,pixel)
	revision+=1

func flush() -> bool:
	if uploaded_revision==revision: return true
	if texture==null:
		texture=ImageTexture.create_from_image(image)
	else:
		texture.update(image)
	if texture==null: return false
	uploaded_revision=revision
	uploads+=1
	return true

static func alpha_at(encoded: Color, fraction: Vector2) -> float:
	var r: float=(fraction-Vector2(0.5,0.5)).length()*0.4
	var remain:=1.0
	for i: int in range(4):
		var d:=fposmod(encoded[i],1.0)
		if d>0.0: remain*=1.0-0.16*(1.0-smoothstep(0.05,1.0,r/d))
	return 1.0-remain
