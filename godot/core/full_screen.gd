class_name FullScreen
extends RefCounted
## Full screen in the browser and on the desktop. In a browser tools/shell.html does the work, because
## it has to happen inside a tap or a key press: it goes full screen on the first one by itself.

signal changed
var _web: JavaScriptObject
var _heard: JavaScriptObject     # the page keeps no hold on it, so this must

func _init() -> void:
	if OS.has_feature("web"):
		_web = JavaScriptBridge.get_interface("KartScreen")
		if _web:
			_heard = JavaScriptBridge.create_callback(func(_a: Array) -> void: changed.emit())
			_web.changed = _heard
	elif OS.has_feature("template") and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

func on() -> bool:
	if OS.has_feature("web"):
		return _web != null and bool(_web.full())
	return DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]

func toggle() -> void:
	if OS.has_feature("web"):
		if _web: _web.toggle()
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if on() else DisplayServer.WINDOW_MODE_FULLSCREEN)
	changed.emit()
