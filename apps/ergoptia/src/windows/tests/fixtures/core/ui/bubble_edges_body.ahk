; tests/fixtures/core/ui/bubble_edges_body.ahk

; ==============================================================================
; MODULE: Edges Of The Shared Bubble
; DESCRIPTION:
; The first request ever, the bubble an update replaced once it is thrown away,
; rows taken down for an older bubble, sizes of nothing and the words of the log,
; over the stand-ins of the shared bubble. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\shared_bubble_doors.ahk

Other := [{Text: "xyz", ColorHex: "R", TriggerLabel: "*"}, {Text: "de", ColorHex: "R"}]
; What was put off to the next moment, done in its order.
Finish(Answer) {
	Story.Say("later")
	for Row in Timers.Clone()
		if Row.Period == -1
			Row.Fn.Call()
	return Answer
}
FirstEver() {
	global _TooltipRequestSerial := 0
	TooltipShow(First)
	return Fire()
}
Run("draw the first request ever", FirstEver)
After("update, the bubble before it thrown away", (*) => Finish(Shown(_TooltipShowNow(Other))), Map("visible1", 1, "visible2", 1))
After("replace, the bubble before it thrown away", (*) => Finish(Shown(_TooltipShowNow([{Text: "abc"}]))), Map("visible1", 1, "visible2", 1))
After("draw where the caret no longer is", (*) => Finish(Shown(_TooltipShowNow(Other))), Map("still there1", 0))

; Rows taken down.
Rows := [{Text: "a", ExpireOriginTick: "soon", ExpireDurationMs: 300}, {Text: "b", ExpireOriginTick: "soon", ExpireDurationMs: 100}]
Rebuild(Step, Surface) => Shown(_TooltipDequeueRebuild(Rows, _TooltipGeneration + Step, Surface))
for Name, Step in Map("this", 0, "an older", -1, "a newer", 1)
	After("take rows down for " . Name . " bubble", Rebuild.Bind(Step), , , , Rows)
After("take rows down for another bubble", (*) => Shown(_TooltipDequeueRebuild(Rows, _TooltipGeneration, {Generation: _TooltipGeneration})), , , , Rows)
for Name, Said in Map("window", Map("window1", Error("no window")), "text", Map("text1", Error("no text")), "place", Map("show1", Error("no place")))
	After("take rows down without a " . Name, Rebuild.Bind(0), Said, , , Rows)
After("take rows down of a prediction without a window", (Surface) => (Surface.LlmPresented := {Kind: "prediction"}, Rebuild(0, Surface)), Map("window1", Error("no window")), , , Rows)
After("hide", (*) => Shown(TooltipHide("reason", true))), After("hide under another request", (*) => Shown(TooltipHide("reason", true, , , 5)))

; A window that cannot be made, and one that is half made.
Plan() => {BackColor: "back", Controls: [_TooltipPlanControl("font", "style", 1, 2, 3, 4, "text")], W: 10, H: 20, Signature: "s"}
for Name, Said in Map("made", 0, "refused", Map("window1", Error("no window")), "half made", Map("text1", Error("no text")))
	Run("window " . Name, () => Type(_TooltipBuildGuiFromPlan(Plan())), Said)

; Sizes of nothing, and of one.
Replace(_TooltipMeasureTextSize, (Text, Size, *) => {W: StrLen(Text), H: 2})
Laid(Items) {
	Made := _TooltipLayoutPlan(Items), Text := Made.W . "x" . Made.H
	for Control in Made.Controls
		Text .= " " . Control.X . "," . Control.Y . "," . Control.W . "," . Control.H . "<" . Control.Text . ">"
	return Text
}
for Label in ["", "l", "lm"]
	Run("rows labelled <" . Label . ">", Laid.Bind([{Text: "a", TriggerLabel: Label}]))
for Size in [[0, 5], [5, 0], [1, 1], [-1, 5]]
	Run("corners of " . Size[1] . "x" . Size[2], ((W, H) => (Row := {Gui: Window(""), W: W, H: H}, _TooltipApplyStackedCorners(Row), Row.HasOwnProp("CornersApplied"))).Bind(Size*))
; The picture lies inside a larger memory, whose bytes around it must stay.
Framed(W, H, Corner) {
	Memory := Buffer(400, 255)
	_TooltipFixBorderAlpha(Memory.Ptr + 160, W, H, Corner, 0x11223344)
	Text := ""
	loop 100
		Value := NumGet(Memory, (A_Index - 1) * 4, "UInt"), Text .= Value == 0xFFFFFFFF ? "." : Value == 0x11223344 ? "#" : Value == 0 ? "0" : "?"
	return Text
}
for Size in [[0, 5, 0], [5, 0, 0], [0, 5, 2], [5, 0, 2], [-1, 3, 0], [1, 1, 0], [3, 3, 0], [4, 4, 2]]
	Run("frame of " . Size[1] . "x" . Size[2] . " by " . Size[3], Framed.Bind(Size*))
ExitApp(0)
