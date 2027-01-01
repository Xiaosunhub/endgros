extends SceneTree
## FX regression test: normalize/serialize round-trip + renderer application.
## Run: Godot --headless -s tools/fx_test.gd

var fails := 0

func check(name: String, ok: bool) -> void:
	if ok:
		print("  OK  ", name)
	else:
		fails += 1
		printerr("FAIL  ", name)

func _init() -> void:
	var CL := load("res://game/autoload/ChartLoader.gd")

	# 1. empty / missing fx -> full defaults, unchanged visuals
	var d: Dictionary = CL.normalize_fx(null)
	check("default keys", d.has("nebula") and d.has("line") and d.has("hit") \
			and d.has("grid") and d.has("flash") and d.has("streaks"))
	check("default nebula count", d["nebula"].size() == 3)
	check("default line white", d["line"].is_equal_approx(Color(1, 1, 1)))
	check("default multipliers", float(d["flash"]) == 1.0 and float(d["shake"]) == 1.0)
	var d2: Dictionary = CL.normalize_fx({})
	check("empty dict == defaults", d2["grid"].is_equal_approx(d["grid"]))

	# 2. arrays -> colors, clamping
	var fx: Dictionary = CL.normalize_fx({
		"nebula": [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
		"line": [0.9, 0.2, 0.1],
		"hit": [0.5, 0.5, 0.5],
		"grid": [1, 1, 0],
		"flash": 5.0, "shake": -2.0, "stars": 1.7, "streaks": 0.0,
	})
	check("nebula[0] red", fx["nebula"][0].is_equal_approx(Color(1, 0, 0)))
	check("nebula[1] green", fx["nebula"][1].is_equal_approx(Color(0, 1, 0)))
	check("nebula[2] blue", fx["nebula"][2].is_equal_approx(Color(0, 0, 1)))
	check("line color", fx["line"].is_equal_approx(Color(0.9, 0.2, 0.1)))
	check("grid color", fx["grid"].is_equal_approx(Color(1, 1, 0)))
	check("flash clamped to 2", float(fx["flash"]) == 2.0)
	check("shake clamped to 0", float(fx["shake"]) == 0.0)
	check("stars kept", float(fx["stars"]) == 1.7)
	check("streaks zero ok", float(fx["streaks"]) == 0.0)

	# 3. {r,g,b} dict form + Color object form
	var fx2: Dictionary = CL.normalize_fx({"line": {"r": 0.1, "g": 0.2, "b": 0.3}})
	check("dict color form", fx2["line"].is_equal_approx(Color(0.1, 0.2, 0.3)))
	var fx3: Dictionary = CL.normalize_fx({"line": Color(0.4, 0.5, 0.6)})
	check("Color form", fx3["line"].is_equal_approx(Color(0.4, 0.5, 0.6)))

	# 3b. line_style normalization
	check("default line_style 0", int(CL.normalize_fx({})["line_style"]) == 0)
	var fxl: Dictionary = CL.normalize_fx({"line_style": 1})
	check("line_style 1", int(fxl["line_style"]) == 1)
	var fxl2: Dictionary = CL.normalize_fx({"line_style": 7})
	check("line_style clamped", int(fxl2["line_style"]) == 1)
	var fxl3: Dictionary = CL.normalize_fx({"line_style": "1"})
	check("line_style string form", int(fxl3["line_style"]) == 1)
	var fxl4: Dictionary = CL.normalize_fx({"line_style": "bogus"})
	check("line_style bad ignored", int(fxl4["line_style"]) == 0)
	var jl: Dictionary = CL.fx_to_json(fxl)
	check("line_style json roundtrip",
			int(CL.normalize_fx(JSON.parse_string(JSON.stringify(jl)))["line_style"]) == 1)

	# 4. malformed input tolerated
	var fx4: Dictionary = CL.normalize_fx({"nebula": [[1, 0, 0], [0, 1, 0]], "flash": "x"})
	check("short nebula ignored", fx4["nebula"].size() == 3)
	check("bad flash ignored", float(fx4["flash"]) == 1.0)

	# 5. JSON round-trip: fx_to_json -> JSON.stringify -> parse -> normalize
	var j: Dictionary = CL.fx_to_json(fx)
	var parsed: Dictionary = CL.normalize_fx(JSON.parse_string(JSON.stringify(j)))
	check("roundtrip nebula", parsed["nebula"][0].is_equal_approx(Color(1, 0, 0)))
	check("roundtrip line", parsed["line"].is_equal_approx(Color(0.9, 0.2, 0.1)))
	check("roundtrip flash", float(parsed["flash"]) == 2.0)
	check("roundtrip streaks", float(parsed["streaks"]) == 0.0)

	# 6. renderer application
	var bd: Node2D = load("res://game/render/Backdrop.gd").new()
	bd._ready()
	bd.apply_fx(fx)
	check("backdrop grid", bd.grid_col.is_equal_approx(Color(1, 1, 0)))
	check("backdrop stars", bd.star_mult == 1.7)
	check("backdrop streaks", bd.streak_mult == 0.0)
	check("backdrop nebula0", (bd._nebulae[0]["col"] as Color).is_equal_approx(Color(1, 0, 0)))
	# apply before _ready must be deferred, then applied on _ready
	var bd2: Node2D = load("res://game/render/Backdrop.gd").new()
	bd2.apply_fx(fx)
	bd2._ready()
	check("backdrop pending fx applied on ready",
			(bd2._nebulae[0]["col"] as Color).is_equal_approx(Color(1, 0, 0)))

	var el: Node2D = load("res://game/render/EffectLayer.gd").new()
	el.apply_fx(fx)
	check("effect flash mult", el.flash_mult == 2.0)
	check("effect shake mult", el.shake_mult == 0.0)
	el.spawn_hit(Vector2(100, 100), 0, Color(0.2, 0.8, 1.0))
	var ring: Dictionary = el.effects[0]
	var rc: Color = ring["color"]
	check("hit tint halved", rc.is_equal_approx(Color(0.1, 0.4, 0.5)))

	var lr: Node2D = load("res://game/render/LineRenderer.gd").new()
	lr.apply_fx(fx)
	check("line col applied", lr.line_col.is_equal_approx(Color(0.9, 0.2, 0.1)))
	check("line_style default 0", int(lr.line_style) == 0)
	lr.apply_fx(fxl)
	check("note line style set", int(lr.line_style) == 1)
	lr.set_note_texture(null)
	lr.apply_fx(CL.normalize_fx({}))
	check("stock line keeps cyan glow",
			lr._glow_col.is_equal_approx(Color(0.15, 0.65, 1.0)))

	# 7. real pack regression: every installed pack still loads + has valid fx or none
	var packs := ["grrrls", "beethoven", "breakover", "demo", "djtiton", "level", "afterdawn", "rushe", "rush_e2"]
	for pid in packs:
		var path := "res://packs/%s.endmsc" % pid
		var rd := ZIPReader.new()
		if rd.open(ProjectSettings.globalize_path(path)) != OK:
			check("pack opens " + pid, false)
			continue
		var m: Dictionary = JSON.parse_string(rd.read_file("manifest.json").get_string_from_utf8())
		rd.close()
		var nfx: Dictionary = CL.normalize_fx(m.get("fx", {}))
		check("pack fx normalize " + pid, nfx["nebula"].size() == 3)
		if not m.has("fx"):
			check("pack unchanged visuals " + pid, float(nfx["flash"]) == 1.0)

	if fails == 0:
		print("FX_TEST_ALL_PASS")
	else:
		printerr("FX_TEST_FAILED: %d" % fails)
	quit(1 if fails > 0 else 0)
