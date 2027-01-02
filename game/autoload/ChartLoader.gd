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

## ---------------------------------------------------------------------------
## Per-song visual FX ("fx" block in manifest.json). Every key is optional;
## a missing/malformed fx block yields the stock visuals, so old packs and
## charts without any fx play exactly as before.

const FX_DEFAULT_NEBULA := [
	Color(0.05, 0.42, 1.0), Color(0.72, 0.16, 0.95), Color(1.0, 0.22, 0.55)]

## Normalize a manifest "fx" value into a fully-populated Dictionary with
## Color objects and clamped multipliers. Accepts {} / null / partial input.
static func normalize_fx(fx_v: Variant) -> Dictionary:
	var out := {
		"nebula": FX_DEFAULT_NEBULA.duplicate(),
		"line": Color(1, 1, 1),
		"hit": Color(1, 1, 1),
		"grid": Color(0.25, 0.6, 1.0),
		"flash": 1.0, "shake": 1.0, "stars": 1.0, "streaks": 1.0,
		"line_style": 0,
	}
	if not (fx_v is Dictionary):
		return out
	var f: Dictionary = fx_v
	var neb: Variant = f.get("nebula", null)
	if neb is Array and (neb as Array).size() == 3:
		var cols: Array = []
		for i in range(3):
			cols.append(_fx_color((neb as Array)[i], FX_DEFAULT_NEBULA[i]))
		out["nebula"] = cols
	out["line"] = _fx_color(f.get("line", null), out["line"])
	out["hit"] = _fx_color(f.get("hit", null), out["hit"])
	out["grid"] = _fx_color(f.get("grid", null), out["grid"])
	for k in ["flash", "shake", "stars", "streaks"]:
		var v: Variant = f.get(k, null)
		if v is float or v is int:
			out[k] = clampf(float(v), 0.0, 2.0)
		elif v is String and (v as String).is_valid_float():
			out[k] = clampf((v as String).to_float(), 0.0, 2.0)
	# Judgment line style: 0 = stock bar, 1 = row of note capsules,
	# 2 = single note at the center of the line.
	var ls: Variant = f.get("line_style", 0)
	if ls is float or ls is int:
		out["line_style"] = clampi(int(ls), 0, 2)
	elif ls is String and (ls as String).is_valid_int():
		out["line_style"] = clampi((ls as String).to_int(), 0, 2)
	return out

## Accepts [r,g,b(,a)] arrays, {r,g,b(,a)} dicts and Color objects.
static func _fx_color(v: Variant, def: Color) -> Color:
	if v is Array and (v as Array).size() >= 3:
		var a: Array = v
		return Color(clampf(float(a[0]), 0.0, 1.0), clampf(float(a[1]), 0.0, 1.0),
				clampf(float(a[2]), 0.0, 1.0),
				clampf(float(a[3]), 0.0, 1.0) if (a as Array).size() > 3 else 1.0)
	if v is Dictionary and v.has("r"):
		return Color(clampf(float(v.get("r", 1.0)), 0.0, 1.0),
				clampf(float(v.get("g", 1.0)), 0.0, 1.0),
				clampf(float(v.get("b", 1.0)), 0.0, 1.0),
				clampf(float(v.get("a", 1.0)), 0.0, 1.0))
	if v is Color:
		return v
	return def

## Serialize a normalized fx dict into compact JSON-ready arrays/dicts for
## the manifest (nebula -> [[r,g,b]x3], colors -> [r,g,b]).
static func fx_to_json(fx: Dictionary) -> Dictionary:
	var neb := []
	for c_v in fx.get("nebula", FX_DEFAULT_NEBULA):
		var c: Color = c_v
		neb.append([c.r, c.g, c.b])
	var line: Color = fx.get("line", Color(1, 1, 1))
	var hit: Color = fx.get("hit", Color(1, 1, 1))
	var grid: Color = fx.get("grid", Color(0.25, 0.6, 1.0))
	return {
		"nebula": neb,
		"line": [line.r, line.g, line.b],
		"hit": [hit.r, hit.g, hit.b],
		"grid": [grid.r, grid.g, grid.b],
		"flash": float(fx.get("flash", 1.0)),
		"shake": float(fx.get("shake", 1.0)),
		"stars": float(fx.get("stars", 1.0)),
		"streaks": float(fx.get("streaks", 1.0)),
		"line_style": int(fx.get("line_style", 0)),
	}
