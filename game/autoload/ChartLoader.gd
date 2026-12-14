extends Node
## Reads .endmsc song packs.
## A pack is a ZIP container:
##   manifest.json        - metadata, difficulty list, checksums, art bindings
##   charts/<name>.json   - notes + judgment-line keyframes
##   audio.*              - ogg / mp3 / wav
##   art/*.png            - user-replaceable note and judgment-line artwork
##
## Nothing here depends on the original game. Art slots are plain files: the
## artist can overwrite art/*.png in a pack and the game picks them up.

const CACHE_ROOT := "user://endgros_cache/"

static func sha256(data: PackedByteArray) -> String:
	# HashingContext.update() errors out on empty buffers; SHA256 of the empty
	# string is a well-known constant, short-circuit it.
	if data.is_empty():
		return "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()

static func _safe_name(rel: String) -> String:
	return rel.replace("../", "").replace("/", "_").replace("\\", "_")

func describe_pack(path: String) -> Dictionary:
	return load_pack(path, true)

func load_pack(path: String, light: bool = false) -> Dictionary:
	var reader := ZIPReader.new()
	var err := reader.open(path)
	if err != OK:
		return {"ok": false, "error": "Cannot open pack (%d): %s" % [err, path]}

	var files := reader.get_files()
	if not files.has("manifest.json"):
		reader.close()
		return {"ok": false, "error": "manifest.json missing in %s" % path}

	var raw_manifest := reader.read_file("manifest.json")
	var manifest_v: Variant = JSON.parse_string(raw_manifest.get_string_from_utf8())
	if not manifest_v is Dictionary:
		reader.close()
		return {"ok": false, "error": "manifest.json is not a JSON object"}

	var manifest: Dictionary = manifest_v
	if String(manifest.get("format", "")) != "endmsc":
		reader.close()
		return {"ok": false, "error": "Unknown pack format"}
	var version := int(manifest.get("version", 1))
	if version > 1:
		reader.close()
		return {"ok": false, "error": "Pack version %d is newer than this build" % version}

	var checksums: Dictionary = manifest.get("checksums", {})
	if not checksums.is_empty():
		for rel in checksums.keys():
			if not files.has(String(rel)):
				reader.close()
				return {"ok": false, "error": "Missing declared file: %s" % rel}
			var digest := sha256(reader.read_file(String(rel)))
			if digest != String(checksums[rel]):
				reader.close()
				return {"ok": false, "error": "Checksum mismatch: %s" % rel}

	var result := {
		"ok": true,
		"path": path,
		"manifest": manifest,
		"charts": {},
		"audio_path": "",
		"art": {},
	}

	if light:
		reader.close()
		return result

	var pack_id := String(manifest.get("id", "unknown"))
	var cache_dir := CACHE_ROOT + pack_id
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(cache_dir))

	# Extract only what this pack actually references.
	var wanted: Dictionary = {}
	var audio_rel := String(manifest.get("audio", ""))
	if audio_rel != "":
		wanted[audio_rel] = true
	var art: Dictionary = manifest.get("art", {})
	for slot in art.keys():
		wanted[String(art[slot])] = true
	var diffs: Array = manifest.get("difficulties", [])
	for d in diffs:
		if d is Dictionary:
			wanted[String(d.get("file", ""))] = true

	for rel_v in wanted.keys():
		var rel := String(rel_v)
		if rel == "" or not files.has(rel):
			continue
		var out_path := cache_dir + "/" + _safe_name(rel)
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f == null:
			continue
		f.store_buffer(reader.read_file(rel))
		f.close()
		if rel == audio_rel:
			result["audio_path"] = out_path
		for slot in art.keys():
			if String(art[slot]) == rel:
				result["art"][String(slot)] = out_path

	for d in diffs:
		if d is Dictionary:
			var rel := String(d.get("file", ""))
			var chart_path := cache_dir + "/" + _safe_name(rel)
			if FileAccess.file_exists(chart_path):
				var cf := FileAccess.open(chart_path, FileAccess.READ)
				var parsed: Variant = JSON.parse_string(cf.get_as_text())
				cf.close()
				if parsed is Dictionary:
					result["charts"][String(d.get("name", rel))] = parsed

	reader.close()
	return result

func load_texture(path: String) -> Texture2D:
	if path == "" or not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img == null:
		return null
	return ImageTexture.create_from_image(img)

func load_audio(path: String) -> AudioStream:
	if path == "" or not FileAccess.file_exists(path):
		return null
	var ext := path.get_extension().to_lower()
	var stream: AudioStream = null
	match ext:
		"ogg":
			stream = AudioStreamOggVorbis.load_from_file(path)
		"mp3":
			stream = AudioStreamMP3.load_from_file(path)
		"wav":
			stream = AudioStreamWAV.load_from_file(path)
	if stream == null:
		stream = ResourceLoader.load(path, "AudioStream", ResourceLoader.CACHE_MODE_IGNORE) as AudioStream
	return stream
