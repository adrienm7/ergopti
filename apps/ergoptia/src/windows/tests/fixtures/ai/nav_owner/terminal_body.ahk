; tests/fixtures/ai/nav_owner/terminal_body.ahk

; ==============================================================================
; MODULE: Navigation Owner Terminal Child
; DESCRIPTION:
; Runs the terminal registration cases over the shipped owner alone: a layout of
; two typing keys and a dead one, a recording port and the library double. One
; process holds them all, so a case costs its own work and no layout parsing.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\library_standins.ahk
#Include %A_LineFile%\..\..\..\..\support\terminal_registration_fixtures.ahk





; ========================
; ========================
; ======= 1/ Cases =======
; ========================
; ========================
; The cases of each file, registered as the suite registers its tests.
global _LNTC_Groups := Map(), _LNTC_Group := ""
Test(Name, Body) => _LNTC_Groups[_LNTC_Group].Push([Name, Body])
_LNTC_Open(Name) {
	global _LNTC_Group := Name
	_LNTC_Groups[Name] := []
}

AssertEqual(Expected, Actual, Message := "values differ") => _LOCH_Equal(Expected, Actual, Message)
AssertFalse(Value, Message := "expected false") => AssertTrue(!Value, Message)
AssertTrue(Value, Message := "expected true") {
	if !Value
		throw Error(Message)
}

; Runs every case of a file and names the first that fails.
_LNTC_Run(Rows) {
	for Row in Rows
		try Row[2].Call()
		catch Any as Err
			throw Error(Row[1] . ": " . (Err is Error ? Err.Message . " (line " . Err.Line . " of " . Err.File . ")" : Type(Err)))
}

_LNAF_AssertReported(Detail, Message) {
	AssertTrue(_LLM_NavEventOwnerReportTimes.Has(Detail), Message . ": " . Detail)
}





; =========================
; =========================
; ======= 2/ Layout =======
; =========================
; =========================
global KEYLAYOUT_NEUTRAL_STATE := "none"
; Every graph row the layout answered with, which a registration keeps.
global _LNTC_Rows := []
global KLE_Model := 0, KLE_Id := "", KLE_KeyCodes := Map(), KLE_State := "none"

; Loads a layout whose keys type a letter, a digit and a dead key.
_LNTR_LoadFixture(Base) {
	global KLE_Model := Map("rows", [[Base, StrUpper(Base)], ["1", "!"], ["", ""]]), KLE_Id := "replay-" . Base
	global KLE_KeyCodes := Map("SC010", 0, "SC011", 1, "SC012", 2), KLE_State := "none"
}
KeylayoutEmulation_CaptureReplayRoute(Scan, Shift, *) {
	return Map("model", KLE_Model, "layout_id", KLE_Id, "scan", Scan, "index", Shift ? 1 : 0, "keycode", KLE_KeyCodes[Scan])
}
Keylayout_Resolve(Model, Index, Code) {
	Output := Model["rows"][Code + 1][Index + 1]
	return Map("Kind", Output == "" ? "dead" : "text", "Text", Output)
}
KeylayoutEmulation_CaptureCanonicalSource() {
	return Map("active", 1, "model", KLE_Model, "layout_name", KLE_Id, "read", _LNTC_Row.Bind(KLE_Model, KLE_KeyCodes),
		"current", ((Model, Id) => KLE_Model == Model && KLE_Id == Id).Bind(KLE_Model, KLE_Id))
}
_LNTC_Row(Model, Codes, Request, State, Scan, Shift) {
	Output := Model["rows"][Codes[Scan] + 1][Shift + 1]
	Row := Map("before_id", 0, "after_id", Output == "" ? 1 : 0, "kind", Output ~= "^[0-9]$" ? 2 : 1, "output", Output,
		"index", Shift, "keycode", Codes[Scan], "scan", Scan)
	_LNTC_Rows.Push(Row)
	return Row
}
_KLE_CanonicalSourceOwner(*) => 0
DigitRow_BindingSource() => 0
DigitRow_CaptureBinding(*) => 0
NumberRowEffectiveMode() => "native"





; =======================
; =======================
; ======= 3/ Port =======
; =======================
; =======================
_LNTR_Source(State) {
	return Map("active", 1, "caps", State.Caps, "model", KLE_Model, "layout_name", KLE_Id, "keys", KLE_KeyCodes.Clone(),
		"composition_state", KLE_State, "capture", KeylayoutEmulation_CaptureReplayRoute, "eligible", (*) => true)
}

; A port that answers what its fields say and keeps each registration.
class _LNTR_PortState {
	Status := 0, Caps := 0, Calls := [], HeldStatus := 0, HeldIds := []
	__New() {
		this.Port := Map("terminal_route_source", (*) => _LNTR_Source(this),
			"register_terminal_routes", (Values*) => this.Register(Values*),
			"list_terminal_held_recipes", (Owner, Ids, *) => this.List(Ids))
	}
	Register(Values*) {
		Call := Map()
		for Index, Name in ["owner", "generation", "layout", "bindings", "count"]
			Call[Name] := Values[Index]
		this.Calls.Push(Call)
		return this.Status
	}
	List(Ids) {
		for Index, Id in this.HeldIds
			NumPut("UInt64", Id, Ids, Index * 8 - 8)
		return Map("status", this.HeldStatus, "count", this.HeldIds.Length)
	}
}

; The bytes of an admitted press of the first letter: [type, offset, value...].
_LNTR_Receipt() {
	Receipt := Buffer(184, 0)
	for Field in [["UInt64", 0, 901, 3, _LLM_NavEventOwnerTerminalRouteOwner, 1, 2, 1, 2], ["UInt64", 120, 100, 1],
			["UShort", 136, 0x51, 0x10], ["UChar", 140, 1], ["UInt64", 144, 17], ["UInt", 152, 17], ["UShort", 172, 0x10],
			["UChar", 178, 2, 1]]
		for Index, Value in Field
			if Index > 2
				NumPut(Field[1], Value, Receipt, Field[2] + (Index - 3) * Map("UInt64", 8, "UInt", 4, "UShort", 2, "UChar", 1)[Field[1]])
	return Receipt
}

_LNTR_StopFixtureState() {
	global _LLM_NavEventOwnerPort := _LLM_NavEventOwnerModule ? 0 : Map("stop", (*) => 1)
	return LLM_NavEventOwner_Stop()
}

; Runs a case from an owner that registered nothing, over the layout of "a".
_LNTR_WithState(Body) {
	global _LLM_NavEventOwnerTerminalRouteRefreshing := false, _LLM_NavEventOwnerTerminalRouteUnknown := 0
	for Name, Value in Map("generation", 0, "next_recipe", 0, "next_layout", 1, "recipes", Map(), "models", Map())
		%_LNQY_Globals()[Name]% := Value
	_LNTR_LoadFixture("a")
	try Body.Call()
	finally if IsObject(_LLM_NavEventOwnerTerminalRouteUnknown)
		AssertTrue(_LNTR_StopFixtureState(), "the retained frame is released by a stop")
}





; ========================
; ========================
; ======= 4/ Files =======
; ========================
; ========================
_LNTC_Open("withdrawn_steps")
#Include %A_LineFile%\..\terminal_cases\withdrawn_steps.ahk
_LNTC_Open("refresh_outcomes")
#Include %A_LineFile%\..\terminal_cases\refresh_outcomes.ahk
_LNTC_Open("candidate_witness")
#Include %A_LineFile%\..\terminal_cases\candidate_witness.ahk
_LNTC_Open("historical_steps")
#Include %A_LineFile%\..\terminal_cases\historical_steps.ahk
_LNTC_Open("stop_scope")
#Include %A_LineFile%\..\terminal_cases\stop_scope.ahk
_LNTC_Open("registration_authority")
#Include %A_LineFile%\..\terminal_cases\registration_authority.ahk

for _LNTC_Name, _LNTC_Cases in _LNTC_Groups
	_LOCH_Case(_LNTC_Name . "/" . _LNTC_Cases.Length, _LNTC_Run.Bind(_LNTC_Cases))
_LOCH_RunAll()
