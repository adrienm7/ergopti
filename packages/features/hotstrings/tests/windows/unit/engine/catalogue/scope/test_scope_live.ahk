; tests/unit/hotstrings/engine/catalogue/scope/test_scope_live.ahk

; ==============================================================================
; MODULE: Hotstring Reset Without a Restart
; DESCRIPTION:
; Once a hotstring reset is written, the running driver takes it at once: the
; switches, the delimiters and the delays it left, then one rebuild of the
; hotstrings. A failure is reported, never shown as done.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../../hotstrings/engine/catalogue/scope.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body with some functions answered by ports, then gives them back.
_SLV_WithPorts(Ports, Body) {
	try {
		for Owner, Port in Ports
			Owner.DefineProp("Call", { Call: Port })
		return Body.Call()
	} finally {
		for Owner in Ports
			if Owner.HasOwnProp("Call")
				Owner.DeleteProp("Call")
	}
}





; ====================================
; ====================================
; ======= 2/ The written reset =======
; ====================================
; ====================================

; Applies a reset whose journal answers Status. The answer holds what the
; journal was given, the rows it reads and the calls that follow.
_SLV_Apply(Status, Mode, Options := unset) {
	global ConfigurationFile
	Seen := { log: [], follows: [], asked: [] }
	Plan(_This, Area, Given, Inventory := 0) {
		Seen.asked.Push(Area . "." . Given . (Inventory is Array ? "(" . _JoinParts(Inventory) . ")" : ""))
		return { operations: ["planned"] }
	}
	Commit(_This, Area, Given, Operations, Ports, Owner) {
		Seen.area := Area, Seen.mode := Given, Seen.options := Ports, Seen.owner := Owner
		Seen.rows := Operations.Call()
		return Map("status", Status)
	}
	Follow(_This, Path) {
		Seen.follows.Push(Path)
		return true
	}
	Fakes := Map(ManifestScopePlan, Plan, ConfigScopeCommitOperations, Commit, _HotstringsScopeFollow, Follow,
		ManifestScopeInventory, (_This, Area, Providers) => [Area, Providers["catalogue"].Call()*],
		_HotstringsScopeDelimiterRows, (_This, Path) => ["delimiters of " . Path],
		_HotstringsScopeCatalogue, (*) => [], _HotstringsScopeCategoryGatePaths, (*) => ["the gates"],
		LoggerInfo, (_This, Tag, Text, Values*) => Seen.log.Push(Format(Text, Values*)))
	Saved := ConfigurationFile, ConfigurationFile := "running.toml"
	try Seen.receipt := _SLV_WithPorts(Fakes,
		() => IsSet(Options) ? HotstringsScopeApply(Mode, Options) : HotstringsScopeApply(Mode))
	finally ConfigurationFile := Saved
	return Seen
}

_SLV_CommittedReset() {
	Options := Map("override_path", "over.toml", "path", "given.toml", "personal_path", "mine.toml")
	Seen := _SLV_Apply("committed", "clear", Options)
	AssertEqual("committed", Seen.receipt["status"], "the menu receives the journal's receipt")
	AssertEqual("hotstrings.clear", Seen.area . "." . Seen.mode)
	AssertEqual("hotstrings.clear hotstrings.clear(hotstrings the gates)", _JoinParts(Seen.asked),
		"an unknown mode is refused before the files, then the plan covers the listed settings")
	AssertEqual("planned delimiters of given.toml", _JoinParts(Seen.rows))
	AssertEqual("over.toml", Seen.owner.overrides)
	AssertEqual("clear", Seen.owner.mode)
	AssertTrue(HasMethod(Seen.options["live"].Call([], [{ path: "given.toml", image: Map("content", "") }]), "Call"),
		"the state of the file just written is taken without a restart")
	AssertFalse(Options.Has("live"), "the caller's options stay as given")
	AssertEqual("over.toml", _JoinParts(Seen.follows), "the rebuild reads the override file just written")
	AssertEqual(1, Seen.log.Length)
	AssertContains(Seen.log[1], "'clear'", "the log names the reset")
}
Test("scope live: a written reset is followed at once (scope-live)", _SLV_CommittedReset)

_SLV_UnwrittenReset() {
	for Status in ["refused", "pending", "recovery_required"] {
		Seen := _SLV_Apply(Status, "recommended", Map("override_path", "over.toml", "live", 0))
		AssertEqual(Status, Seen.receipt["status"])
		AssertEqual(0, Seen.follows.Length, Status . ": nothing was written, nothing is rebuilt")
		AssertEqual(0, Seen.log.Length, Status . ": and nothing is announced")
		AssertEqual(0, Seen.options["live"], "a caller may keep the restart")
	}
	AssertEqual("planned delimiters of running.toml", _JoinParts(Seen.rows), "the running configuration by default")
}
Test("scope live: a refused or pending reset rebuilds nothing (scope-live)", _SLV_UnwrittenReset)

_SLV_ResetWithoutOptions() {
	global _HotstringsOverridesPath
	Saved := _HotstringsOverridesPath, _HotstringsOverridesPath := "current.toml"
	try Seen := _SLV_Apply("committed", "clear")
	finally _HotstringsOverridesPath := Saved
	AssertEqual("current.toml", _JoinParts(Seen.follows), "the menu's reset works on the running files")
	Followed := []
	_SLV_Apply("committed", "clear", Map("follow", (Path) => Followed.Push(Path), "override_path", "over.toml"))
	AssertEqual("over.toml", _JoinParts(Followed), "a test may follow in its own way")
}
Test("scope live: the menu's reset needs no option (scope-live)", _SLV_ResetWithoutOptions)





; ====================================
; ====================================
; ======= 3/ The state it left =======
; ====================================
; ====================================

_SLV_LiveState() {
	global _HotstringsTerminatorRecords, HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS
	Saved := [_HotstringsTerminatorRecords, HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS]
	Personal := [], Swaps := 0, Claim := 0, Given := 0
	Prepare(_This, Rows, ClaimFn) {
		Given := Rows, Claim := ClaimFn
		return () => Swaps += 1
	}
	Fakes := Map(ConfigScopeDesiredStateSwap, Prepare, EnsurePersonalHotstringFeature, (_This, Name) => Personal.Push(Name),
		HotstringsTerminatorRecordsResolve, (_This, Document) => { Found: Document["mark"] },
		HotstringsTerminatorStrings, (*) => { Word: "W" . _HotstringsTerminatorRecords.Found, Consumed: "C" })
	Rows := [{ Section: "hotstrings.personal.words" }, { Section: "hotstrings.rolls.hc" }, { Section: "hotstrings.personals.x" }]
	Images := [{ path: "over.toml", image: Map("content", "mark = 1") }, { path: "CONFIG.toml", image: Map("content", "mark = 2") }]
	try {
		HSE_WORD_TERMINATORS := "before"
		_SLV_WithPorts(Fakes, Body)
	} finally _HotstringsTerminatorRecords := Saved[1], HSE_WORD_TERMINATORS := Saved[2], HSE_CONSUMED_DELIMITERS := Saved[3]
	Body() {
		Publish := _HotstringsScopeLiveState("config.toml", Rows, Images)
		AssertEqual("words", _JoinParts(Personal), "a personal section the reset names is known first")
		AssertTrue(Given == Rows)
		for Name, Claimed in Map("hotstrings.terminator_states", 1, "hotstrings.terminator_consume", 1, "hotstrings.rolls", 0)
			AssertEqual(Claimed, Claim.Call({ Section: Name }), "the delimiters have their own owner: " . Name)
		AssertEqual(0, Swaps)
		AssertEqual("before", HSE_WORD_TERMINATORS, "nothing moves before the files are written")
		AssertEqual(1, Publish.Call())
		AssertEqual(1, Swaps, "the switches are swapped once")
		AssertEqual("mark = 2", _HotstringsTerminatorRecords.Source, "the delimiters are those of the rewritten file")
		AssertEqual("W2", HSE_WORD_TERMINATORS, "the end-of-word characters follow them")
		AssertEqual("C", HSE_CONSUMED_DELIMITERS)
		Message := ""
		try _HotstringsScopeLiveState("config.toml", Rows, [Images[1]])
		catch as Err
			Message := Err.Message
		AssertEqual("The hotstrings scope rendered no config.toml image.", Message)
	}
}
Test("scope live: the switches and delimiters it left are taken together (scope-live)", _SLV_LiveState)





; ====================================
; ====================================
; ======= 4/ One rebuild after =======
; ====================================
; ====================================

; Follows a reset with every owner replaced by a port that records its turn.
_SLV_Follow(Rebuild, Fail := "") {
	Seen := { turns: [], errors: [] }
	Turn(Name) => (_This, *) => (Seen.turns.Push(Name), Name == Fail ? _SLV_Throw("disk gone") : 0)
	RebuildPort(_This) {
		Seen.turns.Push("rebuild"), Seen.critical := A_IsCritical
		return Rebuild
	}
	Publish(_This, Overrides) {
		Seen.turns.Push("overrides " . Overrides)
	}
	Fakes := Map(_ParseOverrides, (_This, Path) => "of " . Path, _HotstringsScopePublishOverrides, Publish,
		_HS_InvalidatePersonalCache, Turn("personal"), _HS_InvalidateCaches, Turn("counts"),
		_DictionaryLayer_ApplyWritten, Turn("dictionary"), TypographyLayer_Sync, Turn("typography"),
		RebuildHotstringsLive, RebuildPort,
		LoggerError, (_This, Tag, Text, Values*) => Seen.errors.Push(Format(Text, Values*)))
	Seen.result := _SLV_WithPorts(Fakes, () => _HotstringsScopeFollow("over.toml"))
	Seen.after := A_IsCritical
	return Seen
}

_SLV_Throw(Message) {
	throw Error(Message)
}

_SLV_FollowOnce() {
	Seen := _SLV_Follow(1)
	AssertTrue(Seen.result is Integer && Seen.result == 1, "a rebuilt reset is done")
	AssertEqual("overrides of over.toml personal counts dictionary typography rebuild", _JoinParts(Seen.turns),
		"the delays and every cache are renewed before the one rebuild")
	AssertEqual(0, Seen.errors.Length)
	for Refused in [0, 2, "1", ""] {
		Seen := _SLV_Follow(Refused)
		AssertEqual(0, Seen.result, "a refused rebuild is not done")
		AssertEqual(1, Seen.errors.Length, "and it is reported once")
		AssertContains(Seen.errors[1], "refused")
	}
	Seen := _SLV_Follow(1, "counts")
	AssertEqual(0, Seen.result)
	AssertEqual("overrides of over.toml personal counts", _JoinParts(Seen.turns), "a failure stops there")
	AssertEqual(1, Seen.errors.Length)
	AssertContains(Seen.errors[1], "disk gone", "the report says what failed")
}
Test("scope live: a reset renews every owner, then rebuilds once (scope-live)", _SLV_FollowOnce)

; The rebuild lasts about a second: keys must reach the driver during it.
_SLV_FollowLeavesKeysFree() {
	Previous := A_IsCritical
	try {
		Critical(50)
		Held := A_IsCritical
		Assert(Held != 0, "the caller holds the thread")
		Seen := _SLV_Follow(1)
	} finally Critical(Previous)
	AssertEqual(1, Seen.result)
	AssertEqual(0, Seen.critical, "the rebuild runs interruptible")
	AssertEqual(Held, Seen.after, "the caller's hold is given back")
	AssertEqual(6, Seen.turns.Length, "it runs once")
}
Test("scope live: typing goes on during the rebuild (scope-live)", _SLV_FollowLeavesKeysFree)

_SLV_PublishedDelays() {
	global Features, _HotstringsOverrides, _HSResolveGen
	Saved := [Features, _HotstringsOverrides, _HSResolveGen]
	try {
		Features := ManifestBuildFeaturesMap()
		Features["hotstrings"]["expansion_delay"] := 0.5
		Entry := _HotstringsNewOverrideEntry()
		Entry.StoredOffset := 0.25
		Overrides := Map("rolls", Entry)
		_HotstringsScopePublishOverrides(Overrides)
		AssertTrue(_HotstringsOverrides == Overrides, "the file's overrides are the running ones")
		AssertEqual(0.75, Overrides["rolls"].Delay, "a delay follows the base just written")
		AssertEqual(Saved[3] + 1, _HSResolveGen, "delays already worked out are worked out again")
	} finally {
		Features := Saved[1], _HotstringsOverrides := Saved[2], _HSResolveGen := Saved[3]
		HotstringsResolveBumpGen()
	}
}
Test("scope live: the override delays follow the written base delay (scope-live)", _SLV_PublishedDelays)
