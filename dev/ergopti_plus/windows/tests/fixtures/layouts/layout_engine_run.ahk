; tests/fixtures/layouts/layout_engine_run.ahk

; ==============================================================================
; MODULE: Layout Engine Run
; DESCRIPTION:
; Runs the one case the parent named, once every fixture is loaded.
; ==============================================================================

try {
	_LE_%A_Args[5]%()
	FileAppend("PASS layout-engine", "*")
	ExitApp(0)
} catch as Failure {
	FileAppend(Failure.Message . " (line " . Failure.Line . ")`n" . Failure.Stack, "**")
	ExitApp(1)
}
