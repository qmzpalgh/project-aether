class_name ShipAudio
extends Node3D
## Synthesized spatial audio for the ship and station.

const ShuttleFleetControllerScript := preload("res://src/entities/shuttle_fleet_controller.gd")

const RATE := 22050
const SILENT_DB := -60.0

var ship: ShuttleFleetControllerScript = null
var players: Dictionary = {}


func setup(p_ship: ShuttleFleetControllerScript, station: Node3D) -> void:
	ship = p_ship
	var grid := ship.shuttle_grid
	_add(grid, "ReactorHum", Vector3(0.0, 0.0, 4.2), _tone([55.0, 110.0, 165.0], 0.0), 10.0)
	_add(grid, "Thrusters", Vector3(0.0, -0.3, 8.0), _tone([48.0], 0.8), 25.0)
	_add(grid, "FsdWhine", Vector3(-2.4, -0.4, 6.0), _tone([220.0, 331.0], 0.05), 25.0)
	_add(grid, "ThermalAlarm", Vector3(1.9, 0.2, -8.0), _alarm(), 12.0)
	_add(grid, "Weapons", Vector3(0.0, -1.4, -9.8), _zap(), 30.0)
	_add(station, "ConcourseAmbience", Vector3(0.0, -497.0, 3.5), _tone([70.0, 140.0], 0.25), 40.0)
	for id in ["ReactorHum", "ConcourseAmbience", "Thrusters", "FsdWhine"]:
		_play(id)
	ship.weapon_fired.connect(func() -> void: _play("Weapons"))


func _process(_delta: float) -> void:
	if ship == null:
		return
	var thrust := ship.flight_model.get_thrust_utilization() if ship.docking_controller.is_free_flying() else 0.0
	_volume("Thrusters", thrust, -4.0)
	var fsd := 0.0
	if ship.is_in_hyperspace():
		fsd = 1.0
	elif ship.is_supercruising():
		fsd = 0.5
	elif ship.jump.is_active() or ship.supercruise.state == ship.supercruise.State.CHARGING:
		fsd = 0.8
	_volume("FsdWhine", fsd, -8.0)
	var alarm: AudioStreamPlayer3D = players["ThermalAlarm"]
	if ship.ship_systems.thermal.is_warning() and not alarm.playing:
		_play("ThermalAlarm")


func _exit_tree() -> void:
	for id in players:
		if is_instance_valid(players[id]):
			(players[id] as AudioStreamPlayer3D).stop()


func _play(id: String) -> void:
	var p: AudioStreamPlayer3D = players[id]
	if p.is_inside_tree():
		p.play()


func _volume(id: String, level: float, peak_db: float) -> void:
	(players[id] as AudioStreamPlayer3D).volume_db = lerpf(SILENT_DB, peak_db, sqrt(clampf(level, 0.0, 1.0)))


func _add(parent: Node3D, id: String, pos: Vector3, stream: AudioStreamWAV, range_m: float) -> void:
	var p := AudioStreamPlayer3D.new()
	p.name = "Audio_%s" % id
	p.stream = stream
	p.position = pos
	p.unit_size = 4.0
	p.max_distance = range_m
	p.volume_db = -12.0
	parent.add_child(p)
	players[id] = p


## One-second seamless loop of harmonics plus filtered noise.
static func _tone(freqs: Array, noise: float) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var smooth := 0.0
	var samples := PackedFloat32Array()
	for k in range(RATE):
		var t := float(k) / RATE
		var v := 0.0
		for i in range(freqs.size()):
			v += sin(TAU * roundf(freqs[i]) * t) / (i + 1.0)
		smooth = lerpf(smooth, rng.randf_range(-1.0, 1.0), 0.12)
		# Fade the noise at the seam so the loop is click-free.
		var seam := clampf(minf(t, 1.0 - t) * 40.0, 0.0, 1.0)
		samples.append(v * 0.25 * (1.0 - noise) + smooth * noise * 1.4 * seam)
	return _wav(samples, true)


static func _alarm() -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	for k in range(RATE / 2):
		var t := float(k) / RATE
		samples.append(0.4 * sin(TAU * (880.0 if t < 0.2 else 660.0) * t) * clampf((0.5 - t) * 10.0, 0.0, 1.0))
	return _wav(samples, false)


static func _zap() -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	for k in range(RATE / 8):
		var t := float(k) / RATE
		samples.append(0.6 * sin(TAU * (1400.0 - 6000.0 * t) * t) * exp(-t * 28.0))
	return _wav(samples, false)


static func _wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for k in range(samples.size()):
		data.encode_s16(k * 2, int(clampf(samples[k], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = samples.size()
	return w
