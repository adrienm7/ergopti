; metrics/engine/view/widgets/widget_reading.ahk

; ==============================================================================
; MODULE: Desktop Widgets, Their Read
; DESCRIPTION:
; What the worker process of the statistics reads for the widgets, and how it comes
; back to the driver, which owns the keyboard and never waits for a query.
;
; FEATURES & RATIONALE:
; 1. The queries are those of macOS and Linux (common/metrics/data/db/queries.sql).
; 2. The answer crosses the disk in a private file: every text of it is sealed when the
;    history is, words above all.
; ==============================================================================

#Requires AutoHotkey v2.0

; The query of one read.
; @param {Object} Need { What, Days }.
; @param {String} Today YYYY-MM-DD.
; @returns {String} SQL.
WidgetReading_Statement(Need, Today) {
	Params := Map("today", Today, "days", Need.Days)
	if Need.What == "days"
		Params["pause_ms"] := WidgetCatalogue_PauseMs()
	else if Need.What != "hours" && Need.What != "strokes"
		Params["most"] := WidgetCatalogue_Ranks()
	if Need.What == "words"
		Params["shortest"] := WidgetCatalogue_ShortestWord()
	return KeystatsQuery("widget." . Need.What, Params)
}

; What the worker is asked, on its command line.
; @param {Array} Needs Of { What, Days }.
; @returns {String} "days:365 hours:30".
WidgetReading_Ask(Needs) {
	Out := ""
	for Need in Needs
		Out .= (Out == "" ? "" : " ") . Need.What . ":" . Need.Days
	return Out
}

; Reads what WidgetReading_Ask asked, in the worker.
; @param db Open SQLite handle.
; @param {String} Asked
; @param {String} Today YYYY-MM-DD.
; @returns {String} The JSON WidgetReading_Open reads.
WidgetReading_BuildJson(db, Asked, Today) {
	Answers := []
	loop parse Asked, " " {
		Parts := StrSplit(A_LoopField, ":")
		What := Parts[1], Columns := StrSplit(WidgetFacts_Columns(What), ","), Rows := []
		; A name is always a private text, even one that is only digits.
		IsName := Columns[1] == "name"
		for Row in SQLite_Query(db, WidgetReading_Statement({ What: What, Days: Integer(Parts[2]) }, Today)) {
			Cells := []
			for Index, Column in Columns {
				Text := String(Row[Column])
				Cells.Push(IsName && Index = 1 ? _WidgetReading_Seal(Text) : Text)
			}
			Rows.Push(Cells)
		}
		Answers.Push(Rows)
	}
	return KL_JsonEncode(Answers)
}

_WidgetReading_Seal(Text) {
	if KL_VAULT_State != "unlocked" || Text == ""
		return Text
	Sealed := KL_Vault_SealText(Text, &Reason)
	if Sealed == ""
		throw Error("A name could not be sealed for the widgets (" . Reason . ").")
	return Sealed
}

; Opens what the worker wrote.
; @param {String} Json
; @returns {Array} One list of rows for each read asked, every cell a String.
WidgetReading_Open(Json) {
	Answers := KL_JsonDecode(Json)
	for Rows in Answers
		for Row in Rows
			for Index, Cell in Row
				Row[Index] := KL_Enc_Decrypt(String(Cell))
	return Answers
}
