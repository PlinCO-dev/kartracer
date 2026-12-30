class_name Keep
## The player's own small files: dials, options, best laps. Tests (godot -s ...) keep theirs in memory, so they
## never read or change the player's.

static var _box := {}

static func testing() -> bool:
	return Engine.get_main_loop().get_script() != null

static func read(name: String) -> String:
	if testing():
		return _box.get(name, "")
	var at := "user://%s.json" % name
	return FileAccess.get_file_as_string(at) if FileAccess.file_exists(at) else ""

static func write(name: String, text: String) -> void:
	if testing():
		_box[name] = text
		return
	var f := FileAccess.open("user://%s.json" % name, FileAccess.WRITE)
	if f:
		f.store_string(text)

static func read_all(name: String) -> Dictionary:
	var t := read(name)
	var d: Variant = JSON.parse_string(t) if t != "" else null
	return d if d is Dictionary else {}

static func write_all(name: String, d: Dictionary) -> void:
	write(name, JSON.stringify(d))
