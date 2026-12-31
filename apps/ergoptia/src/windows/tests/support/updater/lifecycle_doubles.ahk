; tests/support/updater/lifecycle_doubles.ahk

; ==============================================================================
; MODULE: Lifecycle Doubles For The Updater
; DESCRIPTION:
; The few entries of the driver's lifecycle module the updater's hand-off calls.
; The unit suite does not load that module, whose top level belongs to a booted
; driver. The pause marker keeps its real files through the real hand-off module;
; only the asker of an exit is recorded instead of logged.
; ==============================================================================

#Requires AutoHotkey v2.0

; Who asked for the last exit, "" when nobody did.
global UpdaterExit_Asker := ""

LifecycleNoteExitRequester(Who) {
	global UpdaterExit_Asker
	UpdaterExit_Asker := Who
}

_SuspendMarkerPath() {
	global _PathsFile, SUSPEND_MARKER_FILENAME
	return SuspendHandoffMarkerPath(_PathsFile, SUSPEND_MARKER_FILENAME)
}

_SuspendHandoffCarryPausedChords() => true

_SuspendHandoffPrepareMarker(Path) => SuspendHandoffPrepare(Path, FSWriteDurable, FSRead, FSAtomicMoveReplace, FSDeleteStrict)

_SuspendHandoffCommitMarker(Path) => SuspendHandoffCommit(Path, FSRead, FSAtomicMoveReplace)

_SuspendHandoffCancelMarker(Path) => SuspendHandoffAbort(Path, FSStrictExists, FSDeleteStrict)
