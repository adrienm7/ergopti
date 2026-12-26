; tests/unit/metrics/engine/journal_edges/test_worker_edges.ahk

; ==============================================================================
; MODULE: Metrics Worker Edge Tests
; DESCRIPTION:
; What the detached worker asks, in which order, and what it removes. It ends its
; process, so its cases run in one of their own.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Worker edges: the reads, their files and their end in order (worker-edges)", ChildCases_Run.Bind("journal\worker_edges_body.ahk", 5))
