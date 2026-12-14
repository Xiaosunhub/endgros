extends Node
## Local packs + a GitHub-hosted song library.
## The remote repository only needs two things:
##   library.json  -> { "songs": [ { "id", "title", "artist", "url", "endmsc" } ] }
##   *.endmsc files referenced by that JSON (raw or via raw.githubusercontent.com)

signal packs_changed
signal download_progress(current: int, total: int, label: String)

const LOCAL_DIR := "user://endgros_packs/"

var local_packs: Array[Dictionary] = []
var remote_entries: Array[Dictionary] = []
var busy: bool = false

func _ready() -> void:
	rescan()

func rescan() -> void:
	local_packs.clear()
	var seen_ids := {}
	_scan_dir("res://packs", seen_ids)
	_scan_dir(LOCAL_DIR, seen_ids)
	packs_changed.emit()

func _scan_dir(dir_path: String, seen_ids: Dictionary) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var name := da.get_next()
	while name != "":
		if not da.current_is_dir() and name.ends_with(".endmsc"):
			var full := dir_path + "/" + name
			var info := ChartLoader.describe_pack(full)
			if bool(info.get("ok", false)):
				var m: Dictionary = info["manifest"]
				var sid := String(m.get("id", name))
				# Built-in packs win: a user-dir copy with the same id is a
				# stale duplicate and would show the song twice in the list.
				if seen_ids.has(sid):
					name = da.get_next()
					continue
				seen_ids[sid] = true
				var entry := {
					"id": sid,
					"title": String(m.get("title", name)),
					"artist": String(m.get("artist", "Unknown")),
					"path": full,
					"difficulties": m.get("difficulties", []),
					"art": m.get("art", {}),
				}
				local_packs.append(entry)
		name = da.get_next()
	da.list_dir_end()

func all_songs() -> Array[Dictionary]:
	return local_packs

func has_song(song_id: String) -> bool:
	for s in local_packs:
		if String(s.get("id", "")) == song_id:
			return true
	return false

## --- GitHub API mode -------------------------------------------------------
## raw.githubusercontent.com is unreachable on some networks (TLS reset), but
## api.github.com works. Base URL forms:
##   raw mode:  https://raw.githubusercontent.com/OWNER/REPO/main
##   api mode:  https://api.github.com/repos/OWNER/REPO/contents
## In api mode library.json and each .endmsc are fetched through the Contents
## API (JSON with base64 "content" for files < 1 MB) and the Git Blobs API
## (base64, any size <= 100 MB) for big packs.

const API_HOST := "api.github.com/repos/"

func _is_api_mode(url: String) -> bool:
	return url.contains(API_HOST)

func _repo_parts(base: String) -> Dictionary:
	# https://api.github.com/repos/OWNER/REPO/contents
	var s := base.trim_suffix("/")
	var idx := s.find("/repos/") + String("/repos/").length()
	var rest := s.substr(idx)  # "OWNER/REPO/..." 
	var parts := rest.split("/")
	return {"owner": parts[0], "repo": parts[1]}

func _b64_from_github_json(body_text: String) -> PackedByteArray:
	var meta: Variant = JSON.parse_string(body_text)
	if not meta is Dictionary:
		return PackedByteArray()
	var m := meta as Dictionary
	var enc := String(m.get("encoding", ""))
	var content := String(m.get("content", ""))
	if enc != "base64" or content == "":
		return PackedByteArray()
	# GitHub wraps base64 in newlines — strip them before decoding.
	return Marshalls.base64_to_raw(content.replace("\n", "").replace("\r", ""))

## ---------------------------------------------------------------------------

func _file_sha256(path: String) -> String:
	return FileAccess.get_sha256(path)

func _http_get(url: String, timeout: float = 20.0) -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = timeout
	add_child(req)
	var err := req.request(url)
	if err != OK:
		req.queue_free()
		return {"ok": false, "error": "HTTP request failed: %d" % err}
	var response: Array = await req.request_completed
	var result := int(response[0])
	var code := int(response[1])
	var body: PackedByteArray = response[3]
	req.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "error": "Network error: %d" % result}
	if code < 200 or code >= 300:
		return {"ok": false, "error": "HTTP %d" % code}
	return {"ok": true, "body": body}

func fetch_library(url: String) -> Dictionary:
	if busy:
		return {"ok": false, "error": "Busy"}
	var listed: Dictionary = await _http_get(url, 60.0 if _is_api_mode(url) else 20.0)
	if not bool(listed.get("ok", false)):
		return listed
	var parsed: Variant
	if _is_api_mode(url):
		var raw := _b64_from_github_json((listed["body"] as PackedByteArray).get_string_from_utf8())
		if raw.is_empty():
			parsed = JSON.parse_string((listed["body"] as PackedByteArray).get_string_from_utf8())
		else:
			parsed = JSON.parse_string(raw.get_string_from_utf8())
	else:
		parsed = JSON.parse_string((listed["body"] as PackedByteArray).get_string_from_utf8())
	if not parsed is Dictionary:
		return {"ok": false, "error": "library.json is not an object"}
	var songs: Variant = (parsed as Dictionary).get("songs", [])
	if not songs is Array:
		return {"ok": false, "error": "library.json has no songs array"}
	remote_entries.clear()
	for s in songs:
		if s is Dictionary:
			remote_entries.append(s)
	return {"ok": true, "count": remote_entries.size()}

func download_all(base_url: String) -> Dictionary:
	if busy:
		return {"ok": false, "error": "Busy"}
	busy = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOCAL_DIR))
	var ok_count := 0
	var errors: Array[String] = []
	var total := remote_entries.size()
	var api_mode := _is_api_mode(base_url)
	var repo: Dictionary = _repo_parts(base_url) if api_mode else {}
	var blob_host := "https://api.github.com/repos/%s/%s/git/blobs/" % [
			String(repo.get("owner", "")), String(repo.get("repo", ""))]
	for i in range(total):
		var entry: Dictionary = remote_entries[i]
		var label := String(entry.get("title", "song %d" % (i + 1)))
		download_progress.emit(i + 1, total, label)
		# Skip songs already installed anywhere (built-in or user dir).
		# Built-in copies always win; a user-dir copy is only refreshed when
		# its checksum differs from the remote one.
		var sid := String(entry.get("id", ""))
		if sid != "" and has_song(sid):
			var want := String(entry.get("sha256", ""))
			var existing_path := ""
			for s in local_packs:
				if String(s.get("id", "")) == sid:
					existing_path = String(s.get("path", ""))
					break
			var is_user_copy := existing_path.begins_with("user://")
			if not is_user_copy or want == "" \
					or _file_sha256(existing_path).to_lower() == want.to_lower():
				ok_count += 1
				continue
		var file_name: String = String(entry.get("endmsc", sid + ".endmsc"))
		var dest := LOCAL_DIR + file_name.get_file()
		# Skip songs already installed with a matching checksum.
		if FileAccess.file_exists(dest):
			var want := String(entry.get("sha256", ""))
			if want == "" or _file_sha256(dest).to_lower() == want.to_lower():
				ok_count += 1
				continue
		var got := {"ok": false, "error": "unknown"}
		var chunks: Variant = entry.get("chunks", [])
		if api_mode and chunks is Array and not (chunks as Array).is_empty():
			# v2 chunked packs: each chunk is < 1 MB, so the Contents API's
			# inline base64 works and is the most transfer-stable path.
			var assembled := PackedByteArray()
			var chunk_ok := true
			for cname in chunks:
				var one := {"ok": false, "error": "unknown"}
				for attempt in range(3):
					var resp := await _http_get(base_url.trim_suffix("/") + "/" + String(cname) + "?ref=main", 120.0)
					if not bool(resp.get("ok", false)):
						one = {"ok": false, "error": String(resp.get("error", "unknown"))}
						continue
					var raw := _b64_from_github_json((resp["body"] as PackedByteArray).get_string_from_utf8())
					if raw.is_empty():
						one = {"ok": false, "error": "chunk decode failed"}
						continue
					one = {"ok": true, "body": raw}
					break
				if not bool(one.get("ok", false)):
					errors.append(label + "/" + String(cname) + ": " + String(one.get("error", "unknown")))
					chunk_ok = false
					break
				assembled.append_array(one["body"] as PackedByteArray)
			if chunk_ok:
				got = {"ok": true, "body": assembled}
		elif api_mode:
			# Legacy single-file packs travel through the Git Blobs API.
			# Get the blob sha from the Contents API first.
			var meta := await _http_get(base_url.trim_suffix("/") + "/" + file_name + "?ref=main", 60.0)
			if not bool(meta.get("ok", false)):
				got = {"ok": false, "error": String(meta.get("error", "unknown"))}
			else:
				var meta_dict: Variant = JSON.parse_string((meta["body"] as PackedByteArray).get_string_from_utf8())
				var sha := String((meta_dict as Dictionary).get("sha", "")) if meta_dict is Dictionary else ""
				if sha == "":
					got = {"ok": false, "error": "no blob sha for " + file_name}
				else:
					# 50+ MB JSON payloads need a long timeout; the connection
					# may be reset mid-transfer on throttled networks, so retry.
					for attempt in range(3):
						var blob := await _http_get(blob_host + sha, 600.0)
						if bool(blob.get("ok", false)):
							var raw := _b64_from_github_json((blob["body"] as PackedByteArray).get_string_from_utf8())
							if raw.is_empty():
								got = {"ok": false, "error": "blob decode failed"}
							else:
								got = {"ok": true, "body": raw}
							break
						got = {"ok": false, "error": String(blob.get("error", "unknown"))}
		else:
			var file_url: String = String(entry.get("url", base_url.trim_suffix("/") + "/" + file_name))
			got = await _http_get(file_url, 60.0)
		if not bool(got.get("ok", false)):
			errors.append(label + ": " + String(got.get("error", "unknown")))
			continue
		var payload: PackedByteArray = got["body"]
		var f := FileAccess.open(dest, FileAccess.WRITE)
		if f == null:
			errors.append(label + ": cannot write file")
			continue
		f.store_buffer(payload)
		f.close()
		var want_sha := String(entry.get("sha256", ""))
		if want_sha != "" and want_sha.to_lower() != _file_sha256(dest).to_lower():
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dest))
			errors.append(label + ": checksum mismatch")
			continue
		var check := ChartLoader.describe_pack(dest)
		if not bool(check.get("ok", false)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dest))
			errors.append(label + ": " + String(check.get("error", "invalid pack")))
			continue
		ok_count += 1
	busy = false
	rescan()
	return {"ok": errors.is_empty(), "downloaded": ok_count, "errors": errors}
