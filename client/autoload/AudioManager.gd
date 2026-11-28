extends Node

## Lightweight procedural SFX synthesizer for tactile feedback across all Heist actions.

const SAMPLE_RATE := 22050
var _players: Array[AudioStreamPlayer] = []
var _next_player_idx: int = 0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for i in range(8):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)


func play_ui_click() -> void:
	_play_tone(640.0, 820.0, 0.055, 0.22)


func play_dice_roll() -> void:
	_play_tone(240.0, 480.0, 0.14, 0.28)


func play_dice_six() -> void:
	_play_tone(523.25, 1046.5, 0.22, 0.34)


func play_token_hop() -> void:
	_play_tone(360.0, 540.0, 0.065, 0.22)


func play_deploy() -> void:
	_play_tone(420.0, 780.0, 0.16, 0.30)


func play_capture() -> void:
	_play_tone(320.0, 110.0, 0.24, 0.38)


func play_loot_pickup() -> void:
	_play_tone(784.0, 1175.0, 0.14, 0.30)


func play_vault_bank() -> void:
	_play_tone(523.25, 1318.5, 0.30, 0.36)


func play_blaster() -> void:
	_play_tone(1200.0, 220.0, 0.18, 0.34)


func play_dynamite() -> void:
	_play_tone(180.0, 55.0, 0.34, 0.42)


func play_shield() -> void:
	_play_tone(440.0, 880.0, 0.18, 0.28)


func play_smoke() -> void:
	_play_tone(280.0, 160.0, 0.22, 0.24)


func play_grand_heist() -> void:
	_play_tone(392.0, 784.0, 0.40, 0.38)


func play_victory() -> void:
	_play_tone(523.25, 1046.5, 0.42, 0.38)


func _play_tone(freq_start: float, freq_end: float, duration: float, gain: float) -> void:
	if DisplayServer.get_name() == "headless" or _players.is_empty():
		return
	if not SettingsStore.sfx_enabled:
		return

	var sample_count := int(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var phase := 0.0
	var volume := gain * SettingsStore.sfx_volume
	for i in range(sample_count):
		var t := float(i) / float(max(1, sample_count - 1))
		var freq := lerpf(freq_start, freq_end, t)
		var env := sin(t * PI)
		phase += TAU * freq / float(SAMPLE_RATE)
		var sample := int(clampf(sin(phase) * env * volume, -1.0, 1.0) * 32767.0)
		data[i * 2] = sample & 0xFF
		data[i * 2 + 1] = (sample >> 8) & 0xFF

	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = data

	var player := _players[_next_player_idx]
	_next_player_idx = (_next_player_idx + 1) % _players.size()
	player.stream = stream
	player.play()
