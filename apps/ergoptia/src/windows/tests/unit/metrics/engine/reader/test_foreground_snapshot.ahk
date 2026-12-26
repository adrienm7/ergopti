; tests/unit/metrics/engine/reader/test_foreground_snapshot.ahk

; ==============================================================================
; MODULE: Foreground Snapshot Tests
; DESCRIPTION:
; What the dashboard's worker accepts as the window in use: the time since it was
; opened is added to its application only from a complete and possible record.
; ==============================================================================

#Requires AutoHotkey v2.0

_KFS_Good() => Map("app", "a.exe", "day", "2026-03-04", "origin", 1000, "activity", 4000, "now", 5000, "timeout", 2000)

_KFS_Validity() {
	AssertTrue(KLR_ForegroundSnapshotValid(_KFS_Good()))
	for Bad in [0, [], Map()]
		AssertFalse(KLR_ForegroundSnapshotValid(Bad))
	for Name in _KFS_Good() {
		Partial := _KFS_Good()
		Partial.Delete(Name)
		AssertFalse(KLR_ForegroundSnapshotValid(Partial), "without " . Name)
		Partial["other"] := 1
		AssertFalse(KLR_ForegroundSnapshotValid(Partial), "another entry instead of " . Name)
	}
	More := _KFS_Good()
	More["other"] := 1
	AssertFalse(KLR_ForegroundSnapshotValid(More))
	Wrong := [["app", ""], ["app", 5], ["day", "2026-3-4"], ["day", 5], ["origin", 0], ["origin", 5001], ["origin", "1"],
		["activity", -1], ["activity", 5001], ["activity", 1.5], ["now", -1], ["now", "x"], ["timeout", 0], ["timeout", -1]]
	for Case_ in Wrong {
		Snapshot := _KFS_Good()
		Snapshot[Case_[1]] := Case_[2]
		AssertFalse(KLR_ForegroundSnapshotValid(Snapshot), Case_[1] . " <" . Case_[2] . ">")
	}
	for Case_ in [["origin", 1], ["origin", 5000], ["activity", 0], ["activity", 5000], ["timeout", 1]] {
		Snapshot := _KFS_Good()
		Snapshot[Case_[1]] := Case_[2]
		AssertTrue(KLR_ForegroundSnapshotValid(Snapshot), Case_[1] . " " . Case_[2])
	}
}
Test("Foreground snapshot: an incomplete or impossible record is refused (foreground-snapshot)", _KFS_Validity)
