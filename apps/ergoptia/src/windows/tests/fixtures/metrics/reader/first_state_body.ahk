; tests/fixtures/metrics/reader/first_state_body.ahk

; ==============================================================================
; MODULE: Reader First State Child
; DESCRIPTION:
; What the reader knows in a process that has read nothing yet, and the raw
; tables it learns once from the shared schema: both are kept for the life of
; the process, so no other test may share it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/reader/db.ahk

FSReadStrict(Path) => Called("read")
SQLite_Close(Handle) => Called("close", Handle)

Reset() {
	KLR_ResolveSchemaPath.DefineProp("Call", {call: (This) => "schema.sql"})
}

; The first case: nothing has changed the state yet.
Case_Nothing() {
	Same("0 0 0 0 0 0", KLRCache.db . " " . KLRCache.readonly . " " . KLRCache.disposable . " " . KLRCache.defer_saves . " "
		. KLRCache.deferred_save . " " . KLRCache.unread, "no image, no worker, no save waiting, nothing left out")
	Same("<><>", "<" . KLRCache.schema_refusal . "><" . KLRCache.saved_at . ">", "no refusal and no save")
	KLR_ResetCache()
	Same("", Calls(), "there is nothing to close")
}

; What the raw tables are said to be, or why they cannot be said.
Shape() {
	try Found := KLR_UtcOffsetShape()
	catch Error as Failure
		return Failure.Message
	Text := Found["definition"]
	for Name in Found["tables"]
		Text .= " " . Name
	return Text
}

Case_NoTable() {
	Child.answers["read"] := "CREATE TABLE other ("
	Same("schema.sql spells no raw table or no utc_offset_min definition", Shape())
	Child.answers["read"] := "CREATE TABLE IF NOT EXISTS events_a ("
	Same("schema.sql spells no raw table or no utc_offset_min definition", Shape(), "a table without the column")
}

; The last case: what it learns is kept.
Case_Learned() {
	Child.answers["read"] := "CREATE TABLE IF NOT EXISTS events_a (`n`tutc_offset_min INTEGER CHECK (x),`n);`nCREATE TABLE IF NOT EXISTS events_b ("
	Same("INTEGER CHECK (x) events_a events_b", Shape(), "the first table may open the file")
	Same("read", Calls())
	Same("INTEGER CHECK (x) events_a events_b", Shape())
	Same("", Calls(), "the schema is read once")
}

Child_RunCases(Reset, Case_Nothing, Case_NoTable, Case_Learned)
