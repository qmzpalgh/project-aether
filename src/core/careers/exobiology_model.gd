class_name ExobiologyModel
extends RefCounted
## Deterministic biological hotspots, colony lattice, and the three-sample genetic survey.

const Vector3dScript := preload("res://src/core/math/vector3d.gd")

const GENERA := ["Lithomoss", "Frostbulb", "Siltfern", "Aurcap", "Glasswort"]
const HOTSPOTS := 8
const HOTSPOT_RADIUS_M := 40000.0
const LATTICE_M := 120.0
const FILL := 0.3
const SAMPLES_NEEDED := 3
const MIN_SPACING_M := 100.0
const GENUS_VALUE := 15000


class Colony extends RefCounted:
	var id: int = 0
	var genus: String = ""
	## Unit direction from the body centre.
	var direction: Vector3dScript = null


var radius_m: float = 1.0
var body_seed: int = 0
var hotspots: Array[Vector3] = []
var genus_by_hotspot: Array[String] = []

var active_genus: String = ""
var samples: Array[Vector3dScript] = []
var completed: Dictionary = {}
var last_message: String = ""


static func create(p_radius_m: float, p_seed: int) -> ExobiologyModel:
	var m := new()
	m.radius_m = p_radius_m
	m.body_seed = p_seed
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([p_seed, "bio"])
	for k in range(HOTSPOTS):
		m.hotspots.append(Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized())
		m.genus_by_hotspot.append(GENERA[rng.randi() % GENERA.size()])
	return m


## Hotspot containing a body-relative direction, or -1.
func find_hotspot(dir: Vector3dScript) -> int:
	for k in range(hotspots.size()):
		var h := Vector3dScript.from_vector3(hotspots[k]).normalized()
		if dir.sub(h).length() * radius_m <= HOTSPOT_RADIUS_M:
			return k
	return -1


func get_nearest_hotspot(dir: Vector3dScript) -> int:
	var best := 0
	var best_dot := -2.0
	for k in range(hotspots.size()):
		var d := hotspots[k].dot(dir.to_vector3())
		if d > best_dot:
			best = k
			best_dot = d
	return best


## Colonies within `range_m` (along the surface) of a direction. Lattice cells live on the cube-sphere tangent
## coordinates of the hotspot, so the layout is stable no matter where it is queried from.
func get_colonies_near(dir: Vector3dScript, range_m: float) -> Array[Colony]:
	var out: Array[Colony] = []
	var k := find_hotspot(dir)
	if k < 0:
		return out
	var n := Vector3dScript.from_vector3(hotspots[k]).normalized()
	var pole := Vector3dScript.new(0.0, 1.0, 0.0) if absf(n.y) < 0.9 else Vector3dScript.new(1.0, 0.0, 0.0)
	var east := pole.cross(n).normalized()
	var north := n.cross(east)
	var scale := radius_m / n.dot(dir)
	var u := dir.dot(east) * scale
	var v := dir.dot(north) * scale
	var reach := ceili(range_m / LATTICE_M) + 1
	var ci := floori(u / LATTICE_M)
	var cj := floori(v / LATTICE_M)
	for dj in range(-reach, reach + 1):
		for di in range(-reach, reach + 1):
			var i := ci + di
			var j := cj + dj
			var h := hash([body_seed, k, i, j])
			if float(h % 1000) / 1000.0 >= FILL:
				continue
			var ou := (float((h >> 10) % 100) / 100.0 - 0.5) * LATTICE_M * 0.5
			var ov := (float((h >> 17) % 100) / 100.0 - 0.5) * LATTICE_M * 0.5
			var cu := (i + 0.5) * LATTICE_M + ou
			var cv := (j + 0.5) * LATTICE_M + ov
			if (cu - u) * (cu - u) + (cv - v) * (cv - v) > range_m * range_m:
				continue
			var c := Colony.new()
			c.id = h
			c.genus = genus_by_hotspot[k]
			c.direction = n.mul_scalar(radius_m).add(east.mul_scalar(cu)).add(north.mul_scalar(cv)).normalized()
			out.append(c)
	return out


## Samples a colony. Returns true when the sample counted.
func sample(genus: String, position: Vector3dScript) -> bool:
	if completed.has(genus):
		last_message = "%s ALREADY CATALOGUED" % genus.to_upper()
		return false
	if genus != active_genus:
		active_genus = genus
		samples.clear()
	for s in samples:
		if s.distance_to(position) < MIN_SPACING_M:
			last_message = "TOO CLOSE: NEED %d m DIVERSITY" % int(MIN_SPACING_M)
			return false
	samples.append(position.duplicate())
	last_message = "%s SAMPLE %d/%d" % [genus.to_upper(), samples.size(), SAMPLES_NEEDED]
	if samples.size() >= SAMPLES_NEEDED:
		completed[genus] = true
		samples.clear()
		active_genus = ""
		last_message = "%s CATALOGUED" % genus.to_upper()
	return true
