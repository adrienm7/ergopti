; tests/unit/shortcuts/engine/sequences/test_release_chord.ahk

; ==============================================================================
; MODULE: Two Modifiers Released Together (Windows)
; DESCRIPTION:
; Replays the shared release-chord corpus through the AutoHotkey recognizer, then
; drives the modifier watcher over a runtime built without its hooks: what the
; chord runs, what a letter, a click or AltGr makes of it, the taps the tap-holds
; keep quiet, and the system's own Ctrl+Shift layout switch.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ The corpus =======
; =============================
; =============================

_RELC_Corpus() {
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\shortcuts\release_chord_vectors.json", "UTF-8"))
	AssertTrue(Corpus["vectors"].Length >= 15, "the corpus keeps its inventory")
	for Vector in Corpus["vectors"] {
		Chord := ReleaseChord(Vector["pairs"], Corpus["press_max_ms"])
		for Index, Event in Vector["events"] {
			Pair := ""
			switch Event[2] {
				case "down": Chord.Down(Event[3], Event[1])
				case "up": Pair := Chord.Up(Event[3], Event[1])
				case "spoil": Chord.Spoil()
				default: throw ValueError("unknown corpus event", -1, Event[2])
			}
			AssertEqual(Event.Length > 3 ? Event[4][1] . "+" . Event[4][2] : "",
				Pair == "" ? "" : Pair[1] . "+" . Pair[2], Vector["id"] . " event " . Index)
		}
	}
}
Test("release chord: the shared corpus decides the same on Windows", _RELC_Corpus)





; ==============================
; ==============================
; ======= 2/ The watcher =======
; ==============================
; ==============================

; The virtual-key and scan codes of the watched keys.
_RELC_Keys() => Map("LShift", [0xA0, 0x2A], "RShift", [0xA1, 0x136], "LControl", [0xA2, 0x1D], "RAlt", [0xA5, 0x138],
	"AltGrCtrl", [0xA2, 0x21D], "T", [0x54, 0x14])

; Runs Body(Edge, Engine) over a runtime whose one binding is the shipped pair,
; bound to an action that does not exist: a chord is seen as the one that fired.
_RELC_With(Hotkey, Body) {
	global SHORTCUT_SEQUENCES_RUNTIME
	Saved := SHORTCUT_SEQUENCES_RUNTIME
	Options := Map("bindings", [Map("trigger", "release-left_ctrl-left_shift", "action", "none_such")],
		"double_window_ms", 300, "step_wait_ms", 1500, "unknown", "pass", "modifier_tap_max_ms", 60000, "hints_on", false)
	Engine := _RELC_CountingEngine(Options)
	Runtime := Map("engine", Engine, "options", Options, "generation", 0, "capture", "", "hints_shown", false,
		"modifier_down", "", "modifier_at", 0, "modifier_clean", false,
		"chord", ReleaseChord(Engine.ReleasePairs(), 60000), "layout_switch", Hotkey)
	Edge(Name, IsDown) {
		Codes := _RELC_Keys()[Name]
		if IsDown
			_ShortcutSequencesOnWatchDown("", Codes[1], Codes[2])
		else
			_ShortcutSequencesOnWatchUp("", Codes[1], Codes[2])
	}
	try {
		SHORTCUT_SEQUENCES_RUNTIME := Runtime
		Body.Call(Edge, Engine)
	} finally {
		Runtime["generation"] += 1
		SHORTCUT_SEQUENCES_RUNTIME := Saved
	}
}

; The engine, counting the bindings it hands over and giving none back.
class _RELC_CountingEngine extends ShortcutSequenceEngine {
	Fired := 0
	ReleaseBinding(Pair, App) {
		if super.ReleaseBinding(Pair, App) != ""
			this.Fired += 1
		return ""
	}
}

_RELC_Watcher() {
	_RELC_With("", (Edge, Engine) => (
		Edge("LShift", true), Edge("LControl", true), Edge("LControl", true),
		AssertEqual(0, Engine.Fired, "nothing while they are held, an auto-repeat included"),
		Edge("LShift", false), Edge("LControl", false), AssertEqual(1, Engine.Fired, "released together"),
		Edge("LControl", true), Edge("LShift", true), Edge("LShift", false), Edge("LControl", false),
		AssertEqual(2, Engine.Fired, "in the other order"),
		Edge("LControl", true), Edge("LShift", true), Edge("T", true), Edge("T", false), Edge("LShift", false), Edge("LControl", false),
		AssertEqual(2, Engine.Fired, "Ctrl+Shift+T is its own chord"),
		Edge("LControl", true), Edge("LShift", true), _ShortcutSequencesOnPointer(), Edge("LShift", false), Edge("LControl", false),
		AssertEqual(2, Engine.Fired, "so is Ctrl+Shift+click"),
		Edge("AltGrCtrl", true), Edge("RAlt", true), Edge("LShift", true), Edge("LShift", false), Edge("AltGrCtrl", false), Edge("RAlt", false),
		AssertEqual(2, Engine.Fired, "AltGr+Shift holds no Ctrl of the user's"),
		Edge("LControl", true), Edge("RShift", true), Edge("RShift", false), Edge("LControl", false),
		AssertEqual(2, Engine.Fired, "the right Shift is not bound")))
}
Test("release chord: the watcher runs the pair once and leaves every other chord alone", _RELC_Watcher)





; =========================================
; =========================================
; ======= 3/ The two keys' own taps =======
; =========================================
; =========================================

_RELC_UnderPartner() {
	Held := Map()
	IsUp := (Name) => !Held.Has(Name)
	AssertFalse(ShortcutSequencesUnderPartner("left_ctrl", IsUp), "nothing runs: every tap is the key's")
	_RELC_With("", (Edge, Engine) => (
		AssertFalse(ShortcutSequencesUnderPartner("left_ctrl", IsUp), "left Ctrl alone taps"),
		Held["LShift"] := true,
		AssertTrue(ShortcutSequencesUnderPartner("left_ctrl", IsUp), "under left Shift it is the chord"),
		AssertFalse(ShortcutSequencesUnderPartner("right_shift", IsUp), "a key of no pair taps"),
		Held.Clear(), Held["LCtrl"] := true,
		AssertTrue(ShortcutSequencesUnderPartner("left_shift", IsUp), "left Shift under left Ctrl too")))
}
Test("release chord: a key pressed under its partner is no tap", _RELC_UnderPartner)

; The tap dance of left Ctrl, with the shipped second tap: under left Shift neither
; count runs, alone the single tap still does.
_RELC_Dance() {
	Keys := Map("left_ctrl", Map("enabled", true, "tap_action", "paste", "hold_modifier", "ctrl",
		TapDanceTapFields()[1], "paste_plain"))
	_RELC_With("", (Edge, Engine) => _TTD_With(Keys, _RELC_DanceBody))
}
_RELC_DanceBody(World) {
	World["held"]["LShift"] := true
	AssertFalse(InStr(_TTD_Play(World, ["down", 0, "left_ctrl"], ["up", 80, "left_ctrl"], ["tick", 1000]), "paste"),
		"under left Shift")
	World["held"].Clear()
	AssertTrue(InStr(_TTD_Play(World, ["down", 3000, "left_ctrl"], ["up", 3080, "left_ctrl"], ["tick", 5000]), "paste"), "alone")
}
Test("release chord: the tap dance of a key keeps quiet under its partner", _RELC_Dance)





; =============================================
; =============================================
; ======= 4/ The system's layout switch =======
; =============================================
; =============================================

_RELC_LayoutSwitch() {
	Read := (Values) => LayoutSwitchHotkey((Name) => Values.Get(Name, ""))
	AssertEqual("ctrl_shift", Read(Map("Layout Hotkey", "2", "Language Hotkey", "1")), "the layout hotkey")
	AssertEqual("ctrl_shift", Read(Map("Language Hotkey", "2", "Layout Hotkey", "3")), "the language hotkey")
	AssertEqual("ctrl_shift", Read(Map("Hotkey", "2")), "the older name")
	AssertEqual("", Read(Map("Language Hotkey", "1", "Layout Hotkey", "3")), "Left Alt+Shift meets nothing")
	AssertEqual("", Read(Map()), "no value is no Ctrl+Shift")
	_RELC_With("ctrl_shift", (*) => AssertTrue(ShortcutSequencesMeetLayoutSwitch(), "the menu warns"))
	_RELC_With("", (*) => AssertFalse(ShortcutSequencesMeetLayoutSwitch(), "and says nothing otherwise"))
}
Test("release chord: the Ctrl+Shift layout switch of Windows is read from its three values", _RELC_LayoutSwitch)





; ================================
; ================================
; ======= 5/ The take-over =======
; ================================
; ================================

; A driver that prepares beside the previous one must not hold the keyboard hook.
_RELC_WatcherWaitsForTakeOver() {
	global SHORTCUT_SEQUENCES_RUNTIME
	Saved := SHORTCUT_SEQUENCES_RUNTIME
	State := ReloadTakeOverNew()
	Started := []
	Own(Runtime) => ReloadTakeOver_Own(
		_ShortcutSequencesOwnWatcher.Bind(Runtime, (Given) => Started.Push(Given["name"])), State)
	try {
		for Name in ["replaced", "running"] {
			SHORTCUT_SEQUENCES_RUNTIME := Map("name", Name)
			Own(SHORTCUT_SEQUENCES_RUNTIME)
		}
		AssertEqual(0, Started.Length, "nothing watches the keys before the take-over")
		ReloadTakeOver("prepared", State)
		AssertEqual(1, Started.Length, "a replaced runtime never starts its watcher")
		AssertEqual("running", Started[1])
	} finally SHORTCUT_SEQUENCES_RUNTIME := Saved
}
Test("release chord: the watcher waits for the driver to take over (sequences-take-over)", _RELC_WatcherWaitsForTakeOver)
