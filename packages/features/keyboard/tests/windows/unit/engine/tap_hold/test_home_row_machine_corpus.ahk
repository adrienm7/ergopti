; tests/unit/keyboard/engine/tap_hold/test_home_row_machine_corpus.ahk

; ==============================================================================
; MODULE: The home row machine over the shared corpus
; DESCRIPTION:
; Each case of _shared/tests/corpus/home_row/vectors.json, played into
; HomeRowMachine with a host that records: what leaves at every step, in order, why,
; and what is armed or due after it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ A host to record =======
; ===================================
; ===================================

; What the machine tells its host, as the corpus writes it.
class _THHR_CorpusHost {
	Layer := false
	Modifier := false
	Out := ""
	Why := ""

	Say(Text) {
		this.Out .= (this.Out == "" ? "" : " ") . Text
	}
	Emit(Kind, Name, Value, Detail) {
		switch Kind {
			case "modifier": this.Say((Value == 1 ? "+" : "-") . Name . (Detail ? "?" : ""))
			case "key": this.Say((Value == 1 ? "" : "-") . Name)
			default: throw ValueError("The machine emits keys and modifiers only.", -1, Kind)
		}
	}
	LayerActive() => this.Layer
	ModifierHeld() => this.Modifier
	Trace(Key, Became, Why, WaitedMs) {
		if (this.Why == "")
			this.Why := Why
	}
}

; The machine of a corpus case: the common settings, with the case's own over them.
_THHR_CorpusMachine(Corpus, Row, Host) {
	Settings := Corpus["settings"].Clone()
	for Name, Value in Row.Get("settings", Map())
		Settings[Name] := Value
	for Name in ["flow", "modifiers", "one_shot"]
		Settings[Name] := _HomeRowSetOf(Settings[Name])
	return HomeRowMachine(Settings, Host)
}





; =============================
; =============================
; ======= 2/ The replay =======
; =============================
; =============================

; Plays one step. Returns whether the machine left a key event to its host.
_THHR_CorpusStep(Machine, Host, Step) {
	static Values := Map("up", 0, "down", 1, "repeat", 2), Signs := Map("up", "-", "down", "", "repeat", "=")
	Parts := StrSplit(Step[1], " "), At := Step[2]
	switch Parts[1] {
		case "down", "up", "repeat":
			if Machine.Event(Parts[2], Values[Parts[1]], At)
				return false
			Host.Say(Signs[Parts[1]] . Parts[2])
			return true
		case "tick": Machine.Tick(At)
		case "pointer": Machine.Pointer()
		case "release_all": Machine.ReleaseAll(At)
		case "type_waiting": Machine.TypeWaiting(At)
		case "reconcile": Machine.Reconcile((*) => false, At)
		case "layer": Host.Layer := Parts[2] == "on"
		case "modifier": Host.Modifier := Parts[2] == "on"
		default: throw ValueError("Unknown home row corpus op.", -1, Step[1])
	}
	return false
}

; What a step's options expect of the machine after it.
_THHR_CorpusOptions(Machine, Host, Options, Untouched, Where) {
	Armed := ""
	for Modifier in Machine.Armed
		Armed .= (Armed == "" ? "" : " ") . Modifier
	Actual := Map("deadline", Machine.Deadline() == "" ? "none" : Machine.Deadline(), "why", Host.Why, "armed", Armed,
		"untouched", Untouched ? 1 : 0)
	for Name, Wanted in Options
		AssertEqual(Wanted, Actual[Name], Where . ": " . Name)
}

_THHR_CorpusReplay() {
	Corpus := JsonParse(FileRead(A_ScriptDir . "\..\..\_shared\tests\corpus\home_row\vectors.json", "UTF-8"))
	AssertTrue(Corpus["cases"].Length > 0, "the corpus holds cases")
	for Row in Corpus["cases"] {
		Host := _THHR_CorpusHost()
		Machine := _THHR_CorpusMachine(Corpus, Row, Host)
		for Step in Row["steps"] {
			Host.Out := "", Host.Why := ""
			Where := Row["id"] . ", " . Step[1] . " at " . Step[2]
			Untouched := _THHR_CorpusStep(Machine, Host, Step)
			AssertEqual(Step[3], Host.Out, Where)
			_THHR_CorpusOptions(Machine, Host, Step.Length > 3 ? Step[4] : Map(), Untouched, Where)
		}
	}
}
Test("home row machine: every shared case leaves as on macOS and Linux (home-row-machine-corpus)", _THHR_CorpusReplay)
