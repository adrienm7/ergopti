; tests/unit/diagnostics/tools/test_notepad_callers_edges.ahk

; ==============================================================================
; MODULE: Notepad Receiving Diagnostic Edges
; DESCRIPTION:
; What notepad-callers.ahk does at the edge of what it accepts, and what it must
; not take over from an earlier case. The helpers stand in test_notepad_callers.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; The transcript a failure quotes holds « ok 1 - … » lines of its own: indented,
; none can be read as a result of this suite.
_NPC_Quoting(Body) {
	Judge(Result) {
		try Body(Result)
		catch Error as Failure {
			Failure.Message := StrReplace(Failure.Message, "`n", "`n    ")
			throw Failure
		}
	}
	return Judge
}

_NPC_Edges() {
	Body(Result) {
		AssertEqual(0, Result.Exit, Result.Output)
		AssertEqual(_NPC_Lines("length-message: |14 0 0", "read-empty: ok []", "snapshot-empty: ok 0 0 0 ",
			"selection-silent: ok 0,0", "focus-dead: Owned process is not live.", "seed-focus: ok 1",
			"wait-paced: 1", "hse: ok ", "hse-host: 1",
			"hse-unpolled: the actual native receiver verifies the HSE edit", "llm: ok ", "llm-host: 1",
			"llm-unpolled: the actual native receiver verifies the LLM edit"), Result.Output,
			"each edge answers as stated")
	}
	_NPC_Run(["edges"], _NPC_Quoting(Body))
}
Test("Notepad caller diagnostic: holds at the edges and takes nothing over (notepad-callers-edges)", _NPC_Edges)

; What failed and where it was called from, then an empty line before anything else.
_NPC_FailureEnds() {
	Fatal(Result) {
		AssertContains(Result.Output, "[HarnessStart] Throw ValueError(", "the place it failed at")
		AssertEqual("> Auto-execute`n`n", SubStr(Result.Output, -16), "an empty line ends the trace")
	}
	_NPC_Run(["fatal"], _NPC_Quoting(Fatal))
	Refused(Result) {
		AssertContains(Result.Output, "FAIL Error: Invalid owned caller arguments.`n", "the reason has its own line")
		AssertContains(Result.Output, "> Auto-execute`n`nstate: none`n", "an empty line ends the trace")
	}
	_NPC_Main("six", _NPC_Quoting(Refused))
}
Test("Notepad caller diagnostic: a failure ends its trace with an empty line (notepad-callers-trace)", _NPC_FailureEnds)

_NPC_NothingOwned() {
	Body(Result) {
		AssertContains(Result.Output, "state: active=0 token=0 closed=0 phase=0`n", "no worker was begun, polled or closed")
	}
	_NPC_Main("exports", _NPC_Quoting(Body))
}
Test("Notepad caller diagnostic: owns nothing when the worker lacks an export (notepad-callers-nothing-owned)",
	_NPC_NothingOwned)

_NPC_HandsOverAndGivesBack() {
	Body(Result) {
		AssertEqual(0, Result.Exit, Result.Output)
		AssertEqual(3, _NPC_Count(Result.Output, " control=1 "), "each hotstring case names the owned editor")
		AssertContains(Result.Output, "process-handles: 1`n", "only the harness still holds the editor's process")
	}
	_NPC_Main("success", _NPC_Quoting(Body))
}
Test("Notepad caller diagnostic: hands over its editor and gives back its process (notepad-callers-handles)",
	_NPC_HandsOverAndGivesBack)
