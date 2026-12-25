; tests/unit/core/ui/tooltip/test_bubble_alone_steps.ahk

; ==============================================================================
; MODULE: The Bubble Without Its Neighbours
; DESCRIPTION:
; The shared bubble loaded without the words watched, the navigation keys and the
; predictions: it draws, updates and hides all the same (bubble_alone_body.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; The bubble by itself.
_bubbleAlone_Alone() {
	return ["the words shown are current", "11 |",
		"the words shown are told", "11 |",
		"the bubble shown is told", "- |",
		"draw again", "- gen 12/12 serial 20 shown 12 at 102,223 rows 1 windows w1 b1 words 2 | owned timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0) slow<Tooltip.ResolvePos,> still there(0)! visible(w1)! place(w1,102,223,55,57,21)! border(102,223,55,57,1)! timer(_TooltipTimerFn,-30000)! SetWindowPos(w1,-1)! UpdateWindow(w1)! SetWindowPos(b1,-1)! switch(announcements) timer(bound,-1) slow<Tooltip.Present,candidate,clamp,request_owner,owner,decision,position_context,absolute_deadline,deadline,in_place,reveal_content,reveal_paint,reveal_border,reveal_total,publish,accounting,notify,announce,post_present,dispose_schedule>",
		"draw", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 2 | owned timer(_TooltipTimerFn,0)! window(+AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound) back(tintR) font(norm cLABEL s8,Font) text(BackgroundTrans x41 y7 w8 h16|*) font(norm cTEXT s10,Font) text(BackgroundTrans x6 y4 w30 h20|abc) font(s1,Font) text(BackgroundSEP x0 y28 w55 h1|) font(norm cTEXT s10,Font) text(BackgroundTrans x6 y33 w30 h20|de) show(Hide w55 h57 x0 y0) region(w1,55,57,6) slow<Tooltip.Build,2 item(s)> where(0) slow<Tooltip.ResolvePos,> SetWindowPos(w1,0) border(102,223,55,57,0) still there(0)! timer(_TooltipTimerFn,-30000)! SetWindowPos(w1,-1)! UpdateWindow(w1)! SetWindowPos(b1,-1)! switch(announcements) slow<Tooltip.Present,candidate,clamp,prepare,corners,border,request_owner,owner,decision,position_context,absolute_deadline,deadline,retire,reveal_content,reveal_paint,reveal_border,reveal_total,publish,accounting,notify,announce,post_present,dispose_schedule>",
		"ask, then draw", "- gen 11/11 serial 21 shown 11 at 102,223 rows 1 windows w1 b1 words 2 | owned! refine no more! timer(bound,-1,0)! position still there(0) late<Tooltip.RenderQueue,1,1> owned timer(_TooltipTimerFn,0)! window(+AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound) back(tintR) font(norm cLABEL s8,Font) text(BackgroundTrans x41 y7 w8 h16|*) font(norm cTEXT s10,Font) text(BackgroundTrans x6 y4 w30 h20|abc) font(s1,Font) text(BackgroundSEP x0 y28 w55 h1|) font(norm cTEXT s10,Font) text(BackgroundTrans x6 y33 w30 h20|de) show(Hide w55 h57 x0 y0) region(w1,55,57,6) slow<Tooltip.Build,2 item(s)> where(0) slow<Tooltip.ResolvePos,> SetWindowPos(w1,0) border(102,223,55,57,0) still there(0)! timer(_TooltipTimerFn,-30000)! SetWindowPos(w1,-1)! UpdateWindow(w1)! SetWindowPos(b1,-1)! switch(announcements) slow<Tooltip.Present,candidate,clamp,prepare,corners,border,request_owner,owner,decision,position_context,absolute_deadline,deadline,retire,reveal_content,reveal_paint,reveal_border,reveal_total,publish,accounting,notify,announce,post_present,dispose_schedule>",
		"hide", "1 gen 12/12 serial 21 one parked nothing | refine no more! timer(_TooltipTimerFn,0)! hide border(b1)! ShowWindow(w1,0)! visible(w1)",
		"give back", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 2 | release(w1) recycle(b1) destroy(w1)",
		"reusable", "1 gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 2 |",
		"visible", "1 gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 2 |",
		"wait asked", "1 gen 10/0 serial 22 nothing | owned! refine no more! timer(bound,-1,0)! timer(bound,0)! refine no more!"]
}

_bubbleAlone_All() {
	Expected := _bubbleAlone_Alone()
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\bubble_alone_body.ahk"))
}
Test("bubble alone: it draws, updates and hides without the parts it tells (bubble-alone)", _bubbleAlone_All)
