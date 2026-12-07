extends PistolViewmodel
## First-person view of a modded gun. Same machinery as the game's pistol/shotgun/rifle views
## (AnimationTree, aim, sway, muzzle flash, smoke, reload, holster); only the model and clips
## come from the mod. Created by hood.weapons for every player.

var gun_id: StringName
var clips := {}                     # idle walk fire reload draw aim_start aim_idle aim_fire -> PackedScene
var arms_scene: PackedScene         # arms rig (+ mesh) the clips animate
var gun_scene: PackedScene          # the gun, attached to `attach_bone` of the arms
var gun_albedo_path := ""           # res:// path load() can resolve (see hood.assets.publish)
var attach_bone := "hand_item_r"
var gun_offset := Transform3D.IDENTITY
var muzzle_point := Vector3.INF            # barrel tip in the gun skeleton's space (INF = automatic)
var model_offset := Transform3D.IDENTITY   # extra tweak after the automatic framing
var _cam_skel: Skeleton3D
var _cam_bone := -1
var _cam_rot := Basis.IDENTITY
var _hand_bones: Array[int] = []
var _facing_known := false
var align_to: Node3D                # the game's view it replaces (copied tuning / position)



func _weapon_id() -> StringName:
	return gun_id


func _clip_files() -> Dictionary:
	return clips


func _model_scene() -> PackedScene:
	return arms_scene


func _gun_albedo() -> String:
	return gun_albedo_path


func _ensure_model() -> void:
	_model = get_node_or_null(^"Model") as Node3D
	if _model != null:
		return
	_model = arms_scene.instantiate() as Node3D
	_model.name = "Model"
	add_child(_model)
	for node in _model.find_children("*", "Camera3D", true, false):
		(node as Camera3D).current = false
		node.queue_free()
	var arms := _skeleton_with(_model, attach_bone)
	if arms != null and gun_scene != null:
		var mount := BoneAttachment3D.new()
		mount.name = "GunMount"
		arms.add_child(mount)
		mount.bone_name = attach_bone
		var gun := gun_scene.instantiate() as Node3D
		gun.name = "Gun"
		gun.transform = gun_offset
		mount.add_child(gun)
		_mount_muzzle_on(gun)
	_frame_like_game()


## Puts the Muzzle marker at the tip of the barrel: the far end of the gun's longest axis
## (or `muzzle_point`, in the gun skeleton's space, when the mod gives one), on the "Main" bone.
func _mount_muzzle_on(gun: Node3D) -> void:
	var skel := _skeleton_with(gun, String(GUN_BONE))
	if skel == null:
		return
	var tip := muzzle_point
	var axis := Vector3.ZERO
	if tip == Vector3.INF:
		var box := AABB()
		var first := true
		for node in skel.find_children("*", "MeshInstance3D", true, false):
			var mi := node as MeshInstance3D
			var b: AABB = (skel.global_transform.affine_inverse() * mi.global_transform) * mi.get_aabb()
			box = b if first else box.merge(b)
			first = false
		if first:
			return
		var i := box.get_longest_axis_index()
		axis = Vector3.ZERO
		axis[i] = 1.0
		tip = box.get_center()
		tip[i] = box.end[i]
	else:
		axis = Vector3(1, 0, 0)
	var bone := skel.find_bone(String(GUN_BONE))
	var mount := BoneAttachment3D.new()
	mount.name = "MuzzleMount"
	skel.add_child(mount)
	mount.bone_name = String(GUN_BONE)
	var marker := Marker3D.new()
	marker.name = "Muzzle"
	marker.gizmo_extents = 0.08
	mount.add_child(marker)
	var up := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.9 else Vector3.BACK
	var in_skel := Transform3D(Basis.looking_at(axis, up), tip)
	marker.transform = skel.get_bone_global_rest(bone).affine_inverse() * in_skel
	_muzzle_marker = marker


## Frames the arms like an FPS rig expects: the rig's "camera" bone sits on the player's eye and the
## model is turned so the animated hands are in front (FBX rigs often face +Z or +X, Godot cameras
## look down -Z). The facing is measured on the first animated frame. view_offset fine-tunes it.
func _frame_like_game() -> void:
	var skel := _skeleton_with(_model, "camera")
	if skel == null:
		print("[ModLoader] %s: arms rig has no 'camera' bone, using the model as-is" % gun_id)
		_model.transform = model_offset
		return
	_cam_skel = skel
	_cam_bone = skel.find_bone("camera")
	for bone_name in ["hand_r", "hand_l", "hand.R", "hand.L", "hand_item_r"]:
		var i := skel.find_bone(bone_name)
		if i >= 0:
			_hand_bones.append(i)
	_pin_camera()


func _process(delta: float) -> void:
	super._process(delta)
	_pin_camera()


## Keeps the rig's animated camera bone on the player's eye, so the clips look as authored.
func _pin_camera() -> void:
	if _cam_skel == null or _cam_bone < 0 or _model == null or not is_instance_valid(_cam_skel):
		return
	var model_to_skel := _model.global_transform.affine_inverse() * _cam_skel.global_transform
	var eye: Vector3 = model_to_skel * _cam_skel.get_bone_global_pose(_cam_bone).origin
	if not _facing_known and not _hand_bones.is_empty():
		var hands := Vector3.ZERO
		var rest_hands := Vector3.ZERO
		for i in _hand_bones:
			hands += model_to_skel * _cam_skel.get_bone_global_pose(i).origin
			rest_hands += model_to_skel * _cam_skel.get_bone_global_rest(i).origin
		if hands.distance_to(rest_hands) > 0.01:   # an animation is driving the arms now
			var fwd := hands / _hand_bones.size() - eye
			fwd.y = 0.0
			if fwd.length() > 0.0001:
				_cam_rot = Basis.looking_at(fwd.normalized(), Vector3.UP).inverse()
				_facing_known = true
				print("[ModLoader] %s: arms framed on the rig camera (rig forward %s)" % [gun_id, fwd.normalized()])
	_model.transform = model_offset * Transform3D(_cam_rot, -(_cam_rot * eye))


static func _skeleton_with(root: Node, bone_name: String) -> Skeleton3D:
	if root == null:
		return null
	for node in root.find_children("*", "Skeleton3D", true, false):
		if (node as Skeleton3D).find_bone(bone_name) >= 0:
			return node
	return null
