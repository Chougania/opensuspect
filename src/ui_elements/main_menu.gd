extends Control

# --Variables--
enum MenuType {MAIN, JOIN, CREATE, SERVER, PUBLIC_GAMES}
const LOBBY_API = "http://incognito-game.duckdns.org:12501"
const DEFAULT_GAME_HOST = "incognito-game.duckdns.org"
const DEFAULT_GAME_PORT = 46690

var menu: int
var pending_action: String = ""
var pending_room: Dictionary = {}

onready var mainMenu: Control = $MainMenu
onready var joinMenu: Control = $Join
onready var createMenu: Control = $Create
onready var serverMenu: Control = $Server
onready var publicGamesMenu: Control = $PublicGames
onready var character = $MainMenu/CenterCharacter/MenuCharacter
onready var infoLabel: Label = $Bottom/HBox/Info
var lobbyRequest: HTTPRequest
var roomCodeDialog: AcceptDialog

func _ready() -> void:
	character.setOutline(Color("#E6E2DD"))
	roomCodeDialog = AcceptDialog.new()
	roomCodeDialog.window_title = "Lobby privé"
	add_child(roomCodeDialog)
	lobbyRequest = HTTPRequest.new()
	lobbyRequest.name = "LobbyRequest"
	add_child(lobbyRequest)
	lobbyRequest.connect("request_completed", self, "_on_lobby_request_completed")
	menu = MenuType.MAIN
	setVisibleMenu(menu)

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_accept"):
		joinEvent(menu)
	if event.is_action_pressed("ui_cancel"):
		menu = MenuType.MAIN
		setVisibleMenu(menu)

func _on_Back_pressed() -> void:
	menu = MenuType.MAIN
	setVisibleMenu(menu)

func _on_GameJoinButton_pressed() -> void:
	menu = MenuType.JOIN
	setVisibleMenu(menu)

func _on_GameCreateButton_pressed() -> void:
	menu = MenuType.CREATE
	setVisibleMenu(menu)

func _on_PublicGamesButton_pressed() -> void:
	menu = MenuType.PUBLIC_GAMES
	setVisibleMenu(menu)
	refreshPublicGames()

func _on_ServerStartButton_pressed() -> void:
	menu = MenuType.SERVER
	setVisibleMenu(menu)

func _on_AppQuitButton_pressed() -> void:
	get_tree().quit()

func setVisibleMenu(menuType: int) -> void:
	hideMenus()
	match menuType:
		MenuType.MAIN: mainMenu.visible = true
		MenuType.JOIN: joinMenu.visible = true
		MenuType.CREATE: createMenu.visible = true
		MenuType.SERVER: serverMenu.visible = true
		MenuType.PUBLIC_GAMES: publicGamesMenu.visible = true
		_: assert(false, "Unreachable")

func hideMenus() -> void:
	mainMenu.visible = false
	joinMenu.visible = false
	createMenu.visible = false
	serverMenu.visible = false
	publicGamesMenu.visible = false

func _set_status(message: String) -> void:
	infoLabel.text = message
	print("INCOGNITO: ", message)

func _request_json(path: String, method: int, data: Dictionary = {}) -> void:
	if lobbyRequest.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		_set_status("A request is already in progress.")
		return
	var headers = PoolStringArray(["Content-Type: application/json"])
	var body = ""
	if method == HTTPClient.METHOD_POST:
		body = JSON.print(data)
	var error = lobbyRequest.request(LOBBY_API + path, headers, false, method, body)
	if error != OK:
		_set_status("Cannot contact the lobby service (error %s)." % error)

# -- Join flow --
func joinGame() -> void:
	var nameField: LineEdit = $Join/Name
	var serverField: LineEdit = $Join/Address
	var playerName = nameField.text.strip_edges()
	var address = serverField.text.strip_edges()
	if playerName == "" or address == "":
		_set_status("Enter your player name and a server address or room code.")
		return
	if address.length() == 6:
		pending_action = "join_code"
		_request_json("/api/rooms/" + address.to_upper(), HTTPClient.METHOD_GET)
		return
	var port = DEFAULT_GAME_PORT
	var cut_pos = address.find(":")
	if cut_pos != -1:
		port = int(address.right(cut_pos))
		address = address.left(cut_pos)
	if address == "" or port < 1 or port > 65535:
		_set_status("Invalid server address.")
		return
	Connections.joinGame(address, port, playerName)

func createGame() -> void:
	var playerName = $Create/Name.text.strip_edges()
	if playerName == "":
		_set_status("Enter your player name.")
		return
	var lobbyName = "Lobby de " + playerName
	pending_action = "create"
	_set_status("Creating your lobby on the Raspberry Pi...")
	_request_json("/api/rooms", HTTPClient.METHOD_POST, {
		"name": lobbyName,
		"public": $Create/Public.is_pressed()
	})

func refreshPublicGames() -> void:
	_set_status("Loading public games...")
	pending_action = "list"
	_request_json("/api/rooms", HTTPClient.METHOD_GET)

func _on_lobby_request_completed(result: int, response_code: int, _headers: PoolStringArray, body: PoolByteArray) -> void:
	var parsed = JSON.parse(body.get_string_from_utf8())
	var data = parsed.result if parsed.error == OK and typeof(parsed.result) == TYPE_DICTIONARY else {}
	var action = pending_action
	pending_action = ""
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		var reason = str(data.get("error", "HTTP %s" % response_code))
		_set_status("Lobby service error: " + reason)
		if action == "list":
			$PublicGames/Status.text = "Unable to load public games: " + reason
		return
	match action:
		"create":
			var code = str(data.get("code", ""))
			var host = str(data.get("host", DEFAULT_GAME_HOST))
			var port = int(data.get("port", 0))
			var lobbyName = str(data.get("name", "Lobby INCOGNITO"))
			var isPublic = bool(data.get("public", true))
			if code == "" or port < 1:
				_set_status("The lobby service returned incomplete room details.")
				return
			if isPublic:
				_set_status(lobbyName + " créé. Connexion en cours...")
			else:
				_set_status(lobbyName + " privé créé. Code : " + code)
				roomCodeDialog.dialog_text = lobbyName + " est prêt !\n\nCode d'accès : %s\n\nCommunique ce code à tes amis. Tu vas rejoindre le lobby comme joueur n°1." % code
				roomCodeDialog.popup_centered()
			print("INCOGNITO ROOM CODE: ", code)
			Connections.joinGame(host, port, $Create/Name.text.strip_edges())
		"join_code":
			_join_room_data(data)
		"list":
			_render_public_games(data.get("rooms", []))

func _join_room_data(data: Dictionary) -> void:
	var host = str(data.get("host", DEFAULT_GAME_HOST))
	var port = int(data.get("port", 0))
	var playerName = $Join/Name.text.strip_edges()
	if playerName == "" or port < 1 or port > 65535:
		_set_status("Invalid room information.")
		return
	Connections.joinGame(host, port, playerName)

func _render_public_games(rooms: Array) -> void:
	var list: VBoxContainer = $PublicGames/Rooms
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	if rooms.empty():
		$PublicGames/Status.text = "No public games are currently available."
		_set_status("No public games.")
		return
	$PublicGames/Status.text = "%d public game(s) available." % rooms.size()
	for room in rooms:
		if typeof(room) != TYPE_DICTIONARY:
			continue
		var row = HBoxContainer.new()
		var label = Label.new()
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		label.text = "%s   [%s]   up to %s players" % [
			str(room.get("name", "INCOGNITO")),
			str(room.get("code", "------")),
			str(room.get("players_max", 20))
		]
		row.add_child(label)
		var joinButton = Button.new()
		joinButton.text = "Join"
		joinButton.connect("pressed", self, "_on_public_room_pressed", [room])
		row.add_child(joinButton)
		list.add_child(row)
	_set_status("Public games refreshed.")

func _on_public_room_pressed(room: Dictionary) -> void:
	pending_room = room
	var code = str(room.get("code", ""))
	pending_action = "join_code"
	_request_json("/api/rooms/" + code, HTTPClient.METHOD_GET)

func createDedicated() -> void:
	var port = int($Server/Port.text)
	var name = $Server/Name.text.strip_edges()
	if name == "" or port < 1 or port > 65535:
		return
	Connections.createDedicated(port, name)

func joinEvent(menuType: int) -> void:
	match menuType:
		MenuType.MAIN:
			menu = MenuType.JOIN
			setVisibleMenu(menu)
		MenuType.JOIN:
			joinGame()
		MenuType.CREATE:
			createGame()
		MenuType.SERVER:
			createDedicated()

# --Signal Functions--
func _on_Join_pressed() -> void:
	joinEvent(menu)

func _on_Create_pressed() -> void:
	joinEvent(menu)

func _on_Server_pressed() -> void:
	joinEvent(menu)

func _on_Player_pressed():
	Appearance.randomizeConfig()

func _on_Character_mouse_entered():
	character.setOutline(Color("#DB2921"))

func _on_Character_mouse_exited():
	character.setOutline(Color("#E6E2DD"))

func _on_Appearance_pressed():
	Scenes.overlay("res://ui_elements/appearance/appearance_editor.tscn")

func _on_Settings_pressed():
	Scenes.overlay("res://ui_elements/settings.tscn")

func _on_Quit_pressed():
	Scenes.back()
