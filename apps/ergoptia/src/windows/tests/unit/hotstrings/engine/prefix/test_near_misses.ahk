; tests/unit/hotstrings/engine/prefix/test_near_misses.ahk

; ==============================================================================
; MODULE: Near Misses of a Trigger
; DESCRIPTION:
; What the statistics note at the end of a word: a trigger typed in full without
; its expansion, or a word one edit away from one, and nothing while the metrics
; are off or for a private entry.
; ==============================================================================

#Requires AutoHotkey v2.0

global _HNM_Metrics := true

_HNM_Distance() {
	for Row in [["abc", "abd", 1], ["abc", "xbc", 1], ["abc", "axc", 1], ["abc", "abc", 0], ["abc", "xyc", 0], ["abc", "acb", 0], ["abc", "ab", 1],
			["abc", "bc", 1], ["abc", "ac", 1], ["ab", "abc", 1], ["ab", "xab", 1], ["ab", "axb", 1], ["abc", "xy", 0], ["abcd", "xbd", 0],
			["ab", "ba", 0], ["aab", "ab", 1], ["abb", "ab", 1], ["abcd", "bcx", 0]]
		AssertTrue(_EditDistance1(Row[1], Row[2]) == Row[3], Row[1] . " and " . Row[2])
}
Test("near misses: one letter added, removed or changed is one edit (near-misses)", _HNM_Distance)

_HNM_First() {
	Triggers := Map()
	for Trigger in ["bonjour", "bonsoir", "bjr", "cdt", "zcdt", "cdtx"]
		Triggers[Trigger] := Trigger
	for Row in [["bonjoxr", "bonjour"], ["xonjour", "bonjour"], ["bonjou", "bonjour"], ["onjour", "bonjour"], ["bonjourr", "bonjour"], ["xbonjour", "bonjour"],
			["bonzoir", "bonsoir"], ["bonj", ""], ["bj", "bjr"], ["cdt", "cdtx"], ["cdy", "cdt"], ["dt", "cdt"], ["qq", ""]]
		AssertTrue(_NearMissFirst(Triggers, Row[1]) == Row[2], Row[1] . " is near « " . _NearMissFirst(Triggers, Row[1]) . " »")
	Triggers["bonzoirs"] := 1
	AssertTrue(_NearMissFirst(Triggers, "bonzoirz") == "bonzoirs", "a trigger added since is found")
	Triggers.Delete("bonzoirs"), Triggers["other"] := 1
	AssertTrue(_NearMissFirst(Triggers, "bonzoirz") == "", "one removed since is not")
	AssertTrue(_NearMissFirst(Map(), "abc") == "")
}
Test("near misses: the first trigger in order is the one noted (near-misses)", _HNM_First)

; What the end of the word Buffer writes, with a known set of triggers.
_HNM_Written(Buffer, Paused := false, Current := true) {
	global _TriggerSet, _Stub_AppendLogRows, _PrefixDeferredGeneration, _HNM_Metrics
	Saved := [_TriggerSet, _Stub_AppendLogRows, Keystats.initialized]
	_TriggerSet := Map("cdt", { Trigger: "Cdt", Output: "Cordialement", Category: "magickey" },
		"bonjour", { Trigger: "bonjour", Output: "Bonjour", Category: "magickey" },
		"secret", { Trigger: "secret", Output: "hidden", Category: "magickey", IsPrivate: true },
		"open", { Trigger: "open", Output: "shown", Category: "magickey", IsPrivate: false })
	_Stub_AppendLogRows := [], Keystats.initialized := _HNM_Metrics
	try {
		_CheckNearMiss(Buffer, _PrefixDeferredGeneration - (Current ? 0 : 1), Paused)
		Text := ""
		for Row in _Stub_AppendLogRows
			Text .= (A_Index > 1 ? " " : "") . Row["type"] . ":" . Row["trigger"] . ">" . Row["replacement"] . "@" . Row["h_type"]
		return Text
	} finally _TriggerSet := Saved[1], _Stub_AppendLogRows := Saved[2], Keystats.initialized := Saved[3]
}

_HNM_WordEnds() {
	global _HNM_Metrics
	Family := "@" . KL_HotstringFamily("magickey")
	AssertTrue(_HNM_Written("un cdt") == "manual_typed_known_trigger:Cdt>Cordialement" . Family, "typed in full: " . _HNM_Written("un cdt"))
	AssertTrue(_HNM_Written("un CDT") == "manual_typed_known_trigger:Cdt>Cordialement" . Family, "in capitals too")
	AssertTrue(_HNM_Written("bonjout") == "hotstring_near_miss:bonjour>Bonjour" . Family, "one letter off")
	AssertTrue(_HNM_Written("open") == "manual_typed_known_trigger:open>shown" . Family)
	for Buffer in ["", "c", "un c", "rien", "secret", "secre", "cdt "]
		AssertTrue(_HNM_Written(Buffer) == "", "nothing for « " . Buffer . " »")
	AssertTrue(_HNM_Written("cdt", true) == "", "nothing while paused")
	AssertTrue(_HNM_Written("cdt", false, false) == "", "nothing for a word already left")
	_HNM_Metrics := false
	try AssertTrue(_HNM_Written("cdt") == "", "nothing while the metrics are off")
	finally _HNM_Metrics := true
}
Test("near misses: the end of a word notes the trigger it nearly was (near-misses)", _HNM_WordEnds)
