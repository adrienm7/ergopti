; tests/unit/keyboard/engine/tap_hold/test_home_row_machine_play.ahk

; ==============================================================================
; MODULE: The home row machine, event by event
; DESCRIPTION:
; What the shared corpus does not hold: the exact limits of each time, keys pressed
; before the machine heard of them, two holders of one modifier, what a stop leaves,
; the reasons told, and settings that make no machine.
;
; FEATURES & RATIONALE:
; 1. A step reads "event | what leaves | the reason told". "(U)" is a key the machine
;    leaves to its host, "U" one it sends, "-U" its release, "=U" its repeat, "+ctrl" a
;    modifier going down, "-ctrl" up, "-ctrl?" up with nothing struck under it.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ A home row to play =======
; =====================================
; =====================================

; Records what leaves the machine and why; Refuse names a modifier it fails to press.
class _THHR_PlayHost {
	Layer := false
	Held := false
	Refuse := ""
	Refs := false
	Out := ""
	Why := ""

	Say(Text) {
		this.Out .= (this.Out == "" ? "" : " ") . Text
	}
	Emit(Kind, Name, Value, Detail) {
		if (Kind == "modifier") {
			if (Name == this.Refuse && Value == 1)
				throw OSError(5)
			this.Say((Value == 1 ? "+" : "-") . Name . (Detail ? "?" : ""))
		} else {
			AssertEqual("key", Kind, "the machine emits keys and modifiers only")
			this.Say((Value == 1 ? "" : "-") . Name . (this.Refs ? "<" . Detail . ">" : ""))
		}
	}
	LayerActive() => this.Layer
	ModifierHeld() => this.Held
	Trace(Key, Became, Why, WaitedMs) {
		this.Why .= (this.Why == "" ? "" : ", ") . Key . " " . Became . " " . Why . " " . WaitedMs
	}
}

; S, D and F under the left hand, J and K under the right hold a modifier; R and U
; are the letters beside them. Changes are pairs of a setting's name and its value.
_THHR_PlaySettings(Changes*) {
	Settings := Map("keys", Map("S", "alt", "D", "shift", "F", "ctrl", "J", "ctrl", "K", "shift"),
		"hands", Map("S", "left", "D", "left", "F", "left", "R", "left", "J", "right", "K", "right", "U", "right"),
		"flow", _HomeRowSetOf(["S", "D", "F", "R", "J", "K", "U", "Space"]), "modifiers", _HomeRowSetOf(["LShift"]),
		"one_shot", _HomeRowSetOf(["S", "D", "F"]), "escape", "Esc", "tap_hold", true, "opposite_hand", true,
		"hold_ms", 200, "prior_idle_ms", 150, "quick_tap_ms", 175, "lone_tap_ms", 500)
	Loop Changes.Length // 2
		Settings[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return Settings
}

; Plays one event: "down F 40", "tick 200", "lost R 500" (the hand no longer holds R).
_THHR_PlayEvent(Machine, Host, Text) {
	static Values := Map("up", 0, "down", 1, "repeat", 2), Signs := Map("up", "-", "down", "", "repeat", "=")
	Parts := StrSplit(Text, " "), Op := Parts[1], At := Integer(Parts[Parts.Length])
	switch Op {
		case "down", "up", "repeat":
			Took := Host.Refs ? Machine.Event(Parts[2], Values[Op], At, "at" . At) : Machine.Event(Parts[2], Values[Op], At)
			if !Took
				Host.Say("(" . Signs[Op] . Parts[2] . ")")
		case "tick": Machine.Tick(At)
		case "click": Machine.Pointer()
		case "stop": Machine.ReleaseAll(At)
		case "type": Machine.TypeWaiting(At)
		case "lost": Machine.Reconcile((Key) => Key != Parts[2], At)
		case "layer": Host.Layer := Parts[2] == "on"
		case "held": Host.Held := Parts[2] == "on"
		default: throw ValueError("Unknown home row event.", -1, Text)
	}
}

; Plays Steps into Machine and answers every step that did not go as written, "" for
; none; a step without its second bar says nothing of the reason.
_THHR_PlaySteps(Machine, Host, Steps, Title) {
	Wrong := ""
	for Step in Steps {
		Parts := StrSplit(Step, "|", " ")
		Host.Out := "", Host.Why := ""
		_THHR_PlayEvent(Machine, Host, Parts[1])
		Wanted := Parts.Length > 1 ? Parts[2] : ""
		if (Host.Out !== Wanted)
			Wrong .= Format("{1}, {2}: '{3}' left, not '{4}'`n", Title, Parts[1], Host.Out, Wanted)
		if (Parts.Length > 2 && Host.Why !== Parts[3])
			Wrong .= Format("{1}, {2}: told '{3}', not '{4}'`n", Title, Parts[1], Host.Why, Parts[3])
	}
	return Wrong
}

; Plays rows of [what it shows, the settings it changes, the steps], each on a machine
; of its own, and answers every step that did not go as written.
_THHR_PlayAll(Rows) {
	Wrong := ""
	for Row in Rows {
		Host := _THHR_PlayHost()
		Wrong .= _THHR_PlaySteps(HomeRowMachine(_THHR_PlaySettings(Row[2]*), Host), Host, Row[3], Row[1])
	}
	return Wrong
}





; =====================================
; =====================================
; ======= 2/ Letter or modifier =======
; =====================================
; =====================================

_THHR_LettersAtOnce() {
	AssertEqual("", _THHR_PlayAll([
		["the flow of typing", [], ["down U 0 | (U)", "down F 80 | F | F letter typing 0", "down R 120 | (R)", "up R 150 | (-R)",
			"repeat F 600 | (=F)", "up F 700 | -F", "up U 710 | (-U)"]],
		["a tapped letter is typing too", [], ["down F 0", "up F 40 | F -F | F letter released_first 40",
			"down D 100 | D | D letter typing 0"]],
		["a quick second tap", ["prior_idle_ms", 0], ["down F 0", "up F 50 | F -F", "down F 224 | F | F letter quick_tap 0"]],
		["a modifier of the user's own", [], ["held on 0", "down F 10 | F | F letter modifier_held 0"]],
		["the other hand's hold", [], ["down F 0", "tick 200 | +ctrl | F modifier delay 200", "down J 300 | J | J letter shortcut 0"]],
		["a letter beside it", [], ["down F 0", "down R 50 | F R | F letter same_hand 50"]],
		["a home row key beside it, tapped", [], ["down F 0", "down D 50 | | ",
			"up D 90 | F D -D | F letter same_hand 90, D letter typing 0"]],
		["an armed one-shot", [], ["layer on 0", "down F 10 | +ctrl", "up F 20 | -ctrl?", "layer off 30",
			"down J 900 | +ctrl J | J letter one_shot 0"]],
		["the home row modifiers off", ["tap_hold", false], ["down F 0 | F | ", "up F 30 | -F"]],
	]))
}
Test("home row machine: a letter that need not wait goes out at once (home-row-at-once)", _THHR_LettersAtOnce)

_THHR_LettersThatWait() {
	AssertEqual("", _THHR_PlayAll([
		["an arrow is no typing", [], ["down Left 0 | (Left)", "up Left 20 | (-Left)", "down F 50 | | ", "up F 90 | F -F"]],
		["nor a rolled arrow", [], ["down F 0", "down Left 20", "up F 40 | F Left -F", "down D 155 | | ", "up D 190 | D -D"]],
		["nor a letter on a layer", [], ["layer on 0", "down U 10 | (U)", "layer off 20", "down F 50 | | "]],
		["nor a home row key on a layer", ["one_shot", Map()], ["layer on 0", "down K 10 | K", "up K 20 | -K", "layer off 30",
			"down F 50 | | "]],
		["nor the key of a shortcut", [], ["down F 0", "tick 200 | +ctrl", "down U 300 | U", "up U 320 | -U", "up F 340 | -ctrl",
			"down J 400 | | "]],
		["the machine's own modifier is not the user's", [], ["down F 0", "tick 200 | +ctrl", "held on 210", "down D 300 | | ",
			"tick 500 | +shift | D modifier delay 200"]],
		["the other hand when the rule is off", ["opposite_hand", false], ["down F 0", "tick 200 | +ctrl", "down J 300 | | ",
			"up J 340 | J -J"]],
		["two keys under no hand", ["hands", Map("K", "right")], ["down F 0", "tick 200 | +ctrl", "down D 300 | | ",
			"tick 500 | +shift"]],
		["a hand against no hand", ["hands", Map("K", "right")], ["down F 0", "tick 200 | +ctrl",
			"down K 300 | K | K letter shortcut 0"]],
		["a one-shot still held is no hold of the other hand", [], ["layer on 0", "down F 10 | +ctrl | F modifier one_shot 0",
			"layer off 20", "down J 100 | | ", "up J 150 | J -J", "up F 200 | -ctrl", "down U 5000 | (U)"]],
	]))
}
Test("home row machine: a letter waits when nothing says it is one (home-row-waits)", _THHR_LettersThatWait)

_THHR_WhileItWaits() {
	AssertEqual("", _THHR_PlayAll([
		["the repeats wait too", [], ["down F 0", "repeat F 100", "repeat U 110", "tick 200 | +ctrl", "repeat F 300",
			"repeat U 310 | (=U)", "up F 400 | -ctrl? F -F"]],
		["a second press is a repeat", [], ["down F 0", "tick 200 | +ctrl", "down F 230", "up F 400 | -ctrl? F -F"]],
		["a real modifier tapped decides nothing", [], ["down F 0", "down LShift 40", "up LShift 90",
			"tick 200 | +ctrl LShift -LShift | F modifier delay 200"]],
		["an event after the delay finds the modifier", [], ["down F 0",
			"up F 300 | +ctrl -ctrl? F -F | F modifier delay 300"]],
		["a nested key after the delay", [], ["down F 0", "down U 40", "up U 300 | +ctrl U -U | F modifier delay 300"]],
		["the release of a key struck before the start", [], ["up R 0 | (-R)", "down F 1000", "up R 1050",
			"up F 1100 | F -R -F"]],
		["the same under a hold", [], ["down F 0", "tick 200 | +ctrl", "up R 300 | (-R)", "up F 900 | -ctrl?"]],
	]))
}
Test("home row machine: what comes while a letter waits (home-row-waiting)", _THHR_WhileItWaits)





; ===================================
; ===================================
; ======= 3/ Modifiers let go =======
; ===================================
; ===================================

_THHR_LoneModifiers() {
	AssertEqual("", _THHR_PlayAll([
		["at the last ms it is still a letter", [], ["down F 0", "tick 200 | +ctrl", "up F 500 | -ctrl? F -F",
			"down D 600 | D | D letter typing 0", "up D 640 | -D", "down F 2000", "up F 2040 | F -F"]],
		["a ms later it types nothing", [], ["down F 0", "tick 200 | +ctrl", "up F 501 | -ctrl?", "down D 600 | | "]],
		["the window counts from the press", [], ["down F 1000", "tick 1200 | +ctrl", "up F 1450 | -ctrl? F -F"]],
		["the letters of a hand come out in the order struck", ["hold_ms", 100], ["down D 0", "down F 10", "tick 110 | +shift +ctrl",
			"up F 200 | -shift? -ctrl? D -D F -F", "up D 220"]],
		["without the rule both hands were letters", ["opposite_hand", false], ["down F 0", "tick 200 | +ctrl", "down K 300",
			"tick 500 | +shift", "up F 500 | -ctrl? -shift? F -F K -K", "up K 600"]],
		["a key under no hand", ["hands", Map("K", "right")], ["down F 0", "tick 200 | +ctrl", "up F 450 | -ctrl? F -F",
			"down U 900 | (U)"]],
		["a click", [], ["down F 0", "tick 200 | +ctrl", "click 250", "up F 300 | -ctrl"]],
		["a click under a one-shot", [], ["layer on 0", "down F 10 | +ctrl", "click 20", "up F 40 | -ctrl", "layer off 50",
			"down U 90 | (U)"]],
		["Escape under a modifier is a shortcut", [], ["down F 0", "tick 200 | +ctrl", "down Esc 300 | Esc", "up Esc 320 | -Esc",
			"up F 340 | -ctrl"]],
	]))
}
Test("home row machine: a modifier nothing used was a letter, for a time (home-row-lone)", _THHR_LoneModifiers)

_THHR_TwoHolders() {
	AssertEqual("", _THHR_PlayAll([["both index fingers hold Ctrl", ["opposite_hand", false], ["down F 0", "down J 10", "tick 210 | +ctrl",
		"down U 250 | U", "up U 260 | -U", "up F 300", "up J 310 | -ctrl",
		"down F 1000", "tick 1200 | +ctrl", "down U 1250 | U", "up F 1300 | -ctrl", "up U 1320 | (-U)"]]]))
}
Test("home row machine: a modifier two keys hold goes up with the last (home-row-two-holders)", _THHR_TwoHolders)

_THHR_OneShots() {
	AssertEqual("", _THHR_PlayAll([
		["another key's release leaves the wrapped key its modifier", [], ["down R 0 | (R)", "layer on 5", "down F 100 | +ctrl",
			"up F 150 | -ctrl?", "layer off 200", "down U 300 | +ctrl U", "up R 320 | -R", "up U 340 | -U -ctrl", "down U 900 | (U)"]],
		["a second tap cancels its own modifier only", [], ["layer on 0", "down F 10 | +ctrl", "up F 20 | -ctrl?",
			"down D 30 | +shift", "up D 40 | -shift?", "down F 50 | +ctrl | F modifier one_shot_cancel 0", "up F 60 | -ctrl?",
			"layer off 70", "down U 900 | +shift U", "up U 940 | -U -shift"]],
		["Escape forgets them, and is Escape again", [], ["layer on 0", "down F 10 | +ctrl", "up F 20 | -ctrl?", "layer off 30",
			"down Esc 40", "up Esc 50", "down Esc 60 | (Esc)", "up Esc 70 | (-Esc)", "down U 900 | (U)"]],
	]))
}
Test("home row machine: a one-shot is for the next key alone (home-row-one-shot)", _THHR_OneShots)

; A press the host could not make has no release: Windows would see a modifier go up
; that never went down, and a lone Alt or Win release opens a menu.
_THHR_RefusedModifier() {
	Host := _THHR_PlayHost()
	Machine := HomeRowMachine(_THHR_PlaySettings(), Host)
	AssertEqual("", _THHR_PlaySteps(Machine, Host, ["layer on 0", "down F 10 | +ctrl", "up F 20 | -ctrl?", "down S 30 | +alt", "up S 40 | -alt?",
		"layer off 50"], "arming"))
	Host.Refuse := "ctrl"
	AssertThrows(() => Machine.Event("U", 1, 900), "the host's failure is told")
	Host.Refuse := ""
	AssertEqual("", _THHR_PlaySteps(Machine, Host, ["up U 940 | -U -ctrl", "down U 1000 | (U)"], "after the failure"))
}
Test("home row machine: a modifier never pressed is never released (home-row-refused-modifier)", _THHR_RefusedModifier)





; ===================================
; ===================================
; ======= 4/ Stops and losses =======
; ===================================
; ===================================

_THHR_Stops() {
	AssertEqual("", _THHR_PlayAll([
		["the newest modifier goes up first", [], ["down F 0", "down D 20", "tick 220 | +ctrl +shift", "stop 250 | -shift? -ctrl?",
			"down U 300 | (U)", "up F 310", "up D 320"]],
		["a used modifier is told used", [], ["down F 0", "tick 200 | +ctrl", "down U 220 | U", "stop 250 | -ctrl"]],
		["the modifier around a key", [], ["layer on 0", "down F 10 | +ctrl", "up F 20 | -ctrl?", "layer off 30",
			"down U 900 | +ctrl U", "stop 920 | -ctrl", "up U 940 | (-U)"]],
		["typing is forgotten", [], ["down U 0 | (U)", "up U 40 | (-U)", "stop 50", "down F 100 | | ", "up F 140 | F -F", "stop 150",
			"down F 160 | | "]],
		["what waits is typed, each letter once", [], ["down F 0", "down D 20", "type 50 | F D | F letter stopped 50", "up D 60 | -D",
			"up F 70 | -F", "down J 1000 | | ", "up J 1040 | J -J"]],
	]))
}
Test("home row machine: a stop leaves nothing down (home-row-stop)", _THHR_Stops)

; The lock screen takes the releases of the keys down as it comes.
_THHR_LostReleases() {
	AssertEqual("", _THHR_PlayAll([
		["an ordinary key", [], ["down R 0 | (R)", "lost R 500 | -R", "lost R 600", "down R 700 | (R)"]],
		["only the key that is up", [], ["down F 0", "tick 200 | +ctrl", "down U 300 | U", "lost U 900 | -U", "lost F 950 | -ctrl",
			"down F 2000", "up F 2040 | F -F"]],
	]))
}
Test("home row machine: a release that never came is made good (home-row-lost-release)", _THHR_LostReleases)

; Each row: what is forgotten, the steps before Forget, those after it.
_THHR_Forgotten() {
	Rows := [
		["a hold, a letter that waits and a release behind it", ["down F 0", "tick 200 | +ctrl", "down D 300", "up R 320"],
			["up F 330", "up D 340", "down R 350 | (R)", "up R 360 | (-R)", "down F 1000", "tick 1200 | +ctrl", "up F 2000 | -ctrl?"]],
		["a letter just typed", ["down F 0", "up F 40 | F -F"], ["down F 60 | | ", "up F 90 | F -F"]],
		["an armed one-shot", ["layer on 0", "down F 10 | +ctrl", "up F 20 | -ctrl?", "layer off 30"], ["down U 900 | (U)"]],
	]
	for Row in Rows {
		Host := _THHR_PlayHost()
		Machine := HomeRowMachine(_THHR_PlaySettings(), Host)
		AssertEqual("", _THHR_PlaySteps(Machine, Host, Row[2], Row[1]))
		Host.Out := ""
		Machine.Forget()
		AssertEqual("", Host.Out, Row[1] . ": nothing is sent")
		AssertTrue(Machine.IsIdle(), Row[1] . ": nothing is left to decide")
		AssertEqual("", _THHR_PlaySteps(Machine, Host, Row[3], Row[1]))
	}
}
Test("home row machine: what is forgotten sends nothing, then or later (home-row-forget)", _THHR_Forgotten)





; ==========================================
; ==========================================
; ======= 5/ What its host relies on =======
; ==========================================
; ==========================================

; The host sends each key under the modifiers of its own press, which Ref names.
_THHR_References() {
	Host := _THHR_PlayHost(), Host.Refs := true
	Machine := HomeRowMachine(_THHR_PlaySettings(), Host)
	AssertEqual("", _THHR_PlaySteps(Machine, Host, ["down F 0", "down LShift 30", "up F 60 | F<at0> LShift<at30> -F<at60>", "up LShift 80 | (-LShift)",
		"down F 1000", "tick 1200 | +ctrl", "up F 1300 | -ctrl? F<at1000> -F<at1000>",
		"down R 2000 | (R)", "lost R 2500 | -R<>"], "refs"))
	Host.Out := ""
	Machine.Event("F", 1, 5000), Machine.Event("F", 0, 5040)
	AssertEqual("F<> -F<>", Host.Out, "an event that names nothing")
}
Test("home row machine: each key leaves with its own event's reference (home-row-ref)", _THHR_References)

_THHR_RefusedSettings() {
	Rows := []
	for Name in ["keys", "hands", "flow", "modifiers", "one_shot"]
		Rows.Push([Name, "", "Home row modifiers need the table " . Name . "."])
	for Name in ["hold_ms", "prior_idle_ms", "quick_tap_ms", "lone_tap_ms"]
		for Value in ["", 1.5, -1]
			Rows.Push([Name, Value, "Home row modifiers need " . Name . " in whole ms."])
	for Row in Rows {
		Settings := _THHR_PlaySettings(Row[1], Row[2]), Told := "nothing", Place := "", Asked := 0
		try {
			Asked := A_LineNumber + 1
			HomeRowMachine(Settings, _THHR_PlayHost())
		} catch ValueError as Refusal {
			Told := Refusal.Message, Place := Refusal.What . ":" . Refusal.Line
		}
		AssertEqual(Row[3], Told, Row[1] . " = '" . Row[2] . "'")
		AssertEqual("HomeRowMachine.Prototype.__New:" . Asked, Place, "the error points at who gave the settings")
		Settings.Delete(Row[1])
		AssertThrows(() => HomeRowMachine(Settings, _THHR_PlayHost()), Row[1] . " left out")
	}
	Zero := _THHR_PlaySettings("hold_ms", 0, "prior_idle_ms", 0, "quick_tap_ms", 0, "lone_tap_ms", 0)
	AssertTrue(HomeRowMachine(Zero, _THHR_PlayHost()).IsIdle(), "no time at all is a choice")
}
Test("home row machine: settings it cannot run are refused by name (home-row-refused-settings)", _THHR_RefusedSettings)
