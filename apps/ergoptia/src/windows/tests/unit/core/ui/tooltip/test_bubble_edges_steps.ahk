; tests/unit/core/ui/tooltip/test_bubble_edges_steps.ahk

; ==============================================================================
; MODULE: Edges Of The Shared Bubble
; DESCRIPTION:
; The first request ever, the bubble an update replaced, rows taken down for another
; bubble, sizes of nothing and windows half made (bubble_edges_body.ahk). A line is
; the answer and what is on the screen, then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class bubbleEdgesPiece {
	static Made := "window(+AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound)"
	static Marks := "position_context,absolute_deadline,deadline,"
	static Revealed := "reveal_content,reveal_paint,reveal_border,reveal_total,publish,accounting,notify,announce,post_present,dispose_schedule>"
	static Checked := "clamp,request_owner,owner,decision,"
	static Prepared := "clamp,prepare,corners,border,request_owner,owner,decision,"
	static Idle := "gen 10/0 serial 20 nothing |"
	static Trans := "text(BackgroundTrans "
	static Font := "font(norm cTEXT s10,Font)"
	static Hidden := "clear(0)! refine no more! timer(_TooltipTimerFn,0)! retire(1,none)! hide border(b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1)"
	static Shown := "publish(2)! suggested! presented(2) switch(announcements) drain"
	static Kept := "taking down 2 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 2 |"
}

; Drawn, updated and replaced.
_bubbleEdges_Drawn() {
	P := bubbleEdgesPiece
	return ["draw the first request ever", "- gen 11/11 serial 1 shown 11 at 102,223 rows 1 windows w1 b1 words 2 | owned! refine no more! timer(bound,-1,0)! position still there(0) late<Tooltip.RenderQueue,1,1> owned current(2) timer(_TooltipTimerFn,0)! " . P.Made . " back(tintR) font(norm cLABEL s8,Font) " . P.Trans . "x41 y7 w8 h16|*) " . P.Font . " " . P.Trans . "x6 y4 w30 h20|abc) font(s1,Font) text(BackgroundSEP x0 y28 w55 h1|) " . P.Font . " " . P.Trans . "x6 y33 w30 h20|de) show(Hide w55 h57 x0 y0) region(w1,55,57,6) slow<Tooltip.Build,2 item(s)> where(0) slow<Tooltip.ResolvePos,> SetWindowPos(w1,0) border(102,223,55,57,0) current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped! timer(_TooltipTimerFn,-30000)! SetWindowPos(w1,-1)! UpdateWindow(w1)! SetWindowPos(b1,-1)! " . P.Shown . " slow<Tooltip.Present,candidate," . P.Prepared . P.Marks . "retire," . P.Revealed,
		"update, the bubble before it thrown away", "- gen 12/12 serial 20 shown 12 at 102,223 rows 1 windows w1 b1 words 2 | owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0) slow<Tooltip.ResolvePos,> current(2)! still there(0)! swap(1,1)! retire(1,0)! visible(w1)! redraw(w1,0)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! redraw(w1,1)! place(w1,102,223,55,57,21)! redraw now w1! border(102,223,55,57,1)! swapped! timer(_TooltipTimerFn,-30000)! SetWindowPos(w1,-1)! UpdateWindow(w1)! SetWindowPos(b1,-1)! " . P.Shown . " timer(bound,-1) slow<Tooltip.Present,candidate," . P.Checked . P.Marks . "in_place," . P.Revealed . " later free",
		"replace, the bubble before it thrown away", "- gen 12/12 serial 20 shown 12 at 102,223 rows 1 windows w2 b2 words 1 | owned current(1) timer(_TooltipTimerFn,0)! " . P.Made . " back(tint) " . P.Font . " " . P.Trans . "x6 y4 w30 h20|abc) show(Hide w42 h28 x0 y0) region(w2,42,28,6) slow<Tooltip.Build,1 item(s)> where(0) slow<Tooltip.ResolvePos,> SetWindowPos(w2,0) border(102,223,42,28,0) current(1)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped! timer(_TooltipTimerFn,-30000)! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(1)! suggested! presented(1) switch(announcements) drain visible(w1) timer(bound,-1) slow<Tooltip.Present,candidate," . P.Prepared . P.Marks . "retire," . P.Revealed . " later release(w1) recycle(b1) destroy(w1) free",
		"draw where the caret no longer is", "- gen 13/13 serial 21 one parked nothing | owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0) slow<Tooltip.ResolvePos,> current(2)! still there(0)! drain timer(bound,-1) slow<Tooltip.Present,candidate," . P.Checked . P.Marks . "post_present,dispose_schedule> swap(1,0)! " . P.Hidden . " free later free"]
}

; Rows taken down, and hidden.
_bubbleEdges_Down() {
	P := bubbleEdgesPiece
	return ["take rows down for a newer bubble", "0 gen 11/11 serial 20 " . P.Kept,
		"take rows down for an older bubble", "0 gen 11/11 serial 20 " . P.Kept,
		"take rows down for this bubble", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | current(2) timer(bound,0)! timer(_TooltipTimerFn,0)! " . P.Made . " back(tint) " . P.Font . " " . P.Trans . "x6 y4 w10 h20|a) font(s1,Font) text(BackgroundSEP x0 y28 w22 h1|) " . P.Font . " " . P.Trans . "x6 y33 w10 h20|b) show(Hide w22 h57 x0 y0) region(w2,22,57,6) SetWindowPos(w2,0) border(102,223,22,57,0) current(2)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped! timer(_TooltipTimerFn,-300)! timer(bound,-100)! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! " . P.Shown . " visible(w1) free slow<Tooltip.DequeuePresent,candidate," . P.Prepared . P.Marks . "retire," . P.Revealed,
		"take rows down for another bubble", "0 gen 11/11 serial 20 " . P.Kept,
		"take rows down without a place", "0 gen 13/13 serial 21 one parked nothing | current(2) timer(bound,0)! timer(_TooltipTimerFn,0)! " . P.Made . " back(tint) " . P.Font . " " . P.Trans . "x6 y4 w10 h20|a) font(s1,Font) text(BackgroundSEP x0 y28 w22 h1|) " . P.Font . " " . P.Trans . "x6 y33 w10 h20|b) show(Hide w22 h57 x0 y0) timer(bound,-1) swap(1,0)! " . P.Hidden . " free",
		"take rows down without a text", "0 gen 13/13 serial 21 one parked nothing | current(2) timer(bound,0)! timer(_TooltipTimerFn,0)! " . P.Made . " back(tint) " . P.Font . " " . P.Trans . "x6 y4 w10 h20|a) timer(bound,-1) swap(1,0)! " . P.Hidden . " free",
		"take rows down without a window", "0 gen 13/13 serial 21 one parked nothing | current(2) timer(bound,0)! timer(_TooltipTimerFn,0)! " . P.Made . " swap(1,0)! " . P.Hidden . " free",
		"take rows down of a prediction without a window", "0 gen 12/12 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 2 | current(2) timer(bound,0)! timer(_TooltipTimerFn,0)! " . P.Made . " D<KEPT: hide tag=DequeueBuildFail ignored — a prediction owns the surface.>",
		"hide", "1 gen 12/12 serial 21 one parked nothing | swap(1,0)! " . P.Hidden . " free",
		"hide under another request", "0 gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 2 |"]
}

; Windows half made, and sizes of nothing.
_bubbleEdges_Sizes() {
	P := bubbleEdgesPiece
	return ["window half made", "raised Error no text | " . P.Made . " back(back) font(font,Font) text(style x1 y2 w3 h4|text) timer(bound,-1)",
		"window made", "Object " . P.Idle . " " . P.Made . " back(back) font(font,Font) text(style x1 y2 w3 h4|text) show(Hide w10 h20 x0 y0) region(w1,10,20,6)",
		"window refused", "raised Error no window | " . P.Made,
		"rows labelled <>", "13x10 6,4,1,2<a> " . P.Idle,
		"rows labelled <l>", "19x10 12,4,1,2<l> 6,4,1,2<a> " . P.Idle,
		"rows labelled <lm>", "20x10 12,4,2,2<lm> 6,4,1,2<a> " . P.Idle,
		"corners of 0x5", "0 " . P.Idle . " window",
		"corners of 5x0", "0 " . P.Idle . " window",
		"corners of 1x1", "1 " . P.Idle . " window region(w1,1,1,1)",
		"corners of -1x5", "0 " . P.Idle . " window",
		"frame of 0x5 by 0", ".................................................................................................... " . P.Idle,
		"frame of 5x0 by 0", ".................................................................................................... " . P.Idle,
		"frame of 0x5 by 2", ".................................................................................................... " . P.Idle,
		"frame of 5x0 by 2", ".................................................................................................... " . P.Idle,
		"frame of -1x3 by 0", ".................................................................................................... " . P.Idle,
		"frame of 1x1 by 0", "........................................#........................................................... " . P.Idle,
		"frame of 3x3 by 0", "........................................####.####................................................... " . P.Idle,
		"frame of 4x4 by 2", "........................................################............................................ " . P.Idle]
}

_bubbleEdges_All() {
	Expected := _bubbleEdges_Drawn()
	Expected.Push(_bubbleEdges_Down()*)
	Expected.Push(_bubbleEdges_Sizes()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\bubble_edges_body.ahk"))
}
Test("bubble edges: the first request, an old bubble and a size of nothing change only what is theirs (bubble-edges)", _bubbleEdges_All)
