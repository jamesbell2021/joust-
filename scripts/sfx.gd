extends Node
## Autoload. Every sound is synthesised at boot (square waves + noise), so the
## project ships with zero audio assets and a consistent retro arcade voice.

const RATE := 22050

var listener: Node3D
var _streams := {}
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _music: AudioStreamPlayer
## Recorded-style voice lines (synthesised by tools/voices.py): a random
## variant plays each time so twenty knights don't all grunt identically.
var _variants := {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	_load_variants()
	_streams = {
		"flap": _wav(_tone(0.09, 320.0, 140.0, false, 0.85, 5.0)),
		"clash": _wav(_tone(0.28, 1400.0, 500.0, true, 0.35, 6.0)),
		"kill": _wav(_seq([[660.0, 0.07], [520.0, 0.07], [390.0, 0.07], [260.0, 0.07], [130.0, 0.2]], true)),
		"egg": _wav(_seq([[660.0, 0.05], [880.0, 0.05], [1320.0, 0.1]], true)),
		"hatch": _wav(_tone(0.35, 200.0, 900.0, true, 0.1, 2.0)),
		"lava": _wav(_tone(0.6, 160.0, 40.0, false, 0.9, 3.0)),
		"field": _wav(_tone(0.18, 900.0, 300.0, false, 0.2, 5.0)),
		"troll": _wav(_tone(0.8, 70.0, 45.0, true, 0.35, 1.2)),
		"ui": _wav(_tone(0.05, 880.0, 880.0, true, 0.0, 8.0)),
		"wave": _wav(_seq([[392.0, 0.1], [523.0, 0.1], [659.0, 0.1], [784.0, 0.25]], true)),
		"prize": _wav(_seq([[523.0, 0.05], [659.0, 0.05], [784.0, 0.05], [1047.0, 0.05], [1319.0, 0.12]], true)),
		"bank": _wav(_seq([[784.0, 0.06], [988.0, 0.06], [1175.0, 0.06], [1568.0, 0.2]], false)),
		"shield": _wav(_tone(0.3, 300.0, 1200.0, false, 0.15, 3.0)),
		"jingle": _wav(_seq([[1568.0, 0.07], [2093.0, 0.07], [1568.0, 0.07], [2093.0, 0.07], [1568.0, 0.07], [2093.0, 0.12]], false)),
		"hoho": _wav(_seq([[196.0, 0.16], [165.0, 0.16], [131.0, 0.3]], true)),
		"burn": _wav(_tone(0.9, 900.0, 300.0, false, 0.92, 2.5)),
		"crown": _wav(_seq([[784.0, 0.08], [1047.0, 0.08], [1319.0, 0.08], [1568.0, 0.3]], true)),
		"over": _wav(_seq([[523.0, 0.15], [392.0, 0.15], [330.0, 0.15], [262.0, 0.4]], true)),
	}

func _load_variants() -> void:
	for spec in [["oof", 5], ["aargh", 2]]:
		var list := []
		for i in spec[1]:
			var path := "res://sfx/%s_%d.ogg" % [spec[0], i + 1]
			if ResourceLoader.exists(path):
				list.append(load(path))
		if not list.is_empty():
			_variants[spec[0]] = list

## Music, all composed in tools/compose.py:
##   "menu"        menu + lobby
##   "match"       in a match
##   "match_xmas"  in a match with the Christmas theme on
##   ""            silence
## A matching .mp3 / .ogg in music/ replaces a track, so your own music
## drops straight in (e.g. music/menu.mp3).
const MUSIC_DB := {"menu": -9.0, "match": -15.0, "match_xmas": -14.0}

var _track := ""

func set_music(track: String) -> void:
	if _music == null:
		_music = AudioStreamPlayer.new()
		_music.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_music)
	if track == _track:
		return
	_track = track
	_music.stop()
	if track == "":
		return
	var stream: AudioStream = null
	for ext in ["mp3", "ogg"]:
		var path := "res://music/%s.%s" % [track, ext]
		if ResourceLoader.exists(path):
			stream = load(path)
			break
	if stream == null:
		return
	stream.set("loop", true)
	_music.stream = stream
	_music.volume_db = MUSIC_DB.get(track, -12.0)
	_music.play()

## pos = null plays flat (UI). With a position, volume falls off by distance
## to the camera: cheaper than a pool of AudioStreamPlayer3D nodes.
func play(sound: String, pos: Variant = null, volume_db: float = 0.0) -> void:
	if _variants.has(sound):
		var pick: Array = _variants[sound]
		_streams[sound] = pick[randi() % pick.size()]
	if not _streams.has(sound):
		return
	var vol := volume_db - 8.0
	if pos != null and listener != null and is_instance_valid(listener):
		var d: float = listener.global_position.distance_to(pos)
		if d > 70.0:
			return
		vol -= d * 0.45
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = _streams[sound]
	p.volume_db = vol
	p.pitch_scale = randf_range(0.94, 1.06)
	p.play()

func _tone(dur: float, f0: float, f1: float, square: bool, noise: float, decay: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var u := float(i) / n
		phase += TAU * lerpf(f0, f1, u) / RATE
		var s := sin(phase)
		if square:
			s = 0.6 * signf(s)
		s = lerpf(s, randf() * 2.0 - 1.0, noise)
		out[i] = s * exp(-decay * u) * minf(1.0, i / 60.0)
	return out

func _seq(notes: Array, square: bool) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for note in notes:
		out.append_array(_tone(note[1], note[0], note[0], square, 0.0, 2.5))
	return out

func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	return w
