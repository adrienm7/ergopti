; tests/meta/keyboard/tap_hold/test_corpus_home_row.ahk

; =============================================================================
; MODULE: Home Row Modifiers Corpus Replay (Windows)
; DESCRIPTION:
; Replays _shared/tests/corpus/home_row/vectors.json through HomeRowMachine and
; settings.json beside it through HomeRowReadSettings, the ports of the shared Lua
; machine and reader. What leaves at every step must match the corpus, in order,
; as _shared/tests/lua/keyboard/home_row_contract.lua checks on macOS and Linux.
; =============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Corpus ================
; ==================================
; ==================================

; The case counts, pinned as home_row_contract.lua and home_row_settings_contract.lua
; pin them.
global _CHR_CASE_COUNT := 48
global _CHR_SETTINGS_COUNT := 10

_CHR_Corpus(Name) {
	return JsonParse(FileRead(A_ScriptDir . "\..\..\_shared\tests\corpus\home_row\" . Name, "UTF-8"))
}

_CHR_Board() => ParseTomlFile(A_ScriptDir . "\..\..\_shared\tap_hold\data\home_row.toml")

; The settings of a case: the corpus's own, with the case's laid over them.
_CHR_Settings(Corpus, Row) {
	Settings := Corpus["settings"].Clone()
	for Name, Value in Row.Get("settings", Map())
		Settings[Name] := Value
	for Name in ["flow", "modifiers", "one_shot"]
		Settings[Name] := _HomeRowSetOf(Settings[Name])
	return Settings
}

; Records what leaves and why.
class _CHR_Host {
	__New() {
		this.Layer := false, this.Modifier := false
		this.Clear()
	}
	Clear() {
		this.Out := [], this.Why := ""
	}
	Emit(Kind, Name, Value, Detail) {
		if (Kind == "modifier")
			this.Out.Push((Value == HomeRowMachine.DOWN ? "+" : "-") . Name . (Detail ? "?" : ""))
		else
			this.Out.Push((Value == HomeRowMachine.UP ? "-" : "") . Name)
	}
	LayerActive() => this.Layer
	ModifierHeld() => this.Modifier
	Trace(Key, Became, Why, WaitedMs) {
		if (this.Why == "")
			this.Why := Why
	}
}

_CHR_Join(List) {
	Text := ""
	for Item in List
		Text .= (Text == "" ? "" : " ") . Item
	return Text
}





; ==================================
; ==================================
; ======= 2/ Replay ================
; ==================================
; ==================================

; Runs one step; returns whether the machine took no part in a key event.
_CHR_Run(Machine, Host, Step) {
	Parts := StrSplit(Step[1], " "), Op := Parts[1], At := Step[2]
	switch Op {
		case "down", "up", "repeat":
			Value := Op == "down" ? HomeRowMachine.DOWN : Op == "up" ? HomeRowMachine.UP : HomeRowMachine.REPEAT
			if Machine.Event(Parts[2], Value, At)
				return false
			Host.Out.Push((Op == "down" ? "" : Op == "up" ? "-" : "=") . Parts[2])
			return true
		case "tick": Machine.Tick(At)
		case "pointer": Machine.Pointer()
		case "release_all": Machine.ReleaseAll(At)
		case "type_waiting": Machine.TypeWaiting(At)
		case "reconcile": Machine.Reconcile((*) => false, At)
		case "layer": Host.Layer := Parts[2] == "on"
		case "modifier": Host.Modifier := Parts[2] == "on"
		default: throw ValueError("Unknown home row corpus op.", -1, Op)
	}
	return false
}

_CHR_ReplayAll() {
	Corpus := _CHR_Corpus("vectors.json")
	for Row in Corpus["cases"] {
		Host := _CHR_Host()
		Machine := HomeRowMachine(_CHR_Settings(Corpus, Row), Host)
		for Index, Step in Row["steps"] {
			Where := Row["id"] . " step " . Index . " (" . Step[1] . " at " . Step[2] . ")"
			Host.Clear()
			Untouched := _CHR_Run(Machine, Host, Step)
			AssertEqual(Step[3], _CHR_Join(Host.Out), Where . ": out")
			Options := Step.Length >= 4 ? Step[4] : Map()
			if Options.Has("deadline")
				AssertEqual(Options["deadline"] == "none" ? "" : Options["deadline"], Machine.Deadline(), Where . ": deadline")
			if Options.Has("why")
				AssertEqual(Options["why"], Host.Why, Where . ": why")
			if Options.Has("armed")
				AssertEqual(Options["armed"], _CHR_Join(Machine.Armed), Where . ": armed")
			if Options.Has("untouched")
				AssertEqual(Options["untouched"] ? 1 : 0, Untouched ? 1 : 0, Where . ": untouched")
		}
	}
}
Test("home row corpus: every case of vectors.json replays on the AutoHotkey machine", _CHR_ReplayAll)

_CHR_CountsArePinned() {
	global _CHR_CASE_COUNT, _CHR_SETTINGS_COUNT
	AssertEqual(_CHR_CASE_COUNT, _CHR_Corpus("vectors.json")["cases"].Length, "home_row/vectors.json changed size: update the count with the corpus")
	AssertEqual(_CHR_SETTINGS_COUNT, _CHR_Corpus("settings.json")["cases"].Length, "home_row/settings.json changed size: update the count with the corpus")
}
Test("home row corpus: holds the pinned numbers of cases", _CHR_CountsArePinned)

_CHR_SettingsReplay() {
	Board := _CHR_Board()
	for Row in _CHR_Corpus("settings.json")["cases"] {
		Refused := []
		Settings := HomeRowReadSettings(_ParseTomlFileImpl("", false, false, Row["toml"]), Board, Row["system"],
			(Path, Detail) => Refused.Push(Path))
		Told := StrSplit(Sort(StrReplace(_CHR_Join(Refused), " ", "`n"), "C"), "`n")
		AssertEqual(_CHR_Join(Row["refused"]), Refused.Length ? _CHR_Join(Told) : "", Row["id"] . ": refused")
		for Name, Wanted in Row["expected"] {
			Where := Row["id"] . ": " . Name
			if (Name == "machine") {
				Machine := HomeRowMachineSettings(Settings, Board, (Code) => Code, 500)
				AssertEqual(Wanted ? 1 : 0, Machine is Map ? 1 : 0, Where)
			} else if (Name == "keys" || Name == "hands") {
				if (Name == "keys")
					AssertEqual(Wanted.Count, Settings["keys"].Count, Where . ": count")
				for Code, Value in Wanted
					AssertEqual(Value, Settings[Name].Get(Code, ""), Where . "." . Code)
			} else if (Name == "preset") {
				AssertEqual(Wanted is String ? Wanted : "", Settings["preset"], Where)
			} else {
				AssertEqual(Wanted, Settings[Name], Where)
			}
		}
	}
}
Test("home row corpus: every table of settings.json is read as on macOS and Linux", _CHR_SettingsReplay)
