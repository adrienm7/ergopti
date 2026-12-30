; tests/unit/core/timing/test_registry_and_reload_boundaries.ahk

; ==============================================================================
; MODULE: Timing Registry And Reload Boundary Tests
; DESCRIPTION:
; Loads a small registry of this file's own, reads it through each accessor and
; drives the reload measure at the edges of the tick it inherits.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\logger\isolated_logger.ahk

_TmRg_Refusal(Callback) {
	try Callback.Call()
	catch as Err
		return Err.Message
	return "accepted"
}

; Runs Body with an isolated logger; the timing registry is put back.
_TmRg_Run(Body) {
	_LogIso_Run(_TmRg_Isolated.Bind(Body))
}
_TmRg_Isolated(Body, Probe) {
	global _TimingsCache
	Saved := [_TimingsCache, _ReloadTimingVerdict(), EnvGet(ReloadTimingEnvName())]
	try
		Body.Call(Probe)
	finally {
		_TimingsCache := Saved[1]
		_ReloadTimingVerdict(Saved[2])
		EnvSet(ReloadTimingEnvName(), Saved[3])
	}
}

_TmRg_Load(Probe) {
	global _TimingsCache, _SharedDir
	Root := _LgQs_Folder()
	SavedShared := _SharedDir
	try {
		_TimingsCache := ""
		AssertEqual("TimingsGet('a','b') called before TimingsLoadShared() — registry not loaded.", _TmRg_Refusal(() => TimingsGet("a", "b")))
		AssertEqual("TimingsGetNumber('a','b') called before TimingsLoadShared() — registry not loaded.",
			_TmRg_Refusal(() => TimingsGetNumber("a", "b")))
		Path := Root . "core\timing\data\constants.toml"
		DirCreate(Root . "core\timing\data")
		Shared := RTrim(Root, "\")
		FileAppend("# nothing yet`n", Path, "UTF-8-RAW")
		AssertEqual("_shared/core/timing/data/constants.toml is missing or empty: " . Path, _TmRg_Refusal(() => TimingsLoadShared(Shared)))
		AssertEqual("", _TimingsCache, "a refused registry is not published")
		; A folder of its own: a parsed file may be served again from its path.
		Shared := Root . "filled"
		DirCreate(Shared . "\core\timing\data")
		Path := Shared . "\core\timing\data\constants.toml"
		FileAppend("[a]`nb = 1500`nn = 0`nf = -2.5`n[c]`nd = 1`n", Path, "UTF-8-RAW")
		Probe.Lines := []
		TimingsLoadShared(Shared)
		AssertEqual("[INFO] [Timings] Shared timings registry loaded (2 section(s)).", SubStr(Probe.Lines[Probe.Lines.Length], 25))
		AssertEqual(1500, TimingsGet("a", "b"))
		AssertEqual(0, TimingsGet("a", "n"))
		AssertEqual(1.5, TimingsGetSec("a", "b"))
		AssertEqual("Float", Type(TimingsGetSec("c", "d")))
		AssertEqual(-2.5, TimingsGetNumber("a", "f"))
		AssertEqual(1500, TimingsGetNumber("a", "b"))
		AssertEqual("_shared/core/timing/data/constants.toml — missing or non-integer key [a] f", _TmRg_Refusal(() => TimingsGet("a", "f")))
		AssertEqual("_shared/core/timing/data/constants.toml — missing or non-numeric key [c] b", _TmRg_Refusal(() => TimingsGetNumber("c", "b")))
		_TimingsCache := "", _SharedDir := Shared
		TimingsLoadShared()
		AssertEqual(1500, TimingsGet("a", "b"), "the driver's shared folder is the default")
	} finally {
		_SharedDir := SavedShared
		DirDelete(Root, true)
	}
}
Test("timing registry: a loaded registry answers each accessor, an empty one is refused", () => _TmRg_Run(_TmRg_Load))

_TmRg_Reload(Probe) {
	global _TimingsCache
	_TimingsCache := Map("budgets", Map("driver_reload_ms", 100))
	_ReloadTimingVerdict(-1)
	AssertEqual(-1, ReloadTimingResult(), "the boot is still running")
	for Row in [["", ""], ["900", 100], ["1000", 0], ["1001", ""], ["x", ""], ["-5", ""], ["1.5", ""], ["000000000000000900", 100],
		["0000000000000000900", ""]] {
		_ReloadTimingVerdict(-1)
		AssertEqual(Row[2], ReloadTimingComplete(Row[1], 1000), "<" . Row[1] . ">")
		AssertEqual(Row[2], ReloadTimingResult())
		AssertEqual(Type(Row[2]), Type(ReloadTimingResult()))
	}
	Malformed := "[ERROR] [Lifecycle] The reload launch time is malformed; the reload goes unmeasured."
	AssertEqual("[INFO] [Lifecycle] Reload completed in 100 ms (reload request to boot complete).", SubStr(Probe.Lines[1], 25))
	AssertEqual("[INFO] [Lifecycle] Reload completed in 0 ms (reload request to boot complete).", SubStr(Probe.Lines[2], 25))
	AssertEqual("[ERROR] [Lifecycle] The reload launch time lies 1 ms in the future; the reload goes unmeasured.", SubStr(Probe.Lines[3], 25))
	AssertEqual(Malformed, SubStr(Probe.Lines[4], 25))
	Probe.Lines := []
	AssertEqual(101, ReloadTimingComplete("899", 1000))
	_LogIso_Lines(["[INFO] [Lifecycle] Reload completed in 101 ms (reload request to boot complete).",
		"[WARNING] [Lifecycle] Over budget: reload took 101 ms (budget 100 ms)."], Probe.Lines, "one millisecond over")
	; The measure is published before the budget is read.
	_TimingsCache := ""
	AssertContains(_TmRg_Refusal(() => ReloadTimingComplete("800", 1000)), "TimingsGet('budgets','driver_reload_ms')")
	AssertEqual(200, ReloadTimingResult())
	_TimingsCache := Map("budgets", Map("driver_reload_ms", 100000))
	Launched := A_TickCount - 700
	Took := ReloadTimingComplete(String(Launched))
	Assert(Took >= 700 && Took <= A_TickCount - Launched, "the boot completes now")
}
Test("reload timing: a reload lasts from its launch to the completed boot", () => _TmRg_Run(_TmRg_Reload))

_TmRg_KeysServed(Probe) {
	for Row in [["", ""], ["x1", ""], ["0000000000000000900", ""], ["900", 50]]
		AssertEqual(Row[2], ReloadTimingKeysServed(Row[1], 950, 1000), "<" . Row[1] . ">")
	_LogIso_Lines(["[INFO] [Lifecycle] Keys served again 100 ms after the reload's launch, 50 ms after the previous driver ended."],
		Probe.Lines, "only a measured reload says so")
	Ended := A_TickCount - 700
	Served := ReloadTimingKeysServed("1", Ended)
	Assert(Served >= 700 && Served <= A_TickCount - Ended)
}
Test("reload timing: the keys are served again at the current tick", () => _TmRg_Run(_TmRg_KeysServed))

_TmRg_HandOff(Probe) {
	Name := ReloadTimingEnvName()
	AssertTrue(RegExMatch(Name, "^[A-Z]+_RELOAD_REQUESTED_TICK$"), Name)
	Seen := []
	Before := A_TickCount
	AssertEqual("started", ReloadTimingLaunchStamped(() => (Seen.Push(EnvGet(Name)), "started")))
	Assert(Seen[1] >= Before && Seen[1] <= A_TickCount, "the launch tick is the default")
	AssertEqual("", EnvGet(Name))
	EnvSet(Name, "0")
	AssertEqual("0", ReloadTimingTakeInherited(), "any inherited text is taken")
	AssertEqual("", EnvGet(Name))
	AssertEqual("", ReloadTimingTakeInherited())
	AssertEqual(0, Probe.Lines.Length)
}
Test("reload timing: the launch tick travels in the successor's environment only", () => _TmRg_Run(_TmRg_HandOff))
