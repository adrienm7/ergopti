; tests/fixtures/core/lifecycle/terminal_handoff_body.ahk

; ==============================================================================
; MODULE: Reload Hand-off Stories
; DESCRIPTION:
; Plays whole reloads, from the launch of the successor to their end, over
; stand-ins of the system, of the configuration barrier and of the caller; then
; plays each one again with every call answering 0, or raising, in turn.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon

#Include ..\stand_ins\reload_doors.ahk

Story.Each("accepted", Steps.Bind("invoke observe claim commit finish state"))
Story.Each("ended while loading", Steps.Bind("invoke observe next state next state"), Map("alive1", 0))
Story.Each("vetoed after the commit", Steps.Bind("invoke claim commit veto state next"))
Story.Each("superseded", Steps.Bind("invoke observe abandon state"))
Story.Each("slow to end", Steps.Bind("invoke prepareexit state next next abandon"), Map("alive2", 1))
Story.Each("deferred", Steps.Bind("invoke claim defer next next next claim"), Map("settled2", 1))
Story.Each("cancelled", Steps.Bind("prepare cancel state"))
; What the systematic faults do not reach.
for Row in [["never asks", "invoke next wait wait next next next"], ["slow to end when refused", "invoke refuse next next", Map("alive2", 1)], ["never settles", "invoke claim defer next next next next"],
		["claimed again, deferred again", "invoke claim defer claim defer next state"], ["claimed twice", "invoke claim claim"], ["refused twice", "invoke refuse refuse next refuse"],
		["refused twice, slow", "invoke refuse refuse", Map("alive2", 1)], ["committed twice", "invoke claim commit commit finish finish"], ["finished from the claim", "invoke claim finish"], ["finished too soon", "invoke finish commit"],
		["cancelled too late", "invoke cancel"], ["prepared twice", "invoke prepare"], ["launched without a process", "invoke", Map("launch1", Map("pid", 0))], ["launched with a text", "invoke", Map("launch1", Map("pid", "7"))], ["launched process 1", "invoke", Map("launch1", Map("pid", 1))],
		["ended with a load error", "invoke next", Map("launch1", Map("pid", 7, "exit_code", 2), "alive1", 0)], ["ended with a code", "invoke next", Map("launch1", Map("pid", 7, "exit_code", 5), "alive1", 0)],
		["answers of another kind", "invoke claim commit veto", Map("commit1", "1", "retract1", "1", "abort1", "1", "terminate1", "1")], ["closing answers a text", "invoke refuse next state", Map("close1", "1")], ["alive answers 2", "invoke refuse", Map("alive1", 2)],
		["watched after the claim", "invoke claim next"], ["superseded after the claim", "invoke claim abandon"], ["superseded twice", "invoke prepareexit prepareexit abandon abandon"], ["observed too late", "invoke claim observe"], ["refused before the launch", "prepare refuse"], ["nothing", "state claim veto defer"]]
	Story.One(Row[1], Steps.Bind(Row[2]), Row.Length > 2 ? Row[3] : 0)
ExitApp(0)
