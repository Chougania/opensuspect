extends YSort

const fade_speed: float = 5.0
var fading_in: bool
var fading_out: bool

func _process(delta: float) -> void:
	if Connections.isDedicatedServer():
		return
	if fading_in:
		modulate.a += delta * fade_speed
		if modulate.a >= 1.0:
			fading_in = false
	if fading_out:
		modulate.a -= delta * fade_speed
		if modulate.a <= 0.0:
			fading_out = false

func _on_FadeTrigger_body_entered(body: Node) -> void:
	_check_fade(body)

func _on_FadeTrigger_body_exited(body: Node) -> void:
	_check_fade(body)

func _check_fade(body: KinematicBody2D) -> void:
	"""Fade the bottom wall in or out if the main player is moving away from or towards it."""
	if body.mainCharacter:
		if body.getLookDirection() == body.LookDirections.DOWN:
			fading_in = false
			fading_out = true
		elif body.getLookDirection() == body.LookDirections.UP:
			fading_in = true
			fading_out = false
