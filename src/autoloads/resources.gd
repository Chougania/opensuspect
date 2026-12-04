extends Node

const SPECIAL_CHARS = "[^A-Za-z0-9_]+"
const RESOURCE_NAME_KEY = "name"
const RESOURCE_PATH_KEY = "path"
const IMPORT_TYPE = "import"

# --Public Functions--

# Returns a dictionary of all resources from a given directory dictionary.
func list(directories: Dictionary, types: Array) -> Dictionary:
	var resources: Dictionary = {}
	for folder in directories:
		var files: Array = _listFilesInDirectory(directories[folder], types)
		resources[folder] = _filesToDictionary(files, directories[folder])
	return resources

func listDirectory(directory: String, types: Array) -> Dictionary:
	var files: Array = _listFilesInDirectory(directory, types)
	return _filesToDictionary(files, directory)

func getPath(resource: String, namespace: String, directories: Dictionary, types: Array) -> String:
	var resources: Dictionary = list(directories, types)
	if not resources.has(namespace):
		return ""
	var wantedResource = formatString(resource)
	for file in resources[namespace].keys():
		if file == wantedResource:
			return resources[namespace][file]["path"]
	return ""

func getRandom(namespace: String, directories: Dictionary, types: Array) -> Dictionary:
	var resources: Dictionary = list(directories, types)
	if not resources.has(namespace) or resources[namespace].empty():
		return {}
	var files: Array = resources[namespace].keys()
	var chosenFile = files[randi() % files.size()]
	return {chosenFile: resources[namespace][chosenFile]}

func getRandomOfEach(directories: Dictionary, types: Array) -> Dictionary:
	var output: Dictionary = {}
	for namespace in directories:
		output[namespace] = getRandom(namespace, directories, types)
	return output

func formatString(value: String) -> String:
	var regex = RegEx.new()
	regex.compile(SPECIAL_CHARS)
	for regex_match in regex.search_all(value):
		value = value.replace(regex_match.get_string(), "_")
	return value

func cleanString(value: String) -> String:
	var regex = RegEx.new()
	regex.compile(SPECIAL_CHARS)
	for regex_match in regex.search_all(value):
		value = value.replace(regex_match.get_string(), "")
	return value

# --Private Functions--
func _ready() -> void:
	randomize()

func _listFilesInDirectory(path: String, types: Array) -> Array:
	var files: Array = []
	var dir = Directory.new()
	var error = dir.open(path)
	if error != OK:
		push_warning("INCOGNITO: unable to open resource directory: " + path)
		return files
	dir.list_dir_begin()
	while true:
		var file: String = dir.get_next()
		if file == "":
			break
		if file == "." or file == "..":
			continue
		if file.get_extension() == IMPORT_TYPE:
			file = file.rstrip(".import")
			if _matchFileType(file, types):
				files.append(file)
		elif file.get_extension() in types:
			files.append(file)
	dir.list_dir_end()
	return files

func _matchFileType(file: String, types: Array) -> bool:
	for type in types:
		var normalizedType = cleanString(str(type))
		if file.get_extension() == normalizedType:
			return true
	return false

func _filesToDictionary(files: Array, path: String) -> Dictionary:
	var output: Dictionary = {}
	for file in files:
		var fileName = file.get_basename()
		var resource: Dictionary = {}
		var resourceName: String = formatString(fileName)
		resource[RESOURCE_NAME_KEY] = resourceName
		resource[RESOURCE_PATH_KEY] = path + "/" + file
		output[resourceName] = resource
	return output
