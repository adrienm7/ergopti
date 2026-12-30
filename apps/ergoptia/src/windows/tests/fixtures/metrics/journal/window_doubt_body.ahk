; tests/fixtures/metrics/journal/window_doubt_body.ahk

; ==============================================================================
; MODULE: Window In Doubt Child
; DESCRIPTION:
; Asks for the time of the window in front while the ledger's description fails.
; Everything else is in order. Writes one line per case to the file named on the
; command line.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include worker_doubles.ahk

class Keystats {
	static initialized := true
	static metrics_dir := "C:\m\"
	static data_sql_path := "C:\m\data.sql"
	static today_log_offset := 5
}
class KLHook {
	static capture_stopping := false
	static context_transition := false
	static context_stop := false
	static context_observation_head := 1
	static context_observations := []
	static prev_app := "a.exe"
	static prev_title := "Letter"
	static app_entered_at := 1
	static last_tick := 2
	static capture_generation := 7
}
class KLWatch {
	static is_session_active := false
	static last_authorized_tick := 0
}
class KLWatchConst {
	static SESSION_TIMEOUT_MS := 300000
}
class MetricsFocusCache {
	static state := {valid: true, process_name: "a.exe", title: "Letter"}
}
class Journal {
	static _Token := 0
	static HasDebt() => false
}
_KL_JournalOwnerFor() => Journal
_KL_ContextPrivacyStamp() => 1
_KL_ContextPrivacyCurrent(Stamp) => true
KL_CaptureHeld() => false
MF_ShouldFilter() => false
KLR_ForegroundSnapshotValid(Snapshot) => true
KLR_LedgerSnapshot(Path) => Called("describe") ? Map("ok", true, "size", 3) : ""
KLR_LedgerFileIsSame(Before, After) => true
KLR_LedgerSnapshotIsSame(Before, After) => true

Reset() {
	return
}
Refuse(*) {
	throw OSError(5)
}

Case_Undescribed() {
	Receipt := KLPF_CaptureForegroundProjection("C:\m\")
	Same(3, Receipt.Source["size"])
	Same(1, KLPF_ForegroundProjectionSourceCurrent(Receipt))
	Child.answers["describe"] := Refuse
	Same(0, KLPF_CaptureForegroundProjection("C:\m\"), "nothing is captured")
	Same(0, KLPF_ForegroundProjectionSourceCurrent(Receipt), "nor still true")
}

Child_RunCases(Reset, Case_Undescribed)
