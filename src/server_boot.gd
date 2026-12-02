extends Node

const CLIENT_MENU_SCENE: String = "res://ui_elements/menu_base.tscn"
const DEFAULT_SERVER_PORT: int = 46690
const DEFAULT_SERVER_NAME: String = "INCOGNITO"

func _ready() -> void:
	var args: PoolStringArray = OS.get_cmdline_user_args()
	if args.has("--incognito-server"):
		_start_dedicated_server(args)
	else:
		call_deferred("_start_client")

func _start_dedicated_server(args: PoolStringArray) -> void:
	var port: int = DEFAULT_SERVER_PORT
	var server_name: String = DEFAULT_SERVER_NAME

	for arg in args:
		if arg.begins_with("--port="):
			port = int(arg.substr(7, arg.length() - 7))
		elif arg.begins_with("--name="):
			server_name = arg.substr(7, arg.length() - 7)

	if port < 1 or port > 65535:
		printerr("INCOGNITO: invalid server port: ", port)
		get_tree().quit(1)
		return

	print("----------------------------------------")
	print("INCOGNITO BOOT")
	print("Mode: dedicated server")
	print("Name: ", server_name)
	print("Port: ", port)
	print("----------------------------------------")
	Connections.createDedicated(port, server_name)

func _start_client() -> void:
	var menu: Node = load(CLIENT_MENU_SCENE).instance()
	var root: Viewport = get_tree().get_root()
	root.add_child(menu)
	get_tree().set_current_scene(menu)
	queue_free()
