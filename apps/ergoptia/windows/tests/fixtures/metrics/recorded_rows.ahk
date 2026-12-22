; tests/fixtures/metrics/recorded_rows.ahk

; ==============================================================================
; MODULE: Recorded Keystroke Rows
; DESCRIPTION:
; Reads every keystroke the hook accepted, in screen order: the rows the shared
; row rule closed and queued (Keystats._retry_snapshots), then the open row. A
; boundary marker (Enter, Tab…) closes its row, so a test that looked at the
; open buffer alone would miss it. The runner and the private children that
; compile the real hook share it.
; ==============================================================================

#Requires AutoHotkey v2.0

; Collects the accepted keystrokes and checks how they were cut into rows.
; @returns {Object} { Events, Text, Broken }: Broken is "" when the queued rows
;   are in event-id order and end on a boundary marker, which no other place
;   holds; otherwise what was wrong.
KeystatsRecordedRows() {
	Recorded := {Events: [], Text: "", Broken: ""}
	PriorId := 0
	for Snapshot in Keystats._retry_snapshots {
		if Snapshot.EventId <= PriorId
			Recorded.Broken := "a closed row is queued out of screen order"
		PriorId := Snapshot.EventId
		if Snapshot.Events.Length = 0
			Recorded.Broken := "a closed row holds no keystroke"
		for Index, Event in Snapshot.Events {
			if KL_LedgerRowClosesAfter(Event[1]) != (Index = Snapshot.Events.Length)
				Recorded.Broken := "a closed row does not end on its one boundary marker"
			Recorded.Events.Push(Event)
		}
		Recorded.Text .= Snapshot.Text
	}
	for Event in Keystats.buffer_events {
		if KL_LedgerRowClosesAfter(Event[1])
			Recorded.Broken := "a boundary marker was left in the open row"
		Recorded.Events.Push(Event)
	}
	Recorded.Text .= Keystats.buffer_text
	return Recorded
}
