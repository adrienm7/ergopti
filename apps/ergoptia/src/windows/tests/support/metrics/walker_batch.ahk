; tests/support/metrics/walker_batch.ahk

; ==============================================================================
; MODULE: Walker Batch Fixture
; DESCRIPTION:
; Runs a test body over an empty walker batch with known thresholds, puts back
; what the process held, and writes a batch as text a test can compare whole.
; ==============================================================================

#Requires AutoHotkey v2.0

global _WKB_DAY := "2026-03-04"
global _WKB_APP := "editor.exe"

; Runs a body over an empty batch, no context and the thresholds written here,
; then puts back what the process held.
_WKB_Run(Body) {
	Fields := ["MAX_KEYSTROKE_DELAY_MS", "THINK_PAUSE_MS", "BURST_GAP_MS", "SESSION_GAP_MS",
		"AUTO_REPEAT_MAX_DELAY_MS", "HOLD_THRESHOLD_MS"]
	Saved := {Context: KLW.ctx, Batch: KLW.batch, Device: Keystats.device_id, Timings: []}
	for Field in Fields
		Saved.Timings.Push(KLWConst.%Field%)
	try {
		for Index, Value in [5000, 2000, 1000, 300000, 50, 250]
			KLWConst.%Fields[Index]% := Value
		KLW.ctx := Map()
		KLW_ResetBatch()
		Body.Call()
	} finally {
		for Index, Field in Fields
			KLWConst.%Field% := Saved.Timings[Index]
		KLW.ctx := Saved.Context, KLW.batch := Saved.Batch, Keystats.device_id := Saved.Device
	}
}

; Any value as one line: a Map as {key:value …} in key order, an Array as [a b].
_WKB_Text(Value) {
	if !(Value is Map) && !(Value is Array)
		return IsObject(Value) ? Type(Value) : String(Value)
	Text := ""
	for Key, Item in Value
		Text .= (A_Index > 1 ? " " : "") . (Value is Map ? Key . ":" : "") . _WKB_Text(Item)
	return Value is Map ? "{" . Text . "}" : "[" . Text . "]"
}

; Every row of a batch table, one line each.
_WKB_Rows(Table) {
	Text := ""
	for , Row in Table
		Text .= (A_Index > 1 ? "`n" : "") . _WKB_Text(Row)
	return Text
}

; Every row of a named table, reduced to the fields asked for: "a b|c d".
_WKB_Pick(Table, Fields*) {
	Text := ""
	for , Row in KLW.batch[Table] {
		Text .= A_Index > 1 ? "|" : ""
		for Index, Field in Fields
			Text .= (Index > 1 ? " " : "") . _WKB_Text(Row[Field])
	}
	return Text
}

; An n-gram family as "token c/td/cd/e", with its sources when it has some.
_WKB_Grams(Family) {
	Text := ""
	for , Row in KLW.batch["ngram"]["ngram_" . Family] {
		Text .= (A_Index > 1 ? ", " : "") . Row["token"] . " " . Row["c"] . "/" . Row["td"] . "/" . Row["cd"]
			. "/" . Row["e"] . (Row["esrc"].Count ? " " . _WKB_Text(Row["esrc"]) : "")
	}
	return Text
}

; One typing entry of the fixture's day, app and 09:37.
_WKB_Type(Events, Extra := unset) {
	Entry := Map("app", _WKB_APP, "timestamp", _WKB_DAY . " 09:37:12.345", "events", Events)
	if IsSet(Extra)
		for Key, Value in Extra
			Entry[Key] := Value
	KLW_WalkTypingEntry(Entry)
}

; Ordinary keystrokes: the characters of Text, each after the same delay.
_WKB_Keys(Text, Delay := 100) {
	Events := []
	for Character in StrSplit(Text)
		Events.Push([Character, Delay])
	return Events
}
