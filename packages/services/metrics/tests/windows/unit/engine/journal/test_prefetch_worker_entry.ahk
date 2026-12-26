; tests/unit/metrics/engine/journal/test_prefetch_worker_entry.ahk

; ==============================================================================
; MODULE: Prefetch Worker Entry Tests
; DESCRIPTION:
; How the detached metrics worker reads its command line, what it hands over and
; with which code and line it ends. It ends its process, so its cases run in one
; of their own (fixtures/metrics/prefetch_worker_body.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Prefetch worker: every read ends with its own code and line (worker-entry)", ChildCases_Run.Bind("prefetch_worker_body.ahk", 8))
