extends Sprite

onready var skeleton: Node2D = $Viewport/Skeleton

var currentOutfit: Dictionary
var currentColors: Dictionary

func _ready() -> void:
	# A ViewportTexture serialized in the scene can be resolved before the
	# Viewport enters the SceneTree. Assign the texture after entering the tree.
	texture = $Viewport.get_texture()

# Apply the config to the skeleton
func applyConfig(outfit: Dictionary, colors: Dictionary) -> void:
	currentOutfit = outfit
	currentColors = colors
	var outfitPaths: Dictionary = {}
	for partGroup in currentOutfit:
		if not Appearance.groupCustomization.has(partGroup):
			continue
		var selectedLook: String = str(currentOutfit[partGroup])
		for part in Appearance.groupCustomization[partGroup]:
			if not Appearance.customSpritePaths.has(part) or not Appearance.customSpritePaths[part].has(selectedLook):
				continue
			outfitPaths[part] = Appearance.customSpritePaths[part][selectedLook]

	skeleton.applyAppearance(outfitPaths, currentColors)
