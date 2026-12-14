class_name FishingZones
extends RefCounted

## Defines the 3 lake fishing zones and 4 bass species with weights, colors,
## fight attributes, and lure affinities.

const SPECIES_CATALOG := {
	"spotted": {
		"id": "spotted",
		"name": "Spotted Bass",
		"tier": "COMMON",
		"min_weight": 0.8,
		"max_weight": 2.2,
		"color": "#7fa846",
		"is_trophy": false,
		"pull_strength": 0.82,
		"jump_chance": 0.28,
		"stamina": 0.85,
	},
	"smallmouth": {
		"id": "smallmouth",
		"name": "Smallmouth Bass",
		"tier": "UNCOMMON",
		"min_weight": 1.2,
		"max_weight": 3.5,
		"color": "#9c7344",
		"is_trophy": false,
		"pull_strength": 1.0,
		"jump_chance": 0.48,
		"stamina": 1.0,
	},
	"largemouth": {
		"id": "largemouth",
		"name": "Largemouth Bass",
		"tier": "RARE",
		"min_weight": 1.8,
		"max_weight": 5.5,
		"color": "#3a6b35",
		"is_trophy": false,
		"pull_strength": 1.22,
		"jump_chance": 0.30,
		"stamina": 1.2,
	},
	"trophy": {
		"id": "trophy",
		"name": "Trophy Largemouth Bass",
		"tier": "TROPHY",
		"min_weight": 5.6,
		"max_weight": 9.0,
		"color": "#238c5a",
		"is_trophy": true,
		"pull_strength": 1.48,
		"jump_chance": 0.38,
		"stamina": 1.5,
	},
}

const ZONES := [
	{
		"id": "lily_pads",
		"name": "Lily Pads",
		"subtitle": "Shallow • Left Cove",
		"color": "#4cd97b",
		"center": Vector2(-10.5, -15.5),
		"radius": 8.5,
		"preferred_lure": "popper",
		"bite_rate_mult": 1.22,
		"species_weights": [
			{"id": "largemouth", "weight": 52.0},
			{"id": "spotted", "weight": 34.0},
			{"id": "smallmouth", "weight": 10.0},
			{"id": "trophy", "weight": 4.0},
		],
	},
	{
		"id": "sunken_log",
		"name": "Sunken Log",
		"subtitle": "Mid-Depth • Right Timber",
		"color": "#e3a65b",
		"center": Vector2(9.5, -17.5),
		"radius": 8.5,
		"preferred_lure": "crankbait",
		"bite_rate_mult": 1.15,
		"species_weights": [
			{"id": "smallmouth", "weight": 46.0},
			{"id": "spotted", "weight": 34.0},
			{"id": "largemouth", "weight": 16.0},
			{"id": "trophy", "weight": 4.0},
		],
	},
	{
		"id": "deep_dropoff",
		"name": "Deep Drop-off",
		"subtitle": "Deep Water • Far Channel",
		"color": "#4ea8de",
		"center": Vector2(0.0, -27.5),
		"radius": 10.5,
		"preferred_lure": "crankbait",
		"bite_rate_mult": 0.88,
		"species_weights": [
			{"id": "trophy", "weight": 24.0},
			{"id": "largemouth", "weight": 36.0},
			{"id": "smallmouth", "weight": 25.0},
			{"id": "spotted", "weight": 15.0},
		],
	},
]

const OPEN_WATER_ZONE := {
	"id": "open_water",
	"name": "Open Lake",
	"subtitle": "Mid-Channel",
	"color": "#6ec4c7",
	"center": Vector2(0.0, -14.0),
	"radius": 99.0,
	"preferred_lure": "popper",
	"bite_rate_mult": 0.92,
	"species_weights": [
		{"id": "spotted", "weight": 48.0},
		{"id": "smallmouth", "weight": 28.0},
		{"id": "largemouth", "weight": 20.0},
		{"id": "trophy", "weight": 4.0},
	],
}


static func get_zone_at(x: float, z: float) -> Dictionary:
	var best_zone: Dictionary = OPEN_WATER_ZONE
	var best_dist := INF
	var pos := Vector2(x, z)
	for zone in ZONES:
		var dist: float = pos.distance_to(zone["center"])
		if dist <= zone["radius"] and dist < best_dist:
			best_dist = dist
			best_zone = zone
	return best_zone


static func roll_fish_for_zone(zone: Dictionary, lure_type: String = "popper") -> Dictionary:
	var adjusted: Array[Dictionary] = []
	var total := 0.0
	for entry in zone["species_weights"]:
		var w: float = entry["weight"]
		if zone["preferred_lure"] == lure_type and (entry["id"] == "largemouth" or entry["id"] == "trophy"):
			w *= 1.28
		adjusted.append({"id": entry["id"], "weight": w})
		total += w

	var r := randf() * total
	var chosen_id: String = adjusted[0]["id"]
	for item in adjusted:
		r -= item["weight"]
		if r <= 0.0:
			chosen_id = item["id"]
			break

	var species: Dictionary = SPECIES_CATALOG[chosen_id]
	var t := pow(randf(), 1.15)
	var weight_kg: float = snappedf(lerpf(species["min_weight"], species["max_weight"], t), 0.01)
	var length_cm: int = roundi(28.0 + pow(weight_kg, 0.58) * 16.5)

	return {
		"species": species,
		"species_id": chosen_id,
		"zone_name": zone["name"],
		"weight_kg": weight_kg,
		"weight_lbs": snappedf(weight_kg * 2.20462, 0.01),
		"length_cm": length_cm,
		"scale_factor": 0.72 + (weight_kg / 9.0) * 1.18,
	}
