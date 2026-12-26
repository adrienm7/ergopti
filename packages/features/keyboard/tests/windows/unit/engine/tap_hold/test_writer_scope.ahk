; tests/unit/keyboard/engine/tap_hold/test_writer_scope.ahk

; ==============================================================================
; MODULE: Tap-Hold Preset Scope
; DESCRIPTION:
; « Restore recommended values » and « Clear » replace the whole preset: which
; file they own, the image they give, and what the running driver holds once
; they are committed. A refused one follows nothing.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The owner =======
; ============================
; ============================

_THWR_ScopeOwnerArguments(Target) {
	Paths := "Tap-hold scope requires explicit file paths."
	for Row in [[Paths, 5, "d", "clear", ""], [Paths, "", "d", "clear", ""], [Paths, "p", 5, "clear", ""], [Paths, "p", "", "clear", ""],
			["Tap-hold scope requires the layers folder as a path or an empty string.", "p", "d", "clear", 5],
			["Unknown tap-hold preset operation.", "p", "d", "reset", ""]]
		_THWR_Throws("owner case " . A_Index, Row[1], ObjBindMethod(TapHoldScopeOwner, "Call", Row[2], Row[3], Row[4], Row[5]))
	Owner := TapHoldScopeOwner(Target, "d", "recommended")
	AssertEqual("recommended", Owner.mode)
	AssertEqual(Target, _THWR_Lines(Owner.paths), "without a folder the preset file is the only one")
}
Test("tap-hold scope: an owner needs its two files and one of the two operations",
	() => _THWR_In(_THWR_ScopeOwnerArguments))

_THWR_ScopeBuildRefusals(Target) {
	Defaults := _THWR_Preset(Target, '[tap_hold.keys.tab]`ntap_action = "copy"`n')
	Empty := _THWR_File(Target, "empty", "[tap_hold.retired_delays]`ntab = 0.2`n")
	Restore := (Preset := Defaults) => ObjBindMethod(TapHoldScopeOwner(Target, Preset, "recommended"), "Build")
	Hollow := "The canonical tap-hold preset is unreadable or empty."
	; A current file needs no migration, so the preset is not read before its own check.
	Assert(FSWriteDurable(Target, _THWR_Stamp()))
	_THWR_Throws("no preset", "The canonical tap-hold preset is missing.", Restore(Target . ".none"))
	_THWR_Throws("an empty preset", Hollow, Restore(Empty))
	_THWR_Throws("an unread preset", Hollow, Restore(), [[TOML_UnreadableFile, (*) => 1]])
	_THWR_Throws("a preset of another build", "The canonical tap-hold preset contains an unknown field.", Restore(),
		[[LoadTapHoldToml, (*) => Map("keys", Map("tab", Map("future", "x")))]])
	Refused := "The tap-hold source changed or its scoped image could not be rendered."
	Good := Map("status", "ok", "kind", "rendered", "source_present", 1, "source_content", _THWR_Stamp())
	for Name, Value in Map("status", "failed", "kind", "unchanged", "source_present", 0, "source_content", "# other`n") {
		Image := Good.Clone()
		Image[Name] := Value
		_THWR_Throws("an image whose " . Name . " is wrong", Refused, Restore(), [[_TH_BuildSemanticImage, _THWR_Say.Bind(Image)]])
	}
	_THWR_Throws("no image", Refused, Restore(), [[_TH_BuildSemanticImage, (*) => 5]])
	_THWR_WriteInvalidUtf8(Target)
	_THWR_Throws("a file that is not UTF-8", "The tap-hold source cannot be read.", Restore())
}
Test("tap-hold scope: a preset or a file that cannot be read replaces nothing",
	() => _THWR_In(_THWR_ScopeBuildRefusals))

; The keys the driver reads from a file's text.
_THWR_KeysOf(Text) => LoadTapHoldToml("unused.toml", "", Map("source_present", 1, "source_content", Text))["keys"]

_THWR_ScopeImages(Target) {
	Defaults := _THWR_Preset(Target, '[tap_hold.keys.tab]`nenabled = true`ntap_action = "copy"`n')
	Source := _THWR_Stamp() . "[tap_hold]`ninherit_defaults = true`ntime_activation_seconds = 0.3`n"
		. '[tap_hold.keys.tab]`ntap_action = "enter"`nhold_modifier = "alt"`n[tap_hold.keys.space]`ntap_action = "enter"`n'
		. '[private]`nnote = "keep"`n'
	Assert(FSWriteDurable(Target, Source))
	Content := (Mode) => TapHoldScopeOwner(Target, Defaults, Mode).Build()[1].image["content"]
	Cleared := TOML_ParseDocument(Content.Call("clear"))
	Left := Cleared.Get("tap_hold", Map())
	AssertEqual(0, _THWR_KeysOf(Content.Call("clear")).Count, "a clear leaves no key")
	Assert(!Left.Has("inherit_defaults") && !Left.Has("time_activation_seconds"), "no inherited preset and no delay either")
	AssertEqual("keep", Cleared["private"]["note"], "what the tap-holds do not own stays")
	Text := Content.Call("recommended")
	AssertContains(Text, "enabled = true", "a preset's switch is written as a Boolean")
	Restored := TOML_ParseDocument(Text)["tap_hold"]
	Assert(!Restored.Has("inherit_defaults") && !Restored.Has("time_activation_seconds"), "a restore writes the keys only")
	AssertEqual(1, _THWR_KeysOf(Text).Count, "a key the preset does not name goes")
	AssertEqual("copy", Restored["keys"]["tab"]["tap_action"])
	Assert(!Restored["keys"]["tab"].Has("hold_modifier"), "so does a field it leaves out")
	FileDelete(Target)
	Absent := TapHoldScopeOwner(Target, Defaults, "clear").Build()[1].image
	AssertEqual("", Absent["content"], "clearing an absent file creates none")
	Assert(!FileExist(Target))
}
Test("tap-hold scope: a clear and a restore replace every key and keep the rest of the file",
	() => _THWR_In(_THWR_ScopeImages))





; ===============================
; ===============================
; ======= 2/ Applied live =======
; ===============================
; ===============================

; Runs one scope with ConfigScopeApply answered by the test.
_THWR_ApplyScope(Status, Options, Posture := "Off") {
	Seen := { follows: [], live: 0, postures: [] }
	Settle(Self, Scope, Mode, Providers, Given) {
		Seen.scope := Scope, Seen.mode := Mode, Seen.owner := Given["preset_owner"], Seen.live := Given["live"]
		Seen.postures.Push(A_IsCritical)
		return Map("status", Status)
	}
	Follow(Args*) {
		Seen.follows.Push(Args)
		Seen.postures.Push(A_IsCritical)
	}
	Options["follow"] := Follow
	Previous := Critical(Posture)
	try {
		Seen.heard := _THWR_Listen(TapHoldScopeApply.Bind("clear", Options), [[ConfigScopeApply, Settle]])
		Seen.after := A_IsCritical ? "On" : "Off"
	} finally Critical(Previous)
	return Seen
}

_THWR_ScopeIsFollowed(Target) {
	global _SharedDir, TapHold
	Rebuild := (*) => 0
	for Posture in ["Off", "On"] {
		Seen := _THWR_ApplyScope("committed", Map("rebuild", Rebuild), Posture)
		AssertEqual("", Seen.heard.thrown)
		AssertEqual("committed", Seen.heard.result["status"], "the caller gets the receipt")
		AssertEqual("Tap-hold scope 'clear' applied live, without a reload.", _THWR_Lines(Seen.heard.infos))
		AssertEqual(1, Seen.follows.Length, "the menu follows once")
		AssertEqual(3, Seen.follows[1].Length)
		AssertEqual("scope_clear", Seen.follows[1][1])
		AssertEqual("", Seen.follows[1][2], "a scope names no single key")
		Assert(Seen.follows[1][3] == Rebuild, "the caller's rebuild is used")
		AssertEqual(0, Seen.postures[1] + Seen.postures[2] + Seen.heard.critical, "files are written outside Critical")
		AssertEqual(Posture, Seen.after)
	}
	AssertEqual(Target, Seen.owner.path, "the tray's file and the shipped preset are the defaults")
	AssertEqual(_SharedDir . "\tap_hold\data\defaults.toml", Seen.owner.defaults)
	AssertEqual("", Seen.owner.layers)
	_THWR_Strict("without a rebuild of its own", 0, _THWR_ApplyScope("committed", Map()).follows[1][3])
	Named := _THWR_ApplyScope("refused", Map("tap_hold_path", Target . ".other", "tap_hold_defaults", Target . ".preset"))
	AssertEqual(Target . ".other", Named.owner.path)
	AssertEqual(Target . ".preset", Named.owner.defaults)
	AssertEqual("refused", Named.heard.result["status"])
	AssertEqual(0, Named.follows.Length, "a refused scope changes no menu")
	AssertEqual("", _THWR_Lines(Named.heard.infos), "and is not announced as applied")
	Saved := TapHold
	try {
		for Case_ in ["a value", "nothing"] {
			TapHold := 5
			if (A_Index == 2)
				TapHold := unset
			_THWR_Throws("a live state of " . Case_, "Tap-hold scope requires initialized runtime state.",
				TapHoldScopeApply.Bind("clear"))
		}
	} finally TapHold := Saved
}
Test("tap-hold scope: a committed scope is followed once and announced, a refused one never",
	() => _THWR_In(_THWR_ScopeIsFollowed))

; Builds the live swap of Rows and Images over a recording state owner.
_THWR_LiveSwap(Target, Rows, Images) {
	Seen := { claimed: [], desired: "none", order: 0 }
	Swap(Self, Given, ClaimFn, Desired) {
		Seen.desired := Desired
		for Row in Given
			Seen.claimed.Push(ClaimFn.Call(Row))
		return () => Seen.order += 1
	}
	Seen.publish := _THWR_Doors([[ConfigScopeDesiredStateSwap, Swap]],
		() => _TH_ScopeLiveState(Target, Target . ".preset", Rows, Images))
	return Seen
}

_THWR_ScopeLiveMap(Target) {
	_THWR_Preset(Target, '[tap_hold.keys.space]`ntap_action = "paste"`n')
	Image := (Path) => { path: Path, image: Map("content", _THWR_Stamp() . '[tap_hold.keys.tab]`ntap_action = "copy"`n') }
	for Path in [Target, StrUpper(Target)] {
		Desired := _THWR_LiveSwap(Target, [], [Image.Call(Path), Image.Call(Target . ".layers")]).desired
		AssertEqual("copy", Desired["keys"]["tab"]["tap_action"], "the rewritten file is what the driver now holds")
	}
	; A layer file alone is no tap-hold change.
	Other := _THWR_LiveSwap(Target, [], [Image.Call(Target . ".layers")])
	Assert(!(Other.desired is Map), "without a rewritten tap-hold file the keys stay as they are")
	_THWR_Strict("publishing", 1, Other.publish.Call())
	AssertEqual(1, Other.order, "the state is swapped once")
}
Test("tap-hold scope: the live map is the rewritten tap-hold file and no other",
	() => _THWR_In(_THWR_ScopeLiveMap))

_THWR_ScopeTimings(Target) {
	global TAP_HOLD_LONE_TAP_MAX_MS, ONE_SHOT_SHIFT_TIMEOUT_SEC
	Saved := [TAP_HOLD_LONE_TAP_MAX_MS, ONE_SHOT_SHIFT_TIMEOUT_SEC]
	Lone := ConfigLeaf.LONE_MODIFIER_TAP_MAX_MS, Sticky := ConfigLeaf.STICKY_TIMEOUT_MS
	Row := (Key, Fields) => (Fields.Section := ConfigLeaf.TAP_HOLDS, Fields.Key := Key, Fields)
	Expect(Label, Rows, LoneMs, StickyMs) {
		TAP_HOLD_LONE_TAP_MAX_MS := 111, ONE_SHOT_SHIFT_TIMEOUT_SEC := 2.22
		Seen := _THWR_LiveSwap(Target, Rows, [])
		AssertEqual(111, TAP_HOLD_LONE_TAP_MAX_MS, "nothing changes before the files are committed")
		_THWR_Strict(Label, 1, Seen.publish.Call())
		AssertEqual(LoneMs, TAP_HOLD_LONE_TAP_MAX_MS, Label)
		AssertEqual(StickyMs, TapHoldOneShotTimeoutMs(), Label)
		return Seen.claimed
	}
	DefaultLone := ManifestDefaultFor(ConfigKey.TAP_HOLDS_LONE_MODIFIER_TAP_MAX_MS)
	DefaultSticky := TimingsGet("tap_hold", "one_shot_shift_timeout_ms")
	Assert(DefaultLone != 111 && DefaultSticky != 2220, "the starting values are not the defaults")
	try {
		Expect("no timing", [], 111, 2220)
		Expect("written values", [Row(Lone, { Value: 300 }), Row(Sticky, { Value: 1500 })], 300, 1500)
		Expect("a zero is a value", [Row(Lone, { Value: 0 }), Row(Sticky, { Value: 0 })], 0, 0)
		Expect("removed values", [Row(Lone, { Delete: true }), Row(Sticky, { Delete: true })], DefaultLone, DefaultSticky)
		Expect("values marked as kept", [Row(Lone, { Delete: 0, Value: 300 }), Row(Sticky, { Delete: 0, Value: 1500 })], 300, 1500)
		Expect("one of them", [Row(Lone, { Value: 300 })], 300, 2220)
		Expect("the other one", [Row(Sticky, { Value: 1500 })], 111, 1500)
		Claimed := Expect("a leaf no Windows owner reads", [Row("enabled", { Value: 1 }),
			{ Section: "shortcuts", Key: Lone, Value: 300 }], 111, 2220)
		_THWR_Strict("a tap-hold row is the scope's own", 1, Claimed[1])
		_THWR_Strict("another section's row is not", 0, Claimed[2])
	} finally TAP_HOLD_LONE_TAP_MAX_MS := Saved[1], ONE_SHOT_SHIFT_TIMEOUT_SEC := Saved[2]
}
Test("tap-hold scope: the two tap-hold timings take their written value or their default",
	() => _THWR_In(_THWR_ScopeTimings))
