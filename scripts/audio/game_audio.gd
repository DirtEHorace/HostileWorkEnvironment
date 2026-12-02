class_name GameAudio
extends Node

const MATERIAL_DEFAULT := "plastic"
const WORLD_VOICE_COUNT := 24
const UI_VOICE_COUNT := 8
const LOCAL_VOICE_COUNT := 12

var events_played := 0
var _streams: Dictionary = {}
var _last_take: Dictionary = {}
var _world_players: Array[AudioStreamPlayer3D] = []
var _world_cursor := 0
var _recent_impact_times: Array[int] = []
var _ui_players: Array[AudioStreamPlayer] = []
var _local_players: Array[AudioStreamPlayer] = []
var _charge_player: AudioStreamPlayer
var _ambience_player: AudioStreamPlayer
var playback_enabled := true


func _ready() -> void:
	playback_enabled = "--dedicated-server" not in OS.get_cmdline_user_args() and "--dedicated-network-smoke" not in OS.get_cmdline_user_args()
	if not playback_enabled:
		return
	_load_streams()
	_create_players()


func stop_all() -> void:
	for player in get_children():
		if player is AudioStreamPlayer or player is AudioStreamPlayer3D:
			player.stop()
			player.stream = null


func _exit_tree() -> void:
	stop_all()


func _load_streams() -> void:
	_streams = {
		"ui_hover": [preload("res://assets/audio/ui/select_001.ogg")],
		"ui_press": [preload("res://assets/audio/ui/click_001.ogg")],
		"success": [preload("res://assets/audio/ui/confirmation_002.ogg")],
		"full_charge": [preload("res://assets/audio/ui/confirmation_004.ogg")],
		"error": [preload("res://assets/audio/ui/error_001.ogg")],
		"tick": [preload("res://assets/audio/ui/tick_001.ogg")],
		"urgent_tick": [preload("res://assets/audio/ui/tick_004.ogg")],
		"round_start": [preload("res://assets/audio/ui/maximize_006.ogg")],
		"round_end": [preload("res://assets/audio/ui/minimize_004.ogg")],
		"hit": [preload("res://assets/audio/ui/drop_002.ogg")],
		"pickup": [preload("res://assets/audio/foley/cloth1.ogg"), preload("res://assets/audio/foley/cloth2.ogg")],
		"launch": [preload("res://assets/audio/foley/knifeSlice.ogg"), preload("res://assets/audio/foley/drawKnife2.ogg")],
		"metal_launch": [preload("res://assets/audio/foley/metalLatch.ogg")],
		"rpg_launch": [preload("res://assets/audio/foley/rpg_launch.ogg")],
		"saw_rev": [preload("res://assets/audio/foley/saw_rev.ogg")],
		"blower": [preload("res://assets/audio/foley/blower.ogg")],
		"joint_creak": [preload("res://assets/audio/foley/creak_1.ogg"), preload("res://assets/audio/foley/creak_2.ogg"), preload("res://assets/audio/foley/creak_3.ogg")],
		"grip": [preload("res://assets/audio/foley/handle_small_leather.ogg"), preload("res://assets/audio/foley/handle_small_leather_2.ogg")],
		"fitting": [preload("res://assets/audio/foley/metal_click.ogg"), preload("res://assets/audio/foley/metal_pot_1.ogg"), preload("res://assets/audio/foley/metal_pot_2.ogg")],
		"padded_thud": [preload("res://assets/audio/foley/book_place_1.ogg"), preload("res://assets/audio/foley/book_place_2.ogg")],
		"gore": [preload("res://assets/audio/foley/chop.ogg")],
		"charge": [preload("res://assets/audio/foley/charge_loop.ogg")],
		"ambience": [preload("res://assets/audio/ambience/office_hum.ogg")],
		"footstep_carpet": _load_numbered("footstep_carpet", 4),
		"footstep_wood": _load_numbered("footstep_wood", 4),
		"footstep_concrete": _load_numbered("footstep_concrete", 4),
	}
	for material in ["Metal", "Wood", "Soft", "Plate", "Glass"]:
		for tier in ["light", "medium", "heavy"]:
			var source_tier: String = "medium" if material == "Soft" and tier == "light" else tier
			_streams["impact_%s_%s" % [material.to_lower(), tier]] = [
				load("res://assets/audio/impacts/impact%s_%s_000.ogg" % [material, source_tier]),
				load("res://assets/audio/impacts/impact%s_%s_002.ogg" % [material, source_tier]),
			]
	_streams["impact_generic_light"] = [
		preload("res://assets/audio/impacts/impactGeneric_light_000.ogg"),
		preload("res://assets/audio/impacts/impactGeneric_light_002.ogg"),
	]


func _load_numbered(prefix: String, count: int) -> Array[AudioStream]:
	var values: Array[AudioStream] = []
	for index in count:
		values.append(load("res://assets/audio/impacts/%s_%03d.ogg" % [prefix, index]))
	return values


func _create_players() -> void:
	for index in UI_VOICE_COUNT + LOCAL_VOICE_COUNT:
		var player := AudioStreamPlayer.new()
		var is_ui := index < UI_VOICE_COUNT
		player.name = "UIVoice%02d" % index if is_ui else "LocalSFXVoice%02d" % (index - UI_VOICE_COUNT)
		player.bus = &"UI" if is_ui else &"SFX"
		add_child(player)
		if is_ui:
			_ui_players.append(player)
		else:
			_local_players.append(player)
	_charge_player = AudioStreamPlayer.new()
	_charge_player.name = "ChargePlayer"
	_charge_player.bus = &"SFX"
	add_child(_charge_player)
	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.name = "AmbiencePlayer"
	_ambience_player.bus = &"Ambience"
	_ambience_player.volume_db = -16.0
	add_child(_ambience_player)
	for index in WORLD_VOICE_COUNT:
		var player := AudioStreamPlayer3D.new()
		player.name = "WorldVoice%02d" % index
		player.bus = &"SFX"
		player.max_distance = 38.0
		player.unit_size = 6.0
		player.attenuation_filter_cutoff_hz = 9000.0
		add_child(player)
		_world_players.append(player)


func validate_library() -> bool:
	for value in _streams.values():
		for stream in value:
			if not stream:
				return false
	return not _world_players.is_empty()


func set_ambience(active: bool) -> void:
	if not playback_enabled:
		return
	if active and not _ambience_player.playing:
		var stream := (_streams["ambience"][0] as AudioStream).duplicate() as AudioStreamOggVorbis
		stream.loop = true
		_ambience_player.stream = stream
		_ambience_player.play()
	elif not active:
		_ambience_player.stop()


func play_ui(cue: String, volume_db := -5.0, pitch := 1.0) -> void:
	_play_local(_ui_players, cue, volume_db, pitch)


func play_footstep(surface: String, at: Vector3, local := false, sprinting := false) -> void:
	var family := "wood" if surface == "wood" else "concrete" if surface in ["concrete", "tile", "stairs"] else "carpet"
	var cue := "footstep_%s" % family
	var volume := -8.0 if sprinting else -11.0
	if local:
		_play_local(_local_players, cue, volume, randf_range(0.96, 1.04))
	else:
		_play_world(cue, at, volume, randf_range(0.94, 1.06))


func play_jump(at: Vector3, local := false) -> void:
	if local:
		_play_local(_local_players, "pickup", -12.0, randf_range(1.08, 1.16))
	else:
		_play_world("pickup", at, -12.0, randf_range(1.08, 1.16))


func play_land(at: Vector3, surface: String, strength: float, local := false) -> void:
	var family := "wood" if surface == "wood" else "concrete" if surface in ["concrete", "tile", "stairs"] else "carpet"
	var cue := "footstep_%s" % family
	var volume := lerpf(-10.0, -2.0, clampf(strength, 0.0, 1.0))
	if local:
		_play_local(_local_players, cue, volume, randf_range(0.78, 0.9))
	else:
		_play_world(cue, at, volume, randf_range(0.78, 0.9))


func play_pickup(at: Vector3, material: String, local := false) -> void:
	var cue := "fitting" if material == "metal" else ("pickup" if material == "fabric" else "grip")
	if local:
		_play_local(_local_players, cue, -14.0, randf_range(0.97, 1.03))
	else:
		_play_world(cue, at, -14.0, randf_range(0.97, 1.03))


func play_drop(at: Vector3, material: String) -> void:
	play_impact(material, at, 0.2)


func play_part(at: Vector3, spec: Dictionary, release: bool, local: bool) -> void:
	var material := str(spec.material)
	var id := str(spec.id)
	var cue := "grip"
	var db := -19.0
	if release and id == "memo":
		cue = "rpg_launch"
		db = -7.0
	elif id.begins_with("drawer_"):
		cue = "fitting" if release else "joint_creak"
	elif id in ["left_arm", "right_arm"] or material == "plastic":
		cue = "impact_generic_light" if release else "joint_creak"
	elif material == "fabric":
		cue = "pickup"
		db = -26.0 if release else -18.0
	elif release:
		match material:
			"metal": cue = "fitting"
			"ceramic": cue = "impact_plate_light"
			"glass": cue = "impact_glass_light"
			"wood": cue = "impact_wood_light"
	if release and material != "fabric":
		db += clampf(sqrt(float(spec.mass)), 1.0, 4.0)
	var pitch := randf_range(0.97, 1.03)
	if local:
		_play_local(_local_players, cue, db, pitch)
	else:
		_play_world(cue, at, db, pitch)


func play_part_contact(at: Vector3, material: String, surface: String, strength: float) -> void:
	# A yielding surface damps the object's ring, even for a steel or glass part.
	if material == "fabric" or surface in ["carpet", "soft", "fabric"]:
		if _reserve_impact_voice():
			_play_world("padded_thud", at, lerpf(-19.0, -6.0, strength), randf_range(0.91, 1.01))
	else:
		play_impact(material if surface == "hard" else surface, at, strength)


func play_body_contact(at: Vector3, lethal: bool, victim_local: bool) -> void:
	var cue := "impact_soft_heavy" if lethal else "impact_soft_medium"
	if victim_local:
		_play_local(_local_players, cue, -4.0, randf_range(0.95, 1.01))
	else:
		_play_world(cue, at, -4.0, randf_range(0.95, 1.01))


func play_launch(at: Vector3, material: String, charge: float, gore := false, pitch_scale := 1.0) -> void:
	if gore:
		_play_world("gore", at, -2.0, randf_range(0.92, 1.06))
	var cue := "metal_launch" if material == "metal" else "launch"
	_play_world(cue, at, lerpf(-8.0, -1.0, charge), pitch_scale * randf_range(0.94, 1.07))


func _reserve_impact_voice() -> bool:
	var now := Time.get_ticks_msec()
	while not _recent_impact_times.is_empty() and now - _recent_impact_times[0] > 200:
		_recent_impact_times.pop_front()
	if _recent_impact_times.size() >= 6:
		return false
	_recent_impact_times.append(now)
	return true


func play_saw(at: Vector3) -> void:
	_play_world("saw_rev", at, -11, randf_range(0.97, 1.03))


func play_blower(at: Vector3) -> void:
	_play_world("blower", at, -11, randf_range(0.97, 1.03))


func play_impact(material: String, at: Vector3, strength: float) -> void:
	if not _reserve_impact_voice():
		return
	var family := _impact_family(material)
	var tier := "heavy" if strength >= 0.72 else "medium" if strength >= 0.35 else "light"
	var cue := "impact_%s_%s" % [family, tier]
	if not _streams.has(cue):
		cue = "impact_generic_light"
	_play_world(cue, at, lerpf(-11.0, 1.0, clampf(strength, 0.0, 1.0)), randf_range(0.92, 1.08))


func play_damage(at: Vector3, strength: float, lethal: bool, victim_local: bool, attacker_local: bool) -> void:
	play_impact("flesh", at, maxf(strength, 0.35))
	if victim_local:
		_play_local(_local_players, "impact_soft_heavy" if lethal else "impact_soft_medium", -2.0, randf_range(0.92, 1.04))
	if attacker_local:
		play_ui("success" if lethal else "hit", -1.0 if lethal else -5.0, 0.88 if lethal else 1.1)


func play_respawn(local: bool) -> void:
	if local:
		play_ui("round_start", -6.0, 1.15)


func start_charge() -> void:
	if not playback_enabled:
		return
	if _charge_player.playing:
		return
	var stream := (_streams["charge"][0] as AudioStream).duplicate() as AudioStreamOggVorbis
	stream.loop = true
	_charge_player.stream = stream
	_charge_player.volume_db = -12.0
	_charge_player.pitch_scale = 0.72
	_charge_player.play()
	events_played += 1


func update_charge(value: float) -> void:
	if not playback_enabled:
		return
	if _charge_player.playing:
		_charge_player.pitch_scale = lerpf(0.72, 1.35, clampf(value, 0.0, 1.0))
		_charge_player.volume_db = lerpf(-12.0, -5.0, clampf(value, 0.0, 1.0))
		if value > 1.0:
			var overcharge := clampf((value - 1.0) / 0.5, 0.0, 1.0)
			_charge_player.pitch_scale = lerpf(1.35, 1.85, overcharge)
			_charge_player.volume_db = lerpf(-5.0, -3.0, overcharge)


func stop_charge() -> void:
	if not playback_enabled:
		return
	_charge_player.stop()


func _impact_family(material: String) -> String:
	match material:
		"metal": return "metal"
		"wood", "plant": return "wood"
		"soft", "fabric", "flesh": return "soft"
		"ceramic": return "plate"
		"glass": return "glass"
		_: return "generic"


func _play_local(players: Array[AudioStreamPlayer], cue: String, volume_db: float, pitch: float) -> void:
	if not playback_enabled:
		return
	var stream := _choose(cue)
	if not stream:
		return
	var player: AudioStreamPlayer
	for candidate in players:
		if not candidate.playing:
			player = candidate
			break
	# Keep active cues intact rather than replacing their streams at capacity.
	if not player:
		return
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.play()
	events_played += 1


func _play_world(cue: String, at: Vector3, volume_db: float, pitch: float) -> void:
	if not playback_enabled:
		return
	var stream := _choose(cue)
	if not stream or _world_players.is_empty():
		return
	var player: AudioStreamPlayer3D
	for candidate in _world_players:
		if not candidate.playing:
			player = candidate
			break
	if not player:
		player = _world_players[_world_cursor]
		_world_cursor = (_world_cursor + 1) % _world_players.size()
		player.stop()
	player.global_position = at
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.play()
	events_played += 1


func _choose(cue: String) -> AudioStream:
	var options: Array = _streams.get(cue, [])
	if options.size() < 2:
		return options[0] as AudioStream if not options.is_empty() else null
	var index := randi_range(0, options.size() - 1) if not _last_take.has(cue) else (int(_last_take[cue]) + randi_range(1, options.size() - 1)) % options.size()
	_last_take[cue] = index
	return options[index] as AudioStream
