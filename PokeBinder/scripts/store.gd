extends RefCounted

signal changed

const AppLog = preload("res://scripts/applog.gd")
const ListParser = preload("res://scripts/list_parser.gd")

const STARTER_WANTS := [
	["Abomasnow", 1, "3"],
	["Alakazam ex|Alakazam", 1, "2"],
	["Beedrill", 1, "3"],
	["Blastoise ex|Blastoise", 1, "2"],
	["Boss's Orders", 2, "Any"],
	["Centiskorch", 1, "3"],
	["Charjabug", 1, "3"],
	["Cherrim", 1, "3"],
	["Corphish", 1, "2"],
	["Cosmog", 2, "2"],
	["Croconaw", 1, "2"],
	["Drilbur", 2, "1"],
	["Eelektross", 1, "1"],
	["Electrike", 3, "1"],
	["Energy Retrieval", 3, "Any"],
	["Ethan's Magcargo", 1, "3"],
	["Exeggutor", 1, "3"],
	["Gloom", 1, "3"],
	["Great Ball", 3, "Any"],
	["Greedent ex", 1, "Any"],
	["Hariyama", 1, "1"],
	["Haunter", 1, "2"],
	["Hitmonchan|Hitmonlee", 1, "1"],
	["Iono", 3, "Any"],
	["Ivysaur", 1, "3"],
	["Kadabra", 1, "2"],
	["Lampent", 1, "3"],
	["Litwick", 1, "3"],
	["Lombre", 1, "3"],
	["Lotad", 1, "3"],
	["Lunala|Solgaleo", 1, "2"],
	["Nest Ball", 3, "Any"],
	["Numel", 1, "3"],
	["Nuzleaf", 1, "3"],
	["Pawmo", 1, "1"],
	["Pawmot", 1, "1"],
	["Poké Ball", 3, "Any"],
	["Popplio", 1, "2"],
	["Potion", 3, "Any"],
	["Primarina", 1, "2"],
	["Primeape", 1, "1"],
	["Professor's Research", 3, "Any"],
	["Psyduck", 1, "2"],
	["Raichu", 1, "1"],
	["Rare Candy", 3, "Any"],
	["Shuppet", 2, "2"],
	["Squirtle", 1, "2"],
	["Starmie", 1, "2"],
	["Switch", 3, "Any"],
	["Tangrowth", 1, "3"],
	["Tynamo", 2, "1"],
	["Ultra Ball", 3, "Any"],
	["Venusaur ex|Venusaur", 1, "3"],
	["Wailord", 1, "2"],
]

var cards: Dictionary = {}
var wants: Array = []
var deleted: Dictionary = {}
var wants_deleted: Dictionary = {}
var data_dir := ""


func _init() -> void:
	if OS.has_feature("editor"):
		data_dir = "res://data"
	else:
		data_dir = "user://data"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(data_dir))
	_load()


static func norm(s: String) -> String:
	var n := s.to_lower().strip_edges()
	n = n.replace("é", "e").replace("’", "'")
	while n.contains("  "):
		n = n.replace("  ", " ")
	return n


func _path(file: String) -> String:
	return data_dir.path_join(file)


func _load() -> void:
	var data: Variant = _read_json(_path("collection.json"))
	if typeof(data) == TYPE_DICTIONARY and data.has("cards"):
		for c in data["cards"]:
			if typeof(c) == TYPE_DICTIONARY and c.has("key"):
				c["qty"] = int(c.get("qty", 1))
				c["hp"] = int(c.get("hp", 0))
				c["u"] = int(c.get("u", 0))
				cards[str(c["key"])] = c
		if typeof(data.get("deleted")) == TYPE_DICTIONARY:
			for k in data["deleted"]:
				deleted[str(k)] = int(data["deleted"][k])
		DirAccess.copy_absolute(ProjectSettings.globalize_path(_path("collection.json")), ProjectSettings.globalize_path(_path("collection.backup.json")))
	var w: Variant = _read_json(_path("wants.json"))
	if typeof(w) == TYPE_DICTIONARY and w.has("wants"):
		wants = []
		for item in w["wants"]:
			if typeof(item) == TYPE_DICTIONARY:
				_prep_want(item)
				wants.append(item)
		_assign_wids(wants)
		_sort_wants()
		if typeof(w.get("deleted")) == TYPE_DICTIONARY:
			for k in w["deleted"]:
				wants_deleted[str(k)] = int(w["deleted"][k])
	else:
		reset_wants(false)
		save()
	_fix_energy_names()
	AppLog.write("Loaded %d card entries and %d want entries from %s" % [cards.size(), wants.size(), data_dir])


func _fix_energy_names() -> void:
	var fixed := 0
	for key in cards.keys():
		var c: Dictionary = cards[key]
		if c.get("matched", false):
			continue
		var n := norm(str(c["name"]))
		if ListParser.ENERGY_TYPES.has(n):
			var qty := int(c["qty"])
			_tomb(key)
			add_unresolved("%s Energy" % ListParser.ENERGY_TYPES[n], qty, false)
			fixed += 1
	if fixed > 0:
		save()
		AppLog.write("Renamed %d energy entries" % fixed)


func _read_json(p: String) -> Variant:
	if not FileAccess.file_exists(p):
		return null
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return null
	return JSON.parse_string(f.get_as_text())


func _write_json(p: String, data: Variant) -> void:
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		AppLog.write("Could not save %s (%s)" % [p, error_string(FileAccess.get_open_error())])
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func save() -> void:
	_write_json(_path("collection.json"), {"version": 1, "cards": sorted_cards(), "deleted": deleted})
	_write_json(_path("wants.json"), {"version": 1, "wants": wants, "deleted": wants_deleted})


static func now_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)


func touch(key: String) -> void:
	if cards.has(key):
		cards[key]["u"] = now_ms()
		deleted.erase(key)


func _tomb(key: String) -> void:
	cards.erase(key)
	deleted[key] = now_ms()


func _touch_want(w: Dictionary) -> void:
	w["u"] = now_ms()
	wants_deleted.erase(str(w.get("wid", "")))


static func _new_wid() -> String:
	var chars := "abcdefghijkmnpqrstuvwxyz23456789"
	var out := "w"
	for _i in 14:
		out += chars[randi() % chars.length()]
	return out


func _assign_wids(list: Array) -> void:
	var seen: Dictionary = {}
	for w in list:
		if str(w.get("wid", "")) != "":
			continue
		var base := norm(str(w["name"])) + "|" + norm(str(w.get("deck", "")))
		var n: int = seen.get(base, 0)
		seen[base] = n + 1
		w["wid"] = "s" + (base + "|" + str(n)).md5_text().left(14)
		w["u"] = int(w.get("u", 0))


func notify() -> void:
	save()
	changed.emit()


func save_import_text(text: String) -> void:
	var dir := _path("imports")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var f := FileAccess.open(dir.path_join("import_%s.txt" % stamp), FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()


func sorted_cards() -> Array:
	var list: Array = cards.values()
	list.sort_custom(_card_less)
	return list


func _card_less(a: Dictionary, b: Dictionary) -> bool:
	var na := norm(str(a["name"]))
	var nb := norm(str(b["name"]))
	if na != nb:
		return na < nb
	return str(a["key"]) < str(b["key"])


func total_cards() -> int:
	var total := 0
	for c in cards.values():
		total += int(c["qty"])
	return total


func unmatched_count() -> int:
	var total := 0
	for c in cards.values():
		if not c.get("matched", false):
			total += int(c["qty"])
	return total


func add_card(info: Dictionary, qty: int, emit := true) -> void:
	var key := "id:" + str(info["id"])
	if cards.has(key):
		cards[key]["qty"] = int(cards[key]["qty"]) + qty
	else:
		var c: Dictionary = info.duplicate(true)
		c["key"] = key
		c["qty"] = qty
		c["matched"] = true
		c["added"] = Time.get_datetime_string_from_system()
		cards[key] = c
	touch(key)
	if emit:
		notify()


static func blank_unresolved(name: String) -> Dictionary:
	return {
		"key": "name:" + norm(name), "id": "", "name": name, "qty": 1, "matched": false,
		"category": "", "types": [], "stage": "", "evolve_from": "", "hp": 0,
		"set_name": "", "set_id": "", "local_id": "", "rarity": "", "reg_mark": "",
		"trainer_type": "", "image": "", "added": Time.get_datetime_string_from_system(),
		"notes": [],
	}


func add_unresolved(name: String, qty: int, emit := true, note := "") -> String:
	var key := "name:" + norm(name)
	if cards.has(key):
		cards[key]["qty"] = int(cards[key]["qty"]) + qty
		if note != "":
			if not cards[key].has("notes"):
				cards[key]["notes"] = []
			cards[key]["notes"].append(note)
	else:
		var c := blank_unresolved(name)
		c["qty"] = qty
		if note != "":
			c["notes"].append(note)
		if norm(name).ends_with(" energy"):
			c["category"] = "Energy"
			c["types"] = [name.substr(0, name.length() - 7).strip_edges()]
		cards[key] = c
	touch(key)
	if emit:
		notify()
	return key


func change_qty(key: String, delta: int) -> void:
	if not cards.has(key):
		return
	var q := int(cards[key]["qty"]) + delta
	if q <= 0:
		_tomb(key)
	else:
		cards[key]["qty"] = q
		touch(key)
	notify()


func remove(key: String) -> void:
	_tomb(key)
	notify()


func match_unresolved(key: String, info: Dictionary, qty: int) -> int:
	if not cards.has(key):
		add_card(info, qty)
		return 0
	var had := int(cards[key]["qty"])
	add_card(info, qty, false)
	var left := had - mini(qty, had)
	if left <= 0:
		_tomb(key)
	else:
		cards[key]["qty"] = left
		touch(key)
	notify()
	return left


func owned_by_name(name: String) -> int:
	var n := norm(name)
	var total := 0
	for c in cards.values():
		if norm(str(c["name"])) == n:
			total += int(c["qty"])
	return total


func owned_for_want(w: Dictionary) -> int:
	var total := 0
	for alt in str(w["name"]).split("|"):
		total += owned_by_name(alt)
	return total


func _prep_want(w: Dictionary) -> void:
	w["target"] = int(w.get("target", 1))
	if not w.has("found"):
		w["found"] = mini(owned_for_want(w), int(w["target"]))
	w["found"] = maxi(0, int(w["found"]))
	w["u"] = int(w.get("u", 0))


func want_have(w: Dictionary) -> int:
	return int(w.get("found", 0))


func change_found(index: int, delta: int) -> void:
	if index < 0 or index >= wants.size():
		return
	var w: Dictionary = wants[index]
	w["found"] = maxi(0, int(w.get("found", 0)) + delta)
	_touch_want(w)
	notify()


func bump_found(name: String, qty: int, emit := true) -> String:
	var n := norm(name)
	var left := qty
	var hit := ""
	for w in wants:
		if left <= 0:
			break
		var matches := false
		for alt in str(w["name"]).split("|"):
			if norm(alt) == n:
				matches = true
		if not matches:
			continue
		var room := int(w["target"]) - int(w.get("found", 0))
		if room <= 0:
			continue
		var take := mini(room, left)
		w["found"] = int(w.get("found", 0)) + take
		_touch_want(w)
		left -= take
		hit = str(w["name"])
	if hit != "" and emit:
		notify()
	return hit


func want_for_name(name: String) -> Dictionary:
	var n := norm(name)
	for w in wants:
		for alt in str(w["name"]).split("|"):
			if norm(alt) == n:
				return w
	return {}


func add_want(name: String, target: int, deck: String) -> void:
	var w := {"name": name, "target": target, "deck": deck, "found": 0, "wid": _new_wid()}
	_touch_want(w)
	wants.append(w)
	_sort_wants()
	notify()


func remove_want(index: int) -> void:
	if index >= 0 and index < wants.size():
		var wid := str(wants[index].get("wid", ""))
		wants.remove_at(index)
		if wid != "":
			wants_deleted[wid] = now_ms()
		notify()


func reset_wants(emit := true) -> void:
	for old in wants:
		var old_wid := str(old.get("wid", ""))
		if old_wid != "":
			wants_deleted[old_wid] = now_ms()
	wants = []
	for row in STARTER_WANTS:
		var w := {"name": row[0], "target": row[1], "deck": row[2]}
		_prep_want(w)
		wants.append(w)
	_assign_wids(wants)
	if emit:
		for w in wants:
			_touch_want(w)
	_sort_wants()
	if emit:
		notify()


func _sort_wants() -> void:
	wants.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return norm(str(a["name"])) < norm(str(b["name"])))


func export_text() -> String:
	var out: Array = []
	for c in cards.values():
		var e := {}
		if c.get("matched", false):
			for f in ["key", "id", "name", "qty", "matched", "notes", "added"]:
				if c.has(f):
					e[f] = c[f]
		else:
			e = c.duplicate(true)
		out.append(e)
	return JSON.stringify({"pokedex": 1, "cards": out, "wants": wants})


static func clean_shared(text: String) -> String:
	var t := text
	for q: String in ["“", "”", "„", "‟", "″", "＂"]:
		t = t.replace(q, "\"")
	for q: String in ["‘", "’", "‚", "‛", "′"]:
		t = t.replace(q, "'")
	for z: String in ["​", "‌", "‍", "⁠", "﻿", "\r", "\n", "\t"]:
		t = t.replace(z, "")
	t = t.replace(" ", " ")
	var a := t.find("{")
	var b := t.rfind("}")
	if a < 0 or b <= a:
		return t.strip_edges()
	return t.substr(a, b - a + 1)


static func parse_shared(text: String) -> Dictionary:
	var data: Variant = JSON.parse_string(clean_shared(text))
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("cards")) != TYPE_ARRAY:
		return {}
	return data


static func shared_problem(text: String) -> String:
	var t := clean_shared(text)
	if t.length() == 0:
		return "The clipboard is empty. Copy the whole collection text first, then tap PASTE CARDS."
	if not t.begins_with("{") or t.find("\"cards\"") < 0:
		return "The clipboard has %d characters but no collection in it. Copy the whole text from the message, from the first { to the last }." % t.length()
	if not t.ends_with("}") or t.find("\"pokedex\"") < 0:
		return "The clipboard has %d characters, but the collection looks cut off before the end. Some message apps shorten long text; try emailing it or a notes app instead." % t.length()
	var j := JSON.new()
	if j.parse(t) != OK:
		return "The collection text was changed on the way (%d characters, problem: %s). Try sending it a different way, like email or a notes app." % [t.length(), j.get_error_message()]
	return "The clipboard doesn't look like a copied collection."


func import_text(text: String) -> int:
	var data := parse_shared(text)
	if data.is_empty():
		return -1
	DirAccess.copy_absolute(ProjectSettings.globalize_path(_path("collection.json")), ProjectSettings.globalize_path(_path("collection.before_paste.json")))
	var fresh: Dictionary = {}
	for e in data["cards"]:
		if typeof(e) != TYPE_DICTIONARY or not e.has("key"):
			continue
		var key := str(e["key"])
		var c: Dictionary = e.duplicate(true)
		if cards.has(key) and e.get("matched", false) and str(cards[key].get("image", "")) != "":
			c = cards[key].duplicate(true)
			for f in ["qty", "notes", "added"]:
				if e.has(f):
					c[f] = e[f]
		c["qty"] = int(c.get("qty", 1))
		c["hp"] = int(c.get("hp", 0))
		fresh[key] = c
	for old_key in cards.keys():
		if not fresh.has(old_key):
			deleted[str(old_key)] = now_ms()
	cards = fresh
	for key in cards.keys():
		touch(str(key))
	if typeof(data.get("wants")) == TYPE_ARRAY:
		for old in wants:
			wants_deleted[str(old.get("wid", ""))] = now_ms()
		wants = []
		for item in data["wants"]:
			if typeof(item) == TYPE_DICTIONARY:
				_prep_want(item)
				wants.append(item)
		_assign_wids(wants)
		for w in wants:
			_touch_want(w)
		_sort_wants()
	notify()
	return cards.size()


static func enc_key(key: String) -> String:
	return Marshalls.utf8_to_base64(key).replace("/", "_").replace("+", "-").replace("=", "")


func _card_record(key: String) -> Dictionary:
	var c: Dictionary = cards[key]
	var e := {}
	if c.get("matched", false):
		for f in ["key", "id", "name", "qty", "matched", "notes", "added", "u"]:
			if c.has(f):
				e[f] = c[f]
	else:
		e = c.duplicate(true)
	return e


func _want_record(w: Dictionary) -> Dictionary:
	var e := {}
	for f in ["wid", "name", "target", "deck", "found", "u"]:
		if w.has(f):
			e[f] = w[f]
	return e


func _local_card_u(key: String) -> int:
	if cards.has(key):
		return int(cards[key].get("u", 0))
	if deleted.has(key):
		return int(deleted[key])
	return -1


func _apply_remote_card(key: String, rec: Dictionary) -> void:
	if cards.has(key) and rec.get("matched", false) and cards[key].get("matched", false) and str(cards[key].get("id", "")) == str(rec.get("id", "")):
		var keep: Dictionary = cards[key]
		for f in ["name", "qty", "notes", "added"]:
			if rec.has(f):
				keep[f] = rec[f]
		if not rec.has("notes"):
			keep["notes"] = []
	else:
		var fresh: Dictionary = {}
		if rec.get("matched", false):
			fresh = {"notes": []}
		else:
			fresh = blank_unresolved(str(rec.get("name", "?")))
		for f in rec.keys():
			if str(f) != "del":
				fresh[f] = rec[f]
		cards[key] = fresh
	var c: Dictionary = cards[key]
	c["key"] = key
	c["qty"] = int(c.get("qty", 1))
	c["hp"] = int(c.get("hp", 0))
	c["u"] = int(rec.get("u", 0))
	if typeof(c.get("notes")) != TYPE_ARRAY:
		c["notes"] = []
	deleted.erase(key)


func merge_remote(remote: Variant) -> Dictionary:
	var patch := {}
	var changed_local := false
	var root: Dictionary = {}
	if typeof(remote) == TYPE_DICTIONARY:
		root = remote
	var rc: Dictionary = {}
	if typeof(root.get("cards")) == TYPE_DICTIONARY:
		rc = root["cards"]
	var seen := {}
	for enc in rc.keys():
		var rec: Variant = rc[enc]
		if typeof(rec) != TYPE_DICTIONARY or not rec.has("key"):
			continue
		var key := str(rec["key"])
		seen[key] = true
		var ru := int(rec.get("u", 0))
		var lu := _local_card_u(key)
		if ru > lu:
			if rec.get("del", false):
				if cards.has(key):
					changed_local = true
				cards.erase(key)
				deleted[key] = ru
			else:
				_apply_remote_card(key, rec)
				changed_local = true
		elif lu > ru:
			if cards.has(key):
				patch["cards/" + str(enc)] = _card_record(key)
			else:
				patch["cards/" + str(enc)] = {"key": key, "del": true, "u": lu}
	for key in cards.keys():
		if not seen.has(key):
			patch["cards/" + enc_key(str(key))] = _card_record(str(key))
	for key in deleted.keys():
		if not seen.has(key):
			patch["cards/" + enc_key(str(key))] = {"key": key, "del": true, "u": int(deleted[key])}

	var rw: Dictionary = {}
	if typeof(root.get("wants")) == TYPE_DICTIONARY:
		rw = root["wants"]
	var by_wid := {}
	for item in wants:
		by_wid[str(item.get("wid", ""))] = item
	var wseen := {}
	for wid_v in rw.keys():
		var rec: Variant = rw[wid_v]
		var wid := str(wid_v)
		if typeof(rec) != TYPE_DICTIONARY:
			continue
		wseen[wid] = true
		var ru := int(rec.get("u", 0))
		var lu := -1
		if by_wid.has(wid):
			lu = int(by_wid[wid].get("u", 0))
		elif wants_deleted.has(wid):
			lu = int(wants_deleted[wid])
		if ru > lu:
			if rec.get("del", false):
				if by_wid.has(wid):
					wants.erase(by_wid[wid])
					by_wid.erase(wid)
					changed_local = true
				wants_deleted[wid] = ru
			else:
				var w: Dictionary = by_wid.get(wid, {})
				if not by_wid.has(wid):
					wants.append(w)
					by_wid[wid] = w
				for f in ["name", "target", "deck", "found"]:
					if rec.has(f):
						w[f] = rec[f]
				w["wid"] = wid
				w["u"] = ru
				w["target"] = int(w.get("target", 1))
				w["found"] = int(w.get("found", 0))
				w["deck"] = str(w.get("deck", ""))
				wants_deleted.erase(wid)
				changed_local = true
		elif lu > ru:
			if by_wid.has(wid):
				patch["wants/" + wid] = _want_record(by_wid[wid])
			else:
				patch["wants/" + wid] = {"wid": wid, "del": true, "u": lu}
	for wid in by_wid.keys():
		if not wseen.has(wid):
			patch["wants/" + str(wid)] = _want_record(by_wid[wid])
	for wid in wants_deleted.keys():
		if not wseen.has(wid) and str(wid) != "":
			patch["wants/" + str(wid)] = {"wid": wid, "del": true, "u": int(wants_deleted[wid])}
	if changed_local:
		_sort_wants()
	return {"patch": patch, "changed": changed_local}
