class_name HullCatalog
extends RefCounted
## Small / Medium / Large hull definitions.

const ORDER := ["wren", "heron", "albatross"]
const HULLS := {
	"wren": {
		"name": "Wren", "size": "Small", "price": 0, "dry_mass": 42.0, "ref_mass": 58.0, "tank": 16.0,
		"max_jump_fuel": 4.0, "thrust": 1.0, "crew": 1, "cargo": 1, "shield": 1.0, "half_width": 3.4,
		"rooms": [],
	},
	"heron": {
		"name": "Heron", "size": "Medium", "price": 48000, "dry_mass": 90.0, "ref_mass": 122.0, "tank": 32.0,
		"max_jump_fuel": 5.0, "thrust": 0.85, "crew": 2, "cargo": 2, "shield": 1.5, "half_width": 6.9,
		"rooms": ["CrewQuarters", "CargoAnnex"],
	},
	"albatross": {
		"name": "Albatross", "size": "Large", "price": 165000, "dry_mass": 180.0, "ref_mass": 244.0, "tank": 64.0,
		"max_jump_fuel": 6.5, "thrust": 0.7, "crew": 3, "cargo": 4, "shield": 2.2, "half_width": 8.4,
		"rooms": ["CrewQuarters", "Workshop", "CargoAnnex", "MedBay"],
	},
}


static func get_hull(id: String) -> Dictionary:
	return HULLS[id]


static func has_hull(id: String) -> bool:
	return HULLS.has(id)
