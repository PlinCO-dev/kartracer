extends SceneTree
## Settles the rig in the seat and writes the resting bone transforms that driver.py sculpts around.
func _init() -> void:
	var f: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/driver_fit.json"))
	var rig := DriverRig.new()
	var t: float = f.tilt
	rig.setup(f, null, Basis(Vector3(0, 0, 1), Vector3(sin(t), cos(t), 0), Vector3(-cos(t), sin(t), 0)).get_rotation_quaternion())
	for i in f.bones.size():
		var a := rig.at[i]
		var q := rig.ab[i]
		f.bones[i]["rest"] = [a.x, a.y, a.z, q.x, q.y, q.z, q.w]
	f["fore"] = []
	for k in 2:
		f.fore.append([rig.fore[k].x, rig.fore[k].y, rig.fore[k].z])
	FileAccess.open("res://assets/driver_fit.json", FileAccess.WRITE).store_string(JSON.stringify(f))
	print("elbow flex ", rig.info.elbow_min, "  ", rig.at[rig.idx.ForeArmR], " wrist ", rig.at[rig.idx.HandR], " fore ", rig.fore)
	quit()
