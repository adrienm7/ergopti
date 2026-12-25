; tests/unit/ai/menu/test_ai_graph_off.ahk

; ==============================================================================
; MODULE: AI-Off Port (Windows)
; DESCRIPTION:
; What the driver finds in place of the AI runtime while the AI and the agent
; are off: nothing runs, Tab stays a Tab, the settings read as the file holds
; them, and the two menus offer the switches that load the runtime again. The
; port redefines the runtime's names, so its cases run in a private child.
;
; ROOT CAUSE ENCODED:
; The port answers for the runtime without a guard anywhere: one wrong answer
; swallows a Tab, keeps the driver from quitting or shows a switch that does
; nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

for _LAGO_Row in [["idle", "nothing runs and Tab stays a Tab"], ["refused", "an AI action that reaches it is an error"],
	["recovery", "an injected text still resets the prefix context"], ["settings", "the agent settings read as stored"],
	["menus", "the AI menu offers its switch"], ["agent", "the agent menu offers its modes"], ["bare", "without a snapshot the switch is shown alone"]]
	Test("AI-off port: " . _LAGO_Row[2], _LOCH_Verdict.Bind(_LAGO_Row[1], "ai\graph_off.ahk", "ai_graph_off_body.ahk"))
