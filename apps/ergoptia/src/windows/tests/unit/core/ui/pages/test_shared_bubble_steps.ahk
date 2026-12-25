; tests/unit/core/ui/pages/test_shared_bubble_steps.ahk

; ==============================================================================
; MODULE: Shared Bubble
; DESCRIPTION:
; The bubble of the previews asked for, drawn and shown over stand-ins
; (shared_bubble_body.ahk), then with each owner refusing or raising. A line is the
; answer, what the screen then holds and what was asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class SharedBubblePiece {
	static Shown := " rows 1 windows w1 b1 words 2 |"
	static Down := " clear(0)! refine no more! timer(_TooltipTimerFn,0)! retire(1,none)! hide border("
	static Row := " font(norm cTEXT s10,Font) text(BackgroundTrans x6 y"
	static Window := " window(+AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound) back(tint"
	static Raise := " SetWindowPos(w1,-1)! UpdateWindow(w1)! SetWindowPos(b1,-1)! publish("
	static Told := ")! suggested! presented("
	static Slow := ",request_owner,owner,decision,position_context,absolute_deadline,deadline"
	static Seen := ",reveal_content,reveal_paint,reveal_border,reveal_total,publish,accounting,notify,announce,post_present,dispose_schedule>"
	static Refused := " E<Presentation commit failed: "
	static Place := " slow<Tooltip.ResolvePos,>"
	static Safe := "! timer(_TooltipTimerFn,-30000)!"
	static None := " gen 12/12 serial 21 one parked nothing |"
	static Empty := " clear(0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain"
}

; The styles read, and what is asked of the bubble.
_SharedBubble_Asked() {
	P := SharedBubblePiece
	return ["styles", " FONT_NAME=Font FONT_SIZE=10 PADDING_X=6 PADDING_Y=4 OFFSET_BELOW=3 OFFSET_RIGHT=2 WINDOW_OFFSET_Y=9 SCREEN_MARGIN=5 LOADING_TEXT_HEX=LT TEXT_HEX=TEXT DEFAULT_BG_HEX=BG SEP_COLOR_HEX=SEP DIM_COLOR_HEX=DIM BORDER_COLOR_HEX=EDGE BORDER_ALPHA=0.20000000000000001 BORDER_THICKNESS=1 CORNER_RADIUS=6 LABEL_FONT_SIZE=8 LABEL_GAP=5 LABEL_COLOR_HEX=LABEL GLYPH_BADGE_HEX=CHIP GLYPH_BADGE_PAD_X=2 GLYPH_BADGE_PAD_Y=1 GLYPH_BADGE_GAP=3 HINT_COLOR_HEX=HINT INFO_COLOR_HEX=INFO INFO_FONT_SIZE=7 LINE_SPACING=11 HINT_SPACING=12 LIGHTNESS=0.10000000000000001 SATURATION=0.29999999999999999 MAX_CARET_HEIGHT_PX=40 WINDOW_BOTTOM_INSET_PX=13 TIMEOUT_DECREMENT_SEC=0.5 TIMEOUT_FLOOR_SEC=1 SAFETY_SEC=30 then 0 |",
		"ask", "1 gen 10/0 serial 21 waiting nothing | owned! refine no more! timer(bound,-1,0)!",
		"ask while paused", "0 gen 11/11 serial 21 nothing | swap(0,0)!" . P.Empty,
		"ask under a prediction", "0 gen 10/0 serial 20 nothing | owned!",
		"ask again", "1 gen 10/0 serial 22 waiting nothing | owned! refine no more! timer(bound,-1,0)! owned! refine no more! timer(bound,0)! timer(bound,-1,5)!",
		"ask for an owner", "1 gen 10/0 serial 21 waiting nothing | barrier! refine no more! timer(bound,-1,0)!",
		"ask for an owner while paused", "0 gen 10/0 serial 20 nothing |",
		"ask for an owner beside a barrier", "0 gen 10/0 serial 20 nothing | barrier!",
		"cancel", "1 gen 10/0 serial 22 nothing | owned! refine no more! timer(bound,-1,0)! timer(bound,0)! refine no more!",
		"cancel nothing", "0 gen 10/0 serial 20 nothing |",
		"cancel an owner's", "0 gen 10/0 serial 21 waiting nothing | barrier! refine no more! timer(bound,-1,0)!"]
}

; The demand drawn when its turn comes.
_SharedBubble_Drawn() {
	P := SharedBubblePiece
	return ["draw", "- gen 11/11 serial 21 shown 11 at 102,223" . P.Shown . " owned! refine no more! timer(bound,-1,0)! position still there(0) late<Tooltip.RenderQueue,1,1> owned current(2) timer(_TooltipTimerFn,0)!" . P.Window . "R) font(norm cLABEL s8,Font) text(BackgroundTrans x41 y7 w8 h16|*)" . P.Row . "4 w30 h20|abc) font(s1,Font) text(BackgroundSEP x0 y28 w55 h1|)" . P.Row . "33 w30 h20|de) show(Hide w55 h57 x0 y0) region(w1,55,57,6) slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,55,57,0) current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw without owned1", "- gen 11/11 serial 21 shown 11 at 102,223" . P.Shown . " refine no more! timer(bound,-1,0)! position still there(0) late<Tooltip.RenderQueue,1,1> owned current(2) timer(_TooltipTimerFn,0)!" . P.Window . "R) font(norm cLABEL s8,Font) text(BackgroundTrans x41 y7 w8 h16|*)" . P.Row . "4 w30 h20|abc) font(s1,Font) text(BackgroundSEP x0 y28 w55 h1|)" . P.Row . "33 w30 h20|de) show(Hide w55 h57 x0 y0) region(w1,55,57,6) slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,55,57,0) current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw without position1", "- gen 11/11 serial 21 shown 11 at 102,223" . P.Shown . " still there(0) late<Tooltip.RenderQueue,1,1> owned current(2) timer(_TooltipTimerFn,0)!" . P.Window . "R) font(norm cLABEL s8,Font) text(BackgroundTrans x41 y7 w8 h16|*)" . P.Row . "4 w30 h20|abc) font(s1,Font) text(BackgroundSEP x0 y28 w55 h1|)" . P.Row . "33 w30 h20|de) show(Hide w55 h57 x0 y0) region(w1,55,57,6) slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,55,57,0) current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw without still there1", "- gen 10/0 serial 21 nothing |",
		"draw without owned2", "- gen 11/11 serial 21 shown 11 at 102,223" . P.Shown . " current(2) timer(_TooltipTimerFn,0)!" . P.Window . "R) font(norm cLABEL s8,Font) text(BackgroundTrans x41 y7 w8 h16|*)" . P.Row . "4 w30 h20|abc) font(s1,Font) text(BackgroundSEP x0 y28 w55 h1|)" . P.Row . "33 w30 h20|de) show(Hide w55 h57 x0 y0) region(w1,55,57,6) slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,55,57,0) current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw without current1", "- gen 11/11 serial 22 nothing | swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without window1", "- gen 11/11 serial 21 shown 11 at 102,223" . P.Shown . " back(tintR) font(norm cLABEL s8,Font) text(BackgroundTrans x41 y7 w8 h16|*)" . P.Row . "4 w30 h20|abc) font(s1,Font) text(BackgroundSEP x0 y28 w55 h1|)" . P.Row . "33 w30 h20|de) show(Hide w55 h57 x0 y0) region(w1,55,57,6) slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,55,57,0) current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw without text1", "- gen 11/11 serial 21 shown 11 at 102,223" . P.Shown . P.Row . "4 w30 h20|abc) font(s1,Font) text(BackgroundSEP x0 y28 w55 h1|)" . P.Row . "33 w30 h20|de) show(Hide w55 h57 x0 y0) region(w1,55,57,6) slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,55,57,0) current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw without show1", "- gen 11/11 serial 21 shown 11 at 102,223" . P.Shown . " region(w1,55,57,6) slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,55,57,0) current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw without region1", "- gen 11/11 serial 21 shown 11 at 102,223" . P.Shown . " slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) region(w1,55,57,6) border(102,223,55,57,0) current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw without where1", "- gen 12/12 serial 22 nothing |" . P.Place . " timer(bound,-1) swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without SetWindowPos1", "- gen 12/12 serial 22 nothing | timer(bound,-1) swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without border1", "- gen 11/11 serial 21 shown 11 at 102,223 rows 1 windows w1  words 2 | current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . " SetWindowPos(w1,-1)! UpdateWindow(w1)! publish(2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire,reveal_content,reveal_paint,reveal_total,publish,accounting,notify,announce,post_present,dispose_schedule>",
		"draw without current2", "- gen 12/12 serial 22 one parked nothing | drain visible(w1) free slow<Tooltip.Present,candidate,clamp,prepare,corners,border,request_owner,owner,decision,post_present,dispose_schedule> swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without still there2", "- gen 12/12 serial 22 one parked nothing | drain visible(w1) free slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",post_present,dispose_schedule> swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without swap1", "- gen 12/12 serial 22 one parked nothing | drain visible(w1) free" . P.Refused . "Navigation owner refused the surface fence.> swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without swapped1", "- gen 12/12 serial 22 one parked nothing | drain" . P.Refused . "Navigation owner surface commit failed.> swap(1,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(1,none)! hide border(b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"draw without SetWindowPos2", "- gen 12/12 serial 22 one parked nothing | drain" . P.Refused . "(5)> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"draw without UpdateWindow1", "- gen 11/11 serial 21 shown 11 at 102,223" . P.Shown . " SetWindowPos(b1,-1)! publish(2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw without SetWindowPos3", "- gen 12/12 serial 22 one parked nothing | drain" . P.Refused . "(5)> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"draw without publish1", "- gen 12/12 serial 22 one parked nothing | drain" . P.Refused . "Visible-decision publication refused the revealed surface.> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"draw without presented1", "- gen 11/11 serial 21 shown 11 at 102,223" . P.Shown . " switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw without switch1", "- gen 11/11 serial 21 shown 11 at 102,223" . P.Shown . " drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw without owned1 raising", "raised Error no owned1 |",
		"draw without position1 raising", "- gen 11/11 serial 22 nothing | E<Deferred preview failed: no position1.> swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without still there1 raising", "- gen 11/11 serial 22 nothing | E<Deferred preview failed: no still there1.> swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without owned2 raising", "- gen 11/11 serial 22 nothing | E<Deferred preview failed: no owned2.> swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without current1 raising", "- gen 11/11 serial 22 nothing | E<Visible-decision freshness check failed: no current1> swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without window1 raising", "- gen 12/12 serial 22 nothing | swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without text1 raising", "- gen 12/12 serial 22 nothing | timer(bound,-1) swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without show1 raising", "- gen 12/12 serial 22 nothing | timer(bound,-1) swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without region1 raising", "- gen 12/12 serial 22 nothing | timer(bound,-1) swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without where1 raising", "- gen 12/12 serial 22 nothing | E<Deferred preview failed: no where1.> swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without SetWindowPos1 raising", "- gen 12/12 serial 22 nothing | timer(bound,-1) swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without border1 raising", "- gen 12/12 serial 22 nothing | timer(bound,-1) swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without current2 raising", "- gen 12/12 serial 22 one parked nothing | drain visible(w1) free" . P.Refused . "no current2> swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without still there2 raising", "- gen 12/12 serial 22 one parked nothing | drain visible(w1) free" . P.Refused . "no still there2> swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without swap1 raising", "- gen 12/12 serial 22 one parked nothing | drain visible(w1) free" . P.Refused . "no swap1> swap(0,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(0,none)! swapped! dismiss drain",
		"draw without swapped1 raising", "- gen 12/12 serial 22 one parked nothing | drain" . P.Refused . "no swapped1> swap(1,0)! clear(0)! timer(bound,0)! refine no more! timer(_TooltipTimerFn,0)! retire(1,none)! hide border(b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"draw without SetWindowPos2 raising", "- gen 12/12 serial 22 one parked nothing | drain" . P.Refused . "no SetWindowPos2> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"draw without UpdateWindow1 raising", "- gen 12/12 serial 22 one parked nothing | drain" . P.Refused . "no UpdateWindow1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"draw without SetWindowPos3 raising", "- gen 12/12 serial 22 one parked nothing | drain" . P.Refused . "no SetWindowPos3> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"draw without publish1 raising", "- gen 12/12 serial 22 one parked nothing | drain" . P.Refused . "no publish1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"draw without presented1 raising", "- gen 11/11 serial 21 shown 11 at 102,223" . P.Shown . " E<Visible-decision post-present callback failed: no presented1> switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw without switch1 raising", "- gen 11/11 serial 21 shown 11 at 102,223" . P.Shown . " E<Tooltip screen-reader notice failed: no switch1> drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw, asked again", "- gen 10/0 serial 22 waiting nothing | owned! refine no more! timer(bound,-1,0)! owned! refine no more! timer(bound,0)! timer(bound,-1,0)!",
		"draw, cancelled", "- gen 10/0 serial 22 nothing | owned! refine no more! timer(bound,-1,0)! timer(bound,0)! refine no more!",
		"draw while paused", "- gen 10/0 serial 21 nothing | owned! refine no more! timer(bound,-1,0)!",
		"draw, its place awaited", "- gen 10/0 serial 21 waiting nothing | owned! refine no more! timer(bound,-1,0)! position",
		"draw, its place prepared", "- gen 11/11 serial 21 taking down shown 11 at 373,109" . P.Shown . " owned! refine no more! timer(bound,-1,0)! position still there(7) late<Tooltip.RenderQueue,1,1> owned current(2) timer(_TooltipTimerFn,0)!" . P.Window . "R) font(norm cLABEL s8,Font) text(BackgroundTrans x41 y7 w8 h16|*)" . P.Row . "4 w30 h20|abc) font(s1,Font) text(BackgroundSEP x0 y28 w55 h1|)" . P.Row . "33 w30 h20|de) show(Hide w55 h57 x0 y0) region(w1,55,57,6) slow<Tooltip.Build,2 item(s)>" . P.Place . " SetWindowPos(w1,0) border(373,109,55,57,0) current(2)! still there(7)! swap(0,1)! retire(0,0)! swapped! timer(_TooltipTimerFn,-2500)!" . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"draw, its queue unknown", "- gen 11/11 serial 21 taking down shown 11 at 102,223" . P.Shown . " owned! refine no more! timer(bound,-1,0)! position still there(0) owned current(2) timer(_TooltipTimerFn,0)!" . P.Window . "R) font(norm cLABEL s8,Font) text(BackgroundTrans x41 y7 w8 h16|*)" . P.Row . "4 w30 h20|abc) font(s1,Font) text(BackgroundSEP x0 y28 w55 h1|)" . P.Row . "33 w30 h20|de) show(Hide w55 h57 x0 y0) region(w1,55,57,6) slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,55,57,0) current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped! timer(_TooltipTimerFn,-2500)!" . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen]
}

; What the picture is made of.
_SharedBubble_Pictures() {
	P := SharedBubblePiece
	return ["picture of a glyph alone", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . P.Window . ") font(norm ctint s8,Font) text(Center +0x200 BackgroundCHIP x6 y5 w12 h18|G) font(norm cTEXT s10,Font) text(BackgroundTrans x21 y4 w10 h20|a) font(s1,Font) text(BackgroundSEP x0 y28 w37 h1|) font(norm cTEXT s10,Font) text(BackgroundTrans x21 y33 w10 h20|b) show(Hide w37 h57 x0 y0) region(w1,37,57,6) slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,37,57,0) current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"picture of a text", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 1 |" . P.Window . ")" . P.Row . "4 w50 h20|hello) show(Hide w62 h28 x0 y0) region(w1,62,28,6) slow<Tooltip.Build,1 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,62,28,0) current(1)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "1" . P.Told . "1) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"picture of one row", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 1 |" . P.Window . ")" . P.Row . "4 w30 h20|row) show(Hide w42 h28 x0 y0) region(w1,42,28,6) slow<Tooltip.Build,1 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,42,28,0) current(1)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "1" . P.Told . "1) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"picture of rows", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 3 |" . P.Window . "R) font(norm ctintR s8,Font) text(Center +0x200 BackgroundCHIP x6 y5 w20 h18|G) font(norm cLABEL s8,Font) text(BackgroundTrans x127 y2 w24 h16|↵) font(norm cTEXT s10,Font) text(BackgroundTrans x29 y4 w90 h20|a) font(s1,Font) text(BackgroundSEP x0 y28 w154 h1|) font(norm s1,Font) text(BackgroundtintB x0 y29 w154 h28|) font(norm ctintB s8,Font) text(Center +0x200 Background707070 x6 y34 w20 h18|HH) font(norm c707070 s8,Font) text(BackgroundTrans x124 y36 w24 h16|*) font(norm cDIM strike s10,Font) text(BackgroundTrans x29 y33 w90 h20|long text) font(s1,Font) text(BackgroundSEP x0 y57 w154 h1|) font(norm s1,Font) text(Backgroundtint x0 y58 w154 h28|) font(norm cLABEL s8,Font) text(BackgroundTrans x124 y64 w24 h16|xyz) font(norm italic cMINE s10,Font) text(BackgroundTrans x29 y62 w90 h20|c) show(Hide w154 h86 x0 y0) region(w1,154,86,6) slow<Tooltip.Build,3 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,154,86,0) current(3)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "3" . P.Told . "3) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"picture in high contrast", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 1 |" . P.Window . ") font(norm ctint s8,Font) text(Center +0x200 BackgroundDIM x6 y5 w12 h18|G) font(norm cDIM s8,Font) text(BackgroundTrans x36 y6 w8 h16|z) font(norm cDIM strike s10,Font) text(BackgroundTrans x21 y4 w10 h20|a) show(Hide w50 h28 x0 y0) region(w1,50,28,6) slow<Tooltip.Build,1 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,50,28,0) current(1)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "1" . P.Told . "1) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"picture of nothing", "- gen 11/11 serial 21 nothing | owned swap(0,0)!" . P.Empty,
		"picture of a preview", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 1 | where(1)" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(1)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "1" . P.Told . "1) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen]
}

; How long it stays, and what makes it stale.
_SharedBubble_Times() {
	P := SharedBubblePiece
	return ["show for 3 seconds", "- gen 11/11 serial 20 taking down shown 11 at 102,223 rows 1 windows w1 b1 words 1 |" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(1)! still there(0)! swap(0,1)! retire(0,0)! swapped! timer(_TooltipTimerFn,-2500)!" . P.Raise . "1" . P.Told . "1) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"show for a moment", "- gen 11/11 serial 20 taking down shown 11 at 102,223 rows 1 windows w1 b1 words 1 |" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(1)! still there(0)! swap(0,1)! retire(0,0)! swapped! timer(_TooltipTimerFn,-1000)!" . P.Raise . "1" . P.Told . "1) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"show for its rows", "- gen 11/11 serial 20 taking down shown 11 at 102,223 rows 1 windows w1 b1 words 1 |" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(1)! still there(0)! swap(0,1)! retire(0,0)! swapped! timer(_TooltipTimerFn,-1500)!" . P.Raise . "1" . P.Told . "1) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"show with no safety", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 1 |" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(1)! still there(0)! swap(0,1)! retire(0,0)! swapped!" . P.Raise . "1" . P.Told . "1) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"show rows of several times", "- gen 11/11 serial 20 taking down 3 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 |" . P.Place . " SetWindowPos(w1,0) border(102,223,22,86,0) current(3)! still there(0)! swap(0,1)! retire(0,0)! swapped! timer(_TooltipTimerFn,-3500)! timer(bound,-1500)!" . P.Raise . "3" . P.Told . "3) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"show rows of one time", "- gen 11/11 serial 20 taking down shown 11 at 102,223" . P.Shown . P.Place . " SetWindowPos(w1,0) border(102,223,22,57,0) current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped! timer(_TooltipTimerFn,-1500)!" . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"show rows with an end", "- gen 11/11 serial 20 taking down 4 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 4 |" . P.Place . " SetWindowPos(w1,0) border(102,223,22,115,0) current(4)! still there(0)! swap(0,1)! retire(0,0)! swapped! timer(_TooltipTimerFn,-1000)! timer(bound,-100)!" . P.Raise . "4" . P.Told . "4) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"show a row that ended", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 1 |" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(1)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "1" . P.Told . "1) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"show rows that all ended", "- gen 11/11 serial 21 nothing | owned swap(0,0)!" . P.Empty,
		"show while paused", "0 gen 11/11 serial 21 nothing | swap(0,0)!" . P.Empty,
		"show under a prediction", "- gen 10/0 serial 20 nothing | owned",
		"show words changed", "- gen 11/11 serial 21 nothing | owned current(2) swap(0,0)!" . P.Empty,
		"show words changed at the end", "-" . P.None . P.Place . " SetWindowPos(w1,0) border(102,223,55,57,0) current(2)! drain visible(w1) free slow<Tooltip.Present,candidate,clamp,prepare,corners,border,request_owner,owner,decision,post_present,dispose_schedule> swap(0,0)!" . P.Empty,
		"show for another request", "- gen 10/0 serial 20 nothing | owned current(2)",
		"show for this request", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . P.Place . " SetWindowPos(w1,0) border(102,223,55,57,0) current(2)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"show, a newer bubble while checked", "- gen 11/0 serial 20 nothing | owned current(2)",
		"show, a newer bubble while made", "- gen 12/11 serial 20 nothing | show(Hide w55 h57 x0 y0) region(w1,55,57,6) slow<Tooltip.Build,2 item(s)> timer(bound,-1)",
		"show, a newer bubble while placed", "- gen 12/11 serial 20 nothing | where(0)" . P.Place . " timer(bound,-1)",
		"show, a newer bubble while bordered", "- gen 12/11 serial 20 nothing | border(102,223,55,57,0) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp,prepare,corners,border,request_owner,owner,post_present,dispose_schedule>",
		"show, a newer request while checked", "- gen 10/0 serial 21 nothing | owned current(2)",
		"show, a newer request while made", "- gen 11/11 serial 21 nothing | show(Hide w55 h57 x0 y0) region(w1,55,57,6) slow<Tooltip.Build,2 item(s)> timer(bound,-1)",
		"show, a newer request while placed", "- gen 11/11 serial 21 nothing | where(0)" . P.Place . " timer(bound,-1)",
		"show, a newer request while bordered", "- gen 11/11 serial 21 nothing | border(102,223,55,57,0) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp,prepare,corners,border,request_owner,owner,post_present,dispose_schedule>"]
}

; The bubble of an owner, who writes its own record.
_SharedBubble_Owned() {
	P := SharedBubblePiece
	return ["own", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 0 | barrier owned timer(_TooltipTimerFn,0)!" . P.Window . ")" . P.Row . "4 w10 h20|a) show(Hide w22 h28 x0 y0) region(w1,22,28,6) slow<Tooltip.Build,1 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(0)! still there(0)! commit(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "0" . P.Told . "0) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"own without barrier1", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 0 | owned timer(_TooltipTimerFn,0)!" . P.Window . ")" . P.Row . "4 w10 h20|a) show(Hide w22 h28 x0 y0) region(w1,22,28,6) slow<Tooltip.Build,1 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(0)! still there(0)! commit(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "0" . P.Told . "0) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"own without owned1", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 0 | timer(_TooltipTimerFn,0)!" . P.Window . ")" . P.Row . "4 w10 h20|a) show(Hide w22 h28 x0 y0) region(w1,22,28,6) slow<Tooltip.Build,1 item(s)> where(0)" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(0)! still there(0)! commit(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "0" . P.Told . "0) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"own without where1", "0 gen 12/12 serial 21 nothing |" . P.Place . " timer(bound,-1) swap(0,0)!" . P.Empty,
		"own without current1", "-" . P.None . " drain visible(w1) free slow<Tooltip.Present,candidate,clamp,prepare,corners,border,request_owner,owner,decision,post_present,dispose_schedule> swap(0,0)!" . P.Empty,
		"own without still there1", "-" . P.None . " drain visible(w1) free slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",post_present,dispose_schedule> swap(0,0)!" . P.Empty,
		"own without commit1", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 0 | swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "0" . P.Told . "0) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"own without swap1", "0" . P.None . " drain visible(w1) free" . P.Refused . "Navigation owner refused the surface fence.> swap(0,0)!" . P.Empty,
		"own without publish1", "0" . P.None . " drain" . P.Refused . "Visible-decision publication refused the revealed surface.> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"own without presented1", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 0 | switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"own without switch1", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 0 | drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"own without barrier1 raising", "raised Error no barrier1 |",
		"own without owned1 raising", "raised Error no owned1 |",
		"own without where1 raising", "raised Error no where1 |",
		"own without current1 raising", "0" . P.None . " drain visible(w1) free" . P.Refused . "no current1> swap(0,0)!" . P.Empty,
		"own without still there1 raising", "0" . P.None . " drain visible(w1) free" . P.Refused . "no still there1> swap(0,0)!" . P.Empty,
		"own without commit1 raising", "0" . P.None . " drain visible(w1) free" . P.Refused . "no commit1> swap(0,0)!" . P.Empty,
		"own without swap1 raising", "0" . P.None . " drain visible(w1) free" . P.Refused . "no swap1> swap(0,0)!" . P.Empty,
		"own without publish1 raising", "0" . P.None . " drain" . P.Refused . "no publish1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"own without presented1 raising", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 0 | E<Visible-decision post-present callback failed: no presented1> switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"own without switch1 raising", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 0 | E<Tooltip screen-reader notice failed: no switch1> drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"own a prediction", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 0 |" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(0)! still there(0)! commit(0)! swap(0,1)! retire(0,life)! swapped! timer(_TooltipTimerFn,-400)!" . P.Raise . "0" . P.Told . "0) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"own a loading", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 0 |" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(0)! still there(0)! commit(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "0" . P.Told . "0) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"own a prediction without an end", "- gen 11/11 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 0 |" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(0)! still there(0)! commit(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . P.Raise . "0" . P.Told . "0) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"own while paused", "0 gen 10/0 serial 20 nothing |",
		"own under a barrier", "0 gen 10/0 serial 20 nothing | barrier",
		"own a swap to try again", "0 gen 11/11 serial 20 one parked nothing |" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(0)! still there(0)! commit(0)! swap(0,1)! abort! drain visible(w1) free",
		"own, superseded", "0 gen 11/11 serial 20 one parked nothing |" . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(0)! still there(0)! commit(0)! drain visible(w1) free",
		"own, ended", "0" . P.None . P.Place . " SetWindowPos(w1,0) border(102,223,22,28,0) current(0)! still there(0)! commit(0)! drain visible(w1) free swap(0,0)!" . P.Empty]
}

_SharedBubble_All() {
	Expected := _SharedBubble_Asked()
	Expected.Push(_SharedBubble_Drawn()*)
	Expected.Push(_SharedBubble_Pictures()*)
	Expected.Push(_SharedBubble_Times()*)
	Expected.Push(_SharedBubble_Owned()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\shared_bubble_body.ahk"))
}
Test("shared bubble: a bubble is asked for, drawn and shown, or given back (shared-bubble-steps)", _SharedBubble_All)
