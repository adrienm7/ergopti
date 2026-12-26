; tests/unit/ai/nav_event_owner/test_owner_lifecycle_steps.ahk

; ==============================================================================
; MODULE: Owner Lifecycle Steps
; DESCRIPTION:
; What the navigation owner holds at rest, arms at a start and takes away at a
; stop, and which change during a start leaves it unpublished. A private child
; records its timers and its wake message.
; It needs no library, hook or layout of the machine.
; ==============================================================================

#Requires AutoHotkey v2.0

for _LNGV_Row in [["rest", "nothing runs before a start"], ["reported", "a failure is told once a minute"],
	["service", "a timer needs its service"], ["started", "a start listens and serves until its stop"],
	["refused", "a refused start is stopped"], ["invalidated", "a change during a start leaves it unpublished"],
	["quarantined", "a quarantine stops outside the critical section"], ["cleared", "a stop leaves nothing raised or held"],
	["rolledback", "a rollback ends its own start only"], ["withdrawn", "a stop refuses a changed owner"],
	["replayed", "a replay owes its plan until it is proved"], ["committed", "only a resume commits under a pause"],
	["paused", "a pause during a commit leaves a safe boundary"], ["unstarted", "a start that was undone prepares nothing"],
	["profiled", "a profile swap keeps or gives back its owner"]]
	Test("owner lifecycle: " . _LNGV_Row[2] . " (nav-owner-lifecycle)",
		_LOCH_Verdict.Bind(_LNGV_Row[1], "LLM_NavEventOwner_RefreshTerminalRoutes", "nav_owner\lifecycle_body.ahk"))

for _LNGV_Row in [["reached", "each receipt reaches its own effect"], ["hidden", "a tooltip that cannot be redrawn is hidden"],
	["paused", "a pause keeps a receipt without its effect twice"], ["served", "a tick drains, then checks the hook"]]
	Test("owner receipts: " . _LNGV_Row[2] . " (nav-owner-receipts)",
		_LOCH_Verdict.Bind(_LNGV_Row[1], "LLM_NavEventOwner_RefreshTerminalRoutes", "nav_owner\receipts_body.ahk"))
