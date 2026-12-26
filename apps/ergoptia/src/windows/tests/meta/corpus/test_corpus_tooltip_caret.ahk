; apps/ergoptia/src/windows/tests/meta/corpus/test_corpus_tooltip_caret.ahk

; ==============================================================================
; MODULE: Tooltip Caret Geometry Corpus Consumer (AHK)
; DESCRIPTION:
; Replays _shared/tests/corpus/tooltip/caret_vectors.json against
; core/ui/engine/caret_geometry.ahk, the code the UIA worker and the tooltip
; position cascade call. macOS and Linux replay the same vectors against
; _shared/core/ui/engine/tooltip/caret.lua.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================================
; ===================================================
; ======= 1/ Corpus Loading =========================
; ===================================================
; ===================================================

; Throws when the corpus is missing: the cross-driver contract going missing
; must fail this suite, never skip it.
_TtCaretCorpus_Load() {
	Path := A_ScriptDir . "\..\..\_shared\tests\corpus\tooltip\caret_vectors.json"
	if !FileExist(Path)
		throw Error("tooltip caret corpus not found at '" . Path . "'")
	return JsonParse(FileRead(Path, "UTF-8"))
}

; A corpus box as the AHK object the geometry functions take; 0 for null.
_TtCaretCorpus_Box(Value) {
	if !(Value is Map)
		return 0
	return { X: Value["x"], Y: Value["y"], W: Value["w"], H: Value["h"] }
}




; ===================================================
; ===================================================
; ======= 2/ Replay =================================
; ===================================================
; ===================================================

_TtCaretCorpus_Replay() {
	Data := _TtCaretCorpus_Load()
	Ops := Map()
	for Vec in Data["vectors"] {
		Id := Vec["id"]
		Input := Vec["input"]
		Expected := Vec["expected"]
		Op := Vec["op"]
		Ops[Op] := true
		if (Op = "range") {
			Got := CaretGeomRectFromBoxes(_TtCaretCorpus_Box(Input["caret"]),
				_TtCaretCorpus_Box(Input["previous"]), _TtCaretCorpus_Box(Input["next"]))
			if !(Expected is Map) {
				AssertFalse(IsObject(Got), "vector '" . Id . "': no rectangle expected")
				continue
			}
			Assert(IsObject(Got), "vector '" . Id . "': a rectangle expected")
			AssertEqual(Expected["x"], Got.X, Id . " x")
			AssertEqual(Expected["y"], Got.Y, Id . " y")
			AssertEqual(Expected["w"], Got.W, Id . " w")
			AssertEqual(Expected["h"], Got.H, Id . " h")
			AssertEqual(Expected["from"], Got.From, Id . " from")
		} else if (Op = "plausible") {
			AssertEqual(!!Expected, CaretGeomIsPlausible(_TtCaretCorpus_Box(Input["rect"]),
				_TtCaretCorpus_Box(Input["frame"]), Input["maxHeight"]), Id)
		} else if (Op = "order") {
			Learned := Input["learned"] is String ? Input["learned"] : ""
			Got := CaretGeomOrderLayers(Input["layers"], Learned)
			AssertEqual(_TtCaretCorpus_Join(Expected), _TtCaretCorpus_Join(Got), Id)
		} else if (Op = "memory") {
			Entry := Input["entry"]
			Got := CaretGeomLearnedLayer({ Layer: Entry["layer"], AtMs: Entry["atMs"] },
				Input["nowMs"], Input["ttlMs"])
			AssertEqual(Expected is String ? Expected : "", Got, Id)
		} else {
			throw Error("unknown caret vector op '" . Op . "' in vector '" . Id . "'")
		}
	}
	for Op in ["range", "plausible", "order", "memory"]
		Assert(Ops.Has(Op), "the caret corpus has no '" . Op . "' vector")
}
Test("[corpus:tooltip-caret] every shared caret vector replays through caret_geometry.ahk (caret-tooltip)",
	_TtCaretCorpus_Replay)

; The mixed-DPI corpus: a physical caret in the coordinates this system DPI
; aware process places windows in, on monitors of other scales and with
; negative coordinates.
_TtCaretCorpus_Monitors() {
	Path := A_ScriptDir . "\..\..\_shared\tests\corpus\tooltip\caret_monitor_vectors.json"
	if !FileExist(Path)
		throw Error("tooltip caret monitor corpus not found at '" . Path . "'")
	Vectors := JsonParse(FileRead(Path, "UTF-8"))["vectors"]
	Assert(Vectors.Length > 0, "the caret monitor corpus has vectors")
	for Vec in Vectors {
		Monitors := []
		for Monitor in Vec["input"]["monitors"]
			Monitors.Push({ Physical: _TtCaretCorpus_Box(Monitor["physical"]),
				Driver: _TtCaretCorpus_Box(Monitor["driver"]) })
		Got := CaretGeomToDriver(_TtCaretCorpus_Box(Vec["input"]["rect"]), Monitors)
		for Name in ["x", "y", "w", "h"]
			Assert(Abs(Got.%Name% - Vec["expected"][Name]) < 0.001,
				Vec["id"] . " " . Name . ": expected " . Vec["expected"][Name] . ", got " . Got.%Name%)
	}
}
Test("[corpus:tooltip-caret] a physical caret maps to the driver's coordinates on every monitor (caret-tooltip)",
	_TtCaretCorpus_Monitors)

_TtCaretCorpus_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (Text == "" ? "" : ",") . Item
	return Text
}

; The per-process memory asks the remembered source first and forgets it at
; the TTL; a write sweeps the expired entries of other processes.
_TtCaretCorpus_Memory() {
	Now := 0
	Memory := CaretGeomMemory(1000, () => Now)
	Layers := ["gui_thread", "msaa_caret", "uia_caret"]
	AssertEqual("gui_thread,msaa_caret,uia_caret", _TtCaretCorpus_Join(CaretGeomOrderLayers(Layers, Memory.Learned("code.exe"))))
	Memory.Remember("code.exe", "uia_caret")
	AssertEqual("uia_caret,gui_thread,msaa_caret", _TtCaretCorpus_Join(CaretGeomOrderLayers(Layers, Memory.Learned("code.exe"))))
	Now := 1000
	AssertEqual("gui_thread,msaa_caret,uia_caret", _TtCaretCorpus_Join(CaretGeomOrderLayers(Layers, Memory.Learned("code.exe"))),
		"an entry as old as the TTL is forgotten")
	Memory.Remember("slack.exe", "msaa_caret")
	Now := 2500
	Memory.Remember("notepad.exe", "gui_thread")
	AssertFalse(Memory.Entries.Has("slack.exe"), "an expired entry is swept on the next write")
	AssertThrows(() => CaretGeomMemory(0, () => 0), "a zero TTL is refused")
}
Test("[corpus:tooltip-caret] the per-process caret source memory orders, expires and sweeps (caret-tooltip)",
	_TtCaretCorpus_Memory)
