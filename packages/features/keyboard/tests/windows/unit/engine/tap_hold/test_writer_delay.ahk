; tests/unit/keyboard/engine/tap_hold/test_writer_delay.ahk

; ==============================================================================
; MODULE: Tap-Hold Delay Records
; DESCRIPTION:
; The records behind a key's own delay: what was on screen when the user was
; asked, the image written from it, and the receipt that lets the caller reload.
; Each record stops being valid when the file, the live map or the key moved.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Captured source =======
; ==================================
; ==================================

_THWR_Strict(Label, Expected, Answer) {
	AssertEqual("Integer", Type(Answer), Label)
	AssertEqual(Expected, Answer, Label)
}

; Writes two bytes no UTF-8 text holds.
_THWR_WriteInvalidUtf8(Path) {
	Stream := FileOpen(Path, "w")
	Stream.RawWrite(Buffer(2, 0xFF))
	Stream.Close()
}

; Runs Body with the boot's desired map in place, apart from the running one.
_THWR_Gated(Desired, Body) {
	Gate := MasterGateState()
	Gate["initialized"] := true, Gate["tap_hold"] := Desired
	return Body.Call(Gate)
}

_THWR_CaptureRefusals(Target) {
	global TapHold, _TH_KeyDefs
	Shipped := _TH_KeyDefs
	try {
		_TH_KeyDefs := [Map("id", "5")]
		_THWR_Strict("a known key", 1, _TH_DurationKeyKnown("5"))
		for Value in [5, "", Map()]
			_THWR_Strict("a key of " . Type(Value), 0, _TH_DurationKeyKnown(Value))
	} finally _TH_KeyDefs := Shipped
	_THWR_WriteInvalidUtf8(Target)
	_THWR_Strict("a file that is not UTF-8", 0, _TH_CaptureDurationSource(Target))
	Capture := (KeyId := "caps_lock") => _TH_CaptureDurationContext(Map("path", Target), KeyId)
	_THWR_Strict("no source record", 0, _TH_CaptureDurationContext(5, "caps_lock"))
	Absent := Capture.Call("tab")
	AssertEqual(0, Absent["entry"], "a key without a setting has no entry")
	for Label, State in Map("no keys", Map(), "keys that are no table", Map("keys", 5),
			"a key that is no table", Map("keys", Map("caps_lock", 5))) {
		TapHold := State
		_THWR_Strict(Label, 0, Capture.Call())
	}
	TapHold := _THWR_State()
	_THWR_Gated(5, (Gate) => _THWR_Strict("no desired map", 0, Capture.Call()))
	TapHold := 5
	_THWR_Gated(_THWR_State(), (Gate) => _THWR_Strict("no running map", 0, Capture.Call()))
}
Test("tap-hold delay: nothing is captured from an unreadable file or a malformed map",
	() => _THWR_In(_THWR_CaptureRefusals))

; What was captured no longer matches once any owner on the way to the key moved.
_THWR_ContextMoves(Target) {
	global TapHold, ConfigurationFile
	Master := ConfigurationFile
	Moves := Map(
		"nothing moved", [1, (Gate) => 0],
		"config.toml moved", [0, (Gate) => _THWR_SetMaster(Master . ".other")],
		"the running map was replaced", [0, (Gate) => _THWR_SetLive(TapHold.Clone())],
		"the running map is gone", [0, (Gate) => _THWR_SetLive(5)],
		"the desired map was replaced", [0, (Gate) => Gate["tap_hold"] := Gate["tap_hold"].Clone()],
		"the desired map is gone", [0, (Gate) => Gate["tap_hold"] := 5],
		"the desired map lost its keys", [0, (Gate) => Gate["tap_hold"].Delete("keys")],
		"the keys were replaced", [0, (Gate) => Gate["tap_hold"]["keys"] := Gate["tap_hold"]["keys"].Clone()],
		"the key was replaced", [0, (Gate) => Gate["tap_hold"]["keys"]["caps_lock"] := Map("tap_action", "escape", "hold_modifier", "ctrl")],
		"the key was edited", [0, (Gate) => Gate["tap_hold"]["keys"]["caps_lock"]["tap_action"] := "copy"],
		"the key was removed", [0, (Gate) => Gate["tap_hold"]["keys"].Delete("caps_lock")])
	Judge(Expected, Move, Label, Gate) {
		Source := _TH_CaptureDurationContext(Map("path", Target), "caps_lock")
		Move.Call(Gate)
		_THWR_Strict(Label, Expected, _TH_DurationContextMatches(Source))
	}
	for Label, Row in Moves {
		TapHold := _THWR_State(), ConfigurationFile := Master
		_THWR_Gated(_THWR_State(), Judge.Bind(Row[1], Row[2], Label))
	}
	TapHold := _THWR_State(), ConfigurationFile := Master
	MasterGateState()["initialized"] := false
	Absent := _TH_CaptureDurationContext(Map("path", Target), "tab")
	_THWR_Strict("a key still without a setting", 1, _TH_DurationContextMatches(Absent))
	TapHold["keys"]["tab"] := Map()
	_THWR_Strict("a key that got a setting", 0, _TH_DurationContextMatches(Absent))
	_THWR_Strict("an incomplete record", 0, _TH_DurationContextMatches(Map()))
}
_THWR_SetMaster(Path) {
	global ConfigurationFile
	ConfigurationFile := Path
}
_THWR_SetLive(Value) {
	global TapHold
	TapHold := Value
}
Test("tap-hold delay: a captured key stops matching when any map on its way moved",
	() => _THWR_In(_THWR_ContextMoves))

_THWR_KeyMovesDuringTheRead(Target) {
	Source := _TH_CaptureDurationContext(_TH_CaptureDurationSource(Target), "caps_lock")
	_THWR_Strict("unchanged", 1, _TH_DurationSourceMatches(Source, Target))
	Read(Next, Self, Args*) {
		_THWR_SetLive(Next)
		return _THWR_Real(Self, Args*)
	}
	Compare := (Next) => _THWR_Doors([[_TOML_WriteSourceMatches, Read.Bind(Next)]], () => _TH_DurationSourceMatches(Source, Target))
	_THWR_Strict("the live map is replaced while the file is read", 0, Compare.Call(_THWR_State()))
	_THWR_Strict("the live map comes back only while the file is read", 0, Compare.Call(Source["state"]))
}
Test("tap-hold delay: a key that changes while its file is compared no longer matches",
	() => _THWR_In(_THWR_KeyMovesDuringTheRead))





; ==================================
; ==================================
; ======= 2/ Written content =======
; ==================================
; ==================================

_THWR_DelayContentRefusals(Target) {
	global TapHold, ConfigurationFile
	Master := ConfigurationFile, Data := _THWR_State()
	Build := (Expected := 0, Path := Target) => _TH_BuildDurationContent("caps_lock", 0.375, Expected, Master, Path, Data)
	Assert(Build.Call() is Map, "an ordinary change is built")
	for Value in [1, "0", "", 0.0]
		_THWR_Strict("an expected source of " . Type(Value) . " " . Value, 0, Build.Call(Value))
	Source := _TH_CaptureDurationContext(_TH_CaptureDurationSource(Target), "caps_lock")
	Assert(Build.Call(Source) is Map, "the source on screen is accepted")
	_THWR_Strict("a source for no key", 0, Build.Call(_TH_CaptureDurationSource(Target)))
	_THWR_Strict("a source for another key", 0,
		Build.Call(_TH_CaptureDurationContext(_TH_CaptureDurationSource(Target), "tab")))
	_THWR_Strict("a path that is no text", 0, Build.Call(0, 5))
	; config.toml moves while the change is built, then only for its beginning.
	Move(To, Self, Args*) {
		_THWR_SetMaster(To)
		return _THWR_Real(Self, Args*)
	}
	Moving := (To) => _THWR_Doors([[_TH_CaptureDurationSource, Move.Bind(To)]], () => Build.Call())
	_THWR_Strict("config.toml moves meanwhile", 0, Moving.Call(Master . ".other"))
	_THWR_Strict("config.toml had moved at first", 0, Moving.Call(Master))
	ConfigurationFile := Master
	TapHold := 5
	_THWR_Strict("no running map", 0, Build.Call())
	TapHold := _THWR_State()
	_THWR_WriteInvalidUtf8(Target)
	_THWR_Strict("an unreadable file", 0, Build.Call())
}
Test("tap-hold delay: a delay is written only from the file, key and config it was asked for",
	() => _THWR_In(_THWR_DelayContentRefusals))

_THWR_Renamed(Owner, Args*) => _THWR_Real(Owner, Args*) . "s"

_THWR_InitialImage(Target) {
	Data := Map("inherit_defaults", true, ConfigLeaf.TIME_ACTIVATION_SECONDS, 0.25,
		"keys", Map("caps_lock", Map("enabled", false, "tap_action", "escape", "future_note", "kept"), "tab", Map()))
	Head := Chr(0xFEFF) . "[_meta]`nschema_version = " . TapHoldMigrationRegistry()["current"] . "`n`n[tap_hold]`n"
	AssertEqual(Head . "inherit_defaults = true`ntime_activation_seconds = 0.25`n"
		. '`n[tap_hold.keys.caps_lock]`nenabled = false`nfuture_note = "kept"`ntap_action = "escape"`n'
		. "`n[tap_hold.keys.tab]`n", _TH_DurationInitialImage(Data), "a first file holds the whole model")
	AssertEqual(Head . "inherit_defaults = false`n", _TH_DurationInitialImage(Map("keys", Map())))
	Model := "Duration persistence needs a complete detached keys model"
	Inherit := "The inheritance flag needs strict Boolean intent"
	Key := "Duration persistence cannot serialize an invalid key model"
	Switch_ := "A known Boolean field needs strict Boolean intent"
	for Row in [[Model, 5], [Model, Map()], [Model, Map("keys", 5)],
			[Inherit, Map("keys", Map(), "inherit_defaults", 2)], [Inherit, Map("keys", Map(), "inherit_defaults", "1")],
			[Key, Map("keys", Map(5, Map()))], [Key, Map("keys", Map("tab", 5))],
			["Duration persistence cannot serialize a non-string field", Map("keys", Map("tab", Map(5, "x")))],
			[Switch_, Map("keys", Map("tab", Map("enabled", 2)))], [Switch_, Map("keys", Map("tab", Map("enabled", "1")))]]
		AssertEqual(Row[1], _THWR_Listen(_TH_DurationInitialImage.Bind(Row[2])).thrown, "model " . A_Index)
	Broken := _THWR_Listen(_TH_DurationInitialImage.Bind(Data), [[TOML_RenderValue, (*) => '"open']])
	Assert(Broken.thrown != "", "an image that is no TOML never leaves the writer")
	Differs := "The first tap-hold file differs from its requested semantic model"
	for Row in [[TOML_RenderValue, (*) => '"another"', "a value"], [TOML_RenderKey, _THWR_Renamed, "a name"]]
		AssertEqual(Differs, _THWR_Listen(_TH_DurationInitialImage.Bind(Data), [[Row[1], Row[2]]]).thrown,
			Row[3] . " written as another one is valid TOML, but not what the user has")
}
Test("tap-hold delay: the first file holds every key of the model, or is refused with the reason",
	() => _THWR_In(_THWR_InitialImage))

_THWR_LeafImage(Target) {
	Source := "[_meta]`nschema_version = " . TapHoldMigrationRegistry()["current"]
		. '`n[tap_hold.keys.caps_lock]`ntap_action = "escape" # mine`n'
	Image := _TH_DurationLeafImage(Source, "caps_lock", 0.375)
	Assert(InStr(Image, 'tap_action = "escape" # mine`n'), "the user's own line is kept as written")
	AssertEqual(0.375, TOML_ParseDocument(Image)["tap_hold"]["keys"]["caps_lock"]["time_activation_seconds"])
	for Answer in [5, Map(), Map("content", 5)]
		AssertEqual("The semantic TOML owner refused the duration image",
			_THWR_Listen(_TH_DurationLeafImage.Bind(Source, "caps_lock", 0.375),
				[[TOML_BuildConfigDocumentCandidate, _THWR_Say.Bind(Answer)]]).thrown, "document answer " . A_Index)
}
Test("tap-hold delay: one delay changes one line, and a document without a text is refused",
	() => _THWR_In(_THWR_LeafImage))





; ===========================
; ===========================
; ======= 3/ Receipts =======
; ===========================
; ===========================

_THWR_WasPublished(Target) {
	global TapHold
	Leaf := ConfigLeaf.TIME_ACTIVATION_SECONDS
	Published := (Seconds := 0.375) => _TH_DurationWasPublished("caps_lock", Seconds)
	TapHold := Map("keys", Map("caps_lock", Map(Leaf, 0.375)))
	_THWR_Strict("the delay is live", 1, Published.Call())
	_THWR_Strict("another delay is live", 0, Published.Call(0.2))
	for Label, State in Map("no keys", Map(), "keys that are no table", Map("keys", 5), "no such key", Map("keys", Map()),
			"a key that is no table", Map("keys", Map("caps_lock", 5)), "no delay", Map("keys", Map("caps_lock", Map())),
			"no map", 5) {
		TapHold := State
		_THWR_Strict(Label, 0, Published.Call())
	}
	TapHold := Map("keys", Map("caps_lock", Map(Leaf, 99)))
	_THWR_Strict("a delay past the limit", 0, Published.Call(99))
	Saved := TapHold
	try {
		TapHold := unset
		_THWR_Strict("no state yet", 0, Published.Call())
	} finally TapHold := Saved
}
Test("tap-hold delay: a delay counts as live only when the running key holds exactly it",
	() => _THWR_In(_THWR_WasPublished))

; A change made from a captured source, through the given ports.
_THWR_ReceiptOf(Target, Ports) {
	global TapHold
	TapHold := _THWR_State()
	if FileExist(Target)
		FileDelete(Target)
	Source := _TH_CaptureDurationContext(_TH_CaptureDurationSource(Target), "caps_lock")
	AssertEqual(1, WriteTapHoldDuration("caps_lock", 0.375, Ports[1], Ports[2], 0, 0, Source))
	return Source
}

_THWR_ReceiptNamesTheFile(Target) {
	Write := (Path, Text) => FSWriteDurable(Path, Text) ? 1 : 0
	Replace := (Stage, Path) => FSAtomicMoveReplace(Stage, Path) ? 1 : 0
	for Row in [[1, 0, 0], [0, Write, 0], [0, 0, Replace], [0, Write, Replace]] {
		Source := _THWR_ReceiptOf(Target, [Row[2], Row[3]])
		Receipt := Source["published_context"]
		_THWR_Strict("ports " . A_Index, Row[1], Receipt["physical"])
		AssertEqual(FSReadUtf8Exact(Target), Receipt["source_content"], "the receipt holds the bytes written")
		_THWR_Strict("the receipt is valid", 1, _TH_DurationReceiptMatches(Source, Target, "caps_lock", 0.375))
	}
}
Test("tap-hold delay: a receipt vouches for the file only when the file system wrote it",
	() => _THWR_In(_THWR_ReceiptNamesTheFile))

_THWR_ReceiptRefusals(Target) {
	Source := _THWR_ReceiptOf(Target, [0, 0])
	Judge := (Given, Match := 0) => _TH_DurationReceiptMatches(Given, Target, "caps_lock", 0.375, Match)
	With(Name, Value) {
		Changed := Source.Clone()
		Changed[Name] := Value
		return Changed
	}
	Receipt(Name, Value) {
		Changed := Source["published_context"].Clone()
		Changed[Name] := Value
		return With("published_context", Changed)
	}
	_THWR_Strict("a valid receipt", 1, Judge.Call(Source))
	_THWR_Strict("another comparison accepts", 1, Judge.Call(Source, (*) => 1))
	for Match in [1, "x", (*) => 0, (*) => "1", (*) => 2, _THWR_Fail.Bind("closed")]
		_THWR_Strict("comparison " . A_Index, 0, Judge.Call(Source, Match))
	Other := _TH_CaptureDurationContext(_TH_CaptureDurationSource(Target), "tab")
	Other["physical"] := 1
	for Label, Given in Map("no source", 5, "no key", Map(), "another key", With("key", "tab"),
			"another path", With("path", Target . ".other"), "no receipt", With("published_context", 5),
			"a receipt for another file", Receipt("path", Target . ".other"),
			"a receipt that did not write another file", With("published_context", _THWR_Elsewhere(Source, Target)),
			"a receipt for another key", With("published_context", Other),
			"other bytes", Receipt("source_content", "# other"), "a receipt of text", Receipt("physical", "1"),
			"a receipt of 2", Receipt("physical", 2))
		_THWR_Strict(Label, 0, Judge.Call(Given))
	_THWR_Strict("another delay", 0, _TH_DurationReceiptMatches(Source, Target, "caps_lock", 0.2))
	; Each check is made before the file is compared and again after: a state that
	; is wrong only the first time is refused all the same.
	OnceWrong(Owner) {
		Calls := 0
		return [[Owner, (Self, Args*) => ++Calls == 1 ? false : _THWR_Real(Self, Args*)]]
	}
	for Owner in [_TH_DurationContextMatches, _TH_DurationWasPublished]
		_THWR_Strict("check " . A_Index . " fails, then passes", 0, _THWR_Doors(OnceWrong(Owner), Judge.Bind(Source)))
	; The live key changes while the file is compared.
	Edit := (*) => (_THWR_SetLive(_THWR_State()), 1)
	_THWR_Strict("the key changes meanwhile", 0, Judge.Call(Source, Edit))
}
; A receipt that names another path but asks for no file comparison.
_THWR_Elsewhere(Source, Target) {
	Changed := Source["published_context"].Clone()
	Changed["path"] := Target . ".other", Changed["physical"] := 0
	return Changed
}
Test("tap-hold delay: a receipt for another key, file, delay or comparison grants no reload",
	() => _THWR_In(_THWR_ReceiptRefusals))
