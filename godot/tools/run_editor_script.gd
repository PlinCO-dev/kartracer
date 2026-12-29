extends SceneTree
## Runs an EditorScript from the command line, which --script cannot do by itself. --editor is
## needed because the engine only creates EditorScripts in editor mode.
##   godot --headless --editor --path godot --script res://tools/run_editor_script.gd -- res://tools/some_script.gd
## Exits with 1 if the script does not load or sets its `failed` variable.


func _initialize() -> void:
	_run_when_ready()


func _run_when_ready() -> void:
	# The editor first looks through the project; textures cannot be imported before that is done.
	await process_frame
	var files := EditorInterface.get_resource_filesystem()
	while files.is_scanning() or files.get_filesystem() == null:
		await process_frame
	await process_frame

	quit(1)  # stands if the script breaks off half way
	var args := OS.get_cmdline_user_args()
	var script := load(args[0]) as GDScript if args.size() else null
	if script == null or not script.can_instantiate():
		push_error("usage: --script res://tools/run_editor_script.gd -- res://tools/<editor script>.gd")
		return
	var job: Object = script.new()
	job.call("_run")
	if not job.get("failed"):
		quit(0)
