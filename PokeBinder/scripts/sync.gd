extends Node

signal status_changed(text: String)
signal notice(text: String)
signal merged

const Store = preload("res://scripts/store.gd")
const AppLog = preload("res://scripts/applog.gd")

var store: Store
var link := ""
var last_rev := -1
var status_text := "Sync is off."
var busy := false
var again := false
var dirty := false
var applying := false
var last_error := ""
var http: HTTPRequest
var poll_timer: Timer
var push_timer: Timer


func setup(s: Store) -> void:
	store = s
	http = HTTPRequest.new()
	http.timeout = 25.0
	add_child(http)
	poll_timer = Timer.new()
	poll_timer.wait_time = 20.0
	poll_timer.timeout.connect(check)
	add_child(poll_timer)
	push_timer = Timer.new()
	push_timer.one_shot = true
	push_timer.wait_time = 2.0
	push_timer.timeout.connect(sync_now)
	add_child(push_timer)
	store.changed.connect(_on_local_change)
	_load_settings()
	if link != "":
		poll_timer.start()
		sync_now()


func is_on() -> bool:
	return link != ""


func _settings_path() -> String:
	return store.data_dir.path_join("sync.json")


func _load_settings() -> void:
	var p := _settings_path()
	if not FileAccess.file_exists(p):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	if typeof(data) == TYPE_DICTIONARY:
		link = str(data.get("link", ""))
		if link != "":
			status_text = "Sync is on."


func _save_settings() -> void:
	var f := FileAccess.open(_settings_path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"link": link}, "\t"))
		f.close()


func _set_status(text: String) -> void:
	status_text = text
	status_changed.emit(text)


func _on_local_change() -> void:
	if applying or link == "":
		return
	dirty = true
	push_timer.start()


func _notification(what: int) -> void:
	if link == "":
		return
	if what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		await get_tree().create_timer(1.5).timeout
		check()
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if not push_timer.is_stopped():
			push_timer.stop()
			sync_now()


static func clean_link(text: String) -> String:
	var t := text.strip_edges().replace("\\", "/")
	t = t.trim_suffix(".json")
	while t.ends_with("/"):
		t = t.left(-1)
	return t


func connect_to(text: String) -> String:
	var t := clean_link(text)
	if not t.begins_with("https://") or not (t.contains(".firebaseio.com") or t.contains(".firebasedatabase.app")):
		return "That doesn't look like a Firebase database address. It should start with https:// and have firebaseio.com or firebasedatabase.app in it."
	var made_new := false
	if not t.contains("/binders/"):
		var host_end := t.find("/", 8)
		if host_end > 0:
			t = t.left(host_end)
		t += "/binders/" + Crypto.new().generate_random_bytes(16).hex_encode()
		made_new = true
	link = t
	last_rev = -1
	last_error = ""
	dirty = true
	_save_settings()
	poll_timer.start()
	AppLog.write("Sync turned on (%s binder)" % ("new" if made_new else "joined"))
	sync_now()
	return ""


func turn_off() -> void:
	link = ""
	_save_settings()
	poll_timer.stop()
	push_timer.stop()
	_set_status("Sync is off.")


func check() -> void:
	if link == "" or busy:
		return
	if dirty:
		sync_now()
		return
	busy = true
	var r := await _req("/rev", HTTPClient.METHOD_GET, "")
	busy = false
	if not r["ok"]:
		_fail(str(r["msg"]))
		return
	var rev := -1
	if r["data"] != null:
		rev = int(r["data"])
	if rev != last_rev or again:
		again = false
		sync_now()


func sync_now() -> void:
	if link == "":
		return
	if busy:
		again = true
		return
	busy = true
	dirty = false
	_set_status("Syncing...")
	var r := await _req("", HTTPClient.METHOD_GET, "")
	if r["ok"]:
		var remote: Variant = r["data"]
		var res: Dictionary = store.merge_remote(remote)
		if res["changed"]:
			applying = true
			store.notify()
			applying = false
			merged.emit()
			notice.emit("Got updates from another device.")
		else:
			store.save()
		var rev := -1
		if typeof(remote) == TYPE_DICTIONARY:
			rev = int(remote.get("rev", -1))
		var patch: Dictionary = res["patch"]
		if not patch.is_empty():
			var stamp := Store.now_ms()
			patch["rev"] = stamp
			var w := await _req("", HTTPClient.METHOD_PATCH, JSON.stringify(patch))
			if w["ok"]:
				rev = stamp
			else:
				r = w
		if r["ok"]:
			last_rev = rev
			last_error = ""
			_set_status("Synced at %s." % Time.get_time_string_from_system().left(5))
	busy = false
	if not r["ok"]:
		dirty = true
		_fail(str(r["msg"]))
	if again:
		again = false
		sync_now()


func _fail(msg: String) -> void:
	_set_status(msg)
	if msg != last_error:
		last_error = msg
		notice.emit("Sync problem: " + msg)
		AppLog.write("Sync problem: " + msg)


func _req(path: String, method: int, body: String) -> Dictionary:
	var err := http.request(link + path + ".json", ["Content-Type: application/json"], method, body)
	if err != OK:
		return {"ok": false, "msg": "Couldn't start syncing (%s)." % error_string(err)}
	var res: Array = await http.request_completed
	var result: int = res[0]
	var code: int = res[1]
	var bytes: PackedByteArray = res[3]
	if result != HTTPRequest.RESULT_SUCCESS:
		var names := {2: "can't connect", 3: "can't find the server name", 4: "connection error", 5: "secure connection failed", 6: "no response", 9: "request failed", 13: "timed out"}
		return {"ok": false, "msg": "Couldn't reach the internet (code %d: %s). Will try again." % [result, names.get(result, "other")]}
	if code == 401 or code == 403:
		return {"ok": false, "msg": "Firebase refused. Check the database Rules step."}
	if code == 404:
		return {"ok": false, "msg": "Firebase couldn't find that database. Check the address."}
	if code >= 300:
		return {"ok": false, "msg": "Firebase error %d." % code}
	return {"ok": true, "data": JSON.parse_string(bytes.get_string_from_utf8())}
