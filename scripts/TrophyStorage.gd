class_name TrophyStorage
extends RefCounted

## Persists Trophy Log (caught species, personal best weight/length, total catches)
## in Godot's `user://trophy_log.json`.

const SAVE_PATH := "user://trophy_log.json"

var total_caught: int = 0
var species_records: Dictionary = {}


func _init() -> void:
	load_data()


func load_data() -> void:
	total_caught = 0
	species_records = {}
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		total_caught = int(parsed.get("total_caught", 0))
		var sp: Variant = parsed.get("species", {})
		if sp is Dictionary:
			species_records = sp


func save_data() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return
	var payload := {
		"total_caught": total_caught,
		"species": species_records,
	}
	file.store_string(JSON.stringify(payload, "\t"))


func record_catch(fish_data: Dictionary) -> Dictionary:
	total_caught += 1
	var id: String = fish_data["species_id"]
	var weight_kg: float = fish_data["weight_kg"]
	var length_cm: int = fish_data["length_cm"]

	var prev: Variant = species_records.get(id, null)
	var is_new_record := prev == null or weight_kg > float(prev.get("best_weight_kg", 0.0))
	var prev_count: int = int(prev.get("count", 0)) if prev is Dictionary else 0
	var prev_best_len: int = int(prev.get("best_length_cm", 0)) if prev is Dictionary else 0
	var prev_best_wt: float = float(prev.get("best_weight_kg", 0.0)) if prev is Dictionary else 0.0

	species_records[id] = {
		"count": prev_count + 1,
		"best_weight_kg": weight_kg if is_new_record else prev_best_wt,
		"best_length_cm": maxi(length_cm, prev_best_len),
	}
	save_data()
	return {
		"is_new_record": is_new_record,
		"best_weight_kg": species_records[id]["best_weight_kg"],
	}


func get_species_record(species_id: String) -> Variant:
	return species_records.get(species_id, null)


func reset() -> void:
	total_caught = 0
	species_records = {}
	save_data()
