extends Control

onready var skeleton: Node2D = $Viewport/Skeleton
onready var characterTexture: TextureRect = $CharacterTexture

# --Public Functions--

# Set the outline shader color
func setOutline(color: Color) -> void:
	if characterTexture.material != null:
		characterTexture.material.set_shader_param("line_color", color)

# Apply config from the appearance public variables to skeleton
func applyFromAppearance() -> void:
	setAppearance(Appearance.currentOutfit, Appearance.currentColors)

# Set config to skeleton from inputted variables
func setAppearance(outfit: Dictionary, colors: Dictionary) -> void:
	var outfitPaths: Dictionary = {}
	for partGroup in outfit:
		if not Appearance.groupCustomization.has(partGroup):
			continue
		var selectedLook: String = str(outfit[partGroup])
		for part in Appearance.groupCustomization[partGroup]:
			if not Appearance.customSpritePaths.has(part) or not Appearance.customSpritePaths[part].has(selectedLook):
				continue
			outfitPaths[part] = Appearance.customSpritePaths[part][selectedLook]
	skeleton.applyAppearance(outfitPaths, colors)

# --Private Functions--
func _ready() -> void:
	# Resolve the ViewportTexture only once its Viewport is in the SceneTree.
	characterTexture.texture = $Viewport.get_texture()
	Appearance.connect("appearanceChanged", self, "applyFromAppearance")
	Appearance.randomizeIfUnset()
