class_name QualityTuner
extends Node

## Keeps the board smooth on slow phones. It watches the frame time and lowers the 3D resolution
## step by step (text and buttons stay sharp), then drops shadows. The step it settles on is
## remembered, so the next match starts smooth. Settings > Graphics can fix it by hand.

const STEPS := [1.0, 0.85, 0.72, 0.6, 0.6]
const NO_SHADOWS_FROM := 4
const NO_GLOW_FROM := 2      # on a budget phone glow costs as much as everything else together
const TOO_SLOW_MS := 22.0
const WINDOW := 45          # frames per measurement

var key_light: DirectionalLight3D
var environment: Environment
var step := 0
var _times: Array[float] = []
var _last := 0
var _settle := 60           # frames to ignore while the scene loads


func _ready() -> void:
	get_viewport().mesh_lod_threshold = 2.0
	match SettingsStore.graphics:
		"high":
			_use(0)
		"low":
			_use(3)
		_:
			_use(SettingsStore.auto_quality)


func _exit_tree() -> void:
	get_viewport().scaling_3d_scale = 1.0


func _use(value: int) -> void:
	step = clampi(value, 0, STEPS.size() - 1)
	get_viewport().scaling_3d_scale = STEPS[step]
	if key_light != null:
		key_light.shadow_enabled = step < NO_SHADOWS_FROM
	if environment != null:
		environment.glow_enabled = step < NO_GLOW_FROM


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var ms := (now - _last) / 1000.0
	_last = now
	if SettingsStore.graphics != "auto" or step == STEPS.size() - 1 or DisplayServer.get_name() == "headless":
		return
	if _settle > 0:
		_settle -= 1
		return
	_times.append(ms)
	if _times.size() < WINDOW:
		return
	# The median ignores single hitches, such as a notification or a first-time effect.
	_times.sort()
	var median := _times[WINDOW / 2]
	_times.clear()
	if median > TOO_SLOW_MS:
		_use(step + 1)
		_settle = 20
		SettingsStore.auto_quality = step
		SettingsStore.save_settings()
