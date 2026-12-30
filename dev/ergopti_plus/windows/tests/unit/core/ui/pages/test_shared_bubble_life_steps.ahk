; tests/unit/core/ui/pages/test_shared_bubble_life_steps.ahk

; ==============================================================================
; MODULE: Life Of The Shared Bubble
; DESCRIPTION:
; The bubble on the screen updated in place, put away and taken again, its rows
; taken down, hidden, read aloud and given back over stand-ins
; (shared_bubble_life_body.ahk). A line is the answer, what the screen then holds
; and what was asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class SharedLifePiece {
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

; A bubble updated in place.
_SharedLife_Updates1() {
	P := SharedLifePiece
	return ["update with the same", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(1,1)! retire(1,0)! visible(w1)! place(w1,102,223,55,57,21)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with another text", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(1,1)! retire(1,0)! visible(w1)! redraw(w1,0)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! redraw(w1,1)! place(w1,102,223,55,57,21)! redraw now w1! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with another text without owned1", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(1,1)! retire(1,0)! visible(w1)! redraw(w1,0)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! redraw(w1,1)! place(w1,102,223,55,57,21)! redraw now w1! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with another text without current1", "- gen 12/12 serial 21 nothing | swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with another text without where1", "0 gen 13/13 serial 21 nothing |" . P.Place . " timer(bound,-1) swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with another text without current2", "- gen 13/13 serial 21 nothing | drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp,request_owner,owner,decision,post_present,dispose_schedule> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with another text without still there1", "- gen 13/13 serial 21 nothing | drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",post_present,dispose_schedule> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with another text without swap1", "0 gen 13/13 serial 21 nothing | drain timer(bound,-1)" . P.Refused . "Navigation owner refused the surface fence.> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with another text without visible1", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with another text without place1", "0 gen 13/13 serial 21 one parked nothing | abort! drain timer(bound,-1)" . P.Refused . "(5)> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with another text without border1", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with another text without swapped1", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "Navigation owner surface commit failed.> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with another text without SetWindowPos1", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "(5)> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with another text without UpdateWindow1", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " SetWindowPos(b1,-1)! publish(2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with another text without SetWindowPos2", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "(5)> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with another text without publish1", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "Visible-decision publication refused the revealed surface.> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with another text without presented1", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with another text without switch1", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with another text without owned1 raising", "raised Error no owned1 |",
		"update with another text without current1 raising", "- gen 12/12 serial 21 nothing | E<Visible-decision freshness check failed: no current1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with another text without where1 raising", "raised Error no where1 |",
		"update with another text without current2 raising", "0 gen 13/13 serial 21 nothing | drain timer(bound,-1)" . P.Refused . "no current2> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with another text without still there1 raising", "0 gen 13/13 serial 21 nothing | drain timer(bound,-1)" . P.Refused . "no still there1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with another text without swap1 raising", "0 gen 13/13 serial 21 nothing | drain timer(bound,-1)" . P.Refused . "no swap1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with another text without visible1 raising", "0 gen 13/13 serial 21 one parked nothing | abort! drain timer(bound,-1)" . P.Refused . "no visible1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with another text without place1 raising", "0 gen 13/13 serial 21 one parked nothing | abort! drain timer(bound,-1)" . P.Refused . "no place1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with another text without border1 raising", "0 gen 13/13 serial 21 one parked nothing | abort! drain timer(bound,-1)" . P.Refused . "no border1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with another text without swapped1 raising", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "no swapped1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with another text without SetWindowPos1 raising", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "no SetWindowPos1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with another text without UpdateWindow1 raising", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "no UpdateWindow1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with another text without SetWindowPos2 raising", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "no SetWindowPos2> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with another text without publish1 raising", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "no publish1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with another text without presented1 raising", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " E<Visible-decision post-present callback failed: no presented1> switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with another text without switch1 raising", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " E<Tooltip screen-reader notice failed: no switch1> drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with a wider text", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(1,1)! retire(1,0)! visible(w1)! redraw(w1,0)! move(121,7,8,16)! retext(a wider one)! move(6,4,110,20)! move(0,28,135,1)! move(6,33,110,20)! region(w1,135,57,6)! redraw(w1,1)! place(w1,102,223,135,57,20)! redraw now w1! border(102,223,135,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update of a hidden one", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(1,1)! retire(1,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with the same, refused", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(1,1)! retire(1,0)! visible(w1)! place(w1,102,223,55,57,21)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with the same, refused without owned1", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(1,1)! retire(1,0)! visible(w1)! place(w1,102,223,55,57,21)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with the same, refused without current1", "- gen 12/12 serial 21 nothing | swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with the same, refused without where1", "0 gen 13/13 serial 21 nothing |" . P.Place . " timer(bound,-1) swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with the same, refused without current2", "- gen 13/13 serial 21 nothing | drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp,request_owner,owner,decision,post_present,dispose_schedule> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with the same, refused without still there1", "- gen 13/13 serial 21 nothing | drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",post_present,dispose_schedule> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with the same, refused without swap1", "0 gen 13/13 serial 21 nothing | drain timer(bound,-1)" . P.Refused . "Navigation owner refused the surface fence.> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with the same, refused without visible1", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " back(tintR)! move(41,7,8,16)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with the same, refused without place1", "0 gen 13/13 serial 21 one parked nothing | abort! drain timer(bound,-1)" . P.Refused . "(5)> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with the same, refused without border1", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with the same, refused without swapped1", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "Navigation owner surface commit failed.> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with the same, refused without SetWindowPos1", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "(5)> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with the same, refused without UpdateWindow1", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " SetWindowPos(b1,-1)! publish(2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with the same, refused without SetWindowPos2", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "(5)> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with the same, refused without publish1", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "Visible-decision publication refused the revealed surface.> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with the same, refused without presented1", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with the same, refused without switch1", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with the same, refused without owned1 raising", "raised Error no owned1 |",
		"update with the same, refused without current1 raising", "- gen 12/12 serial 21 nothing | E<Visible-decision freshness check failed: no current1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with the same, refused without where1 raising", "raised Error no where1 |",
		"update with the same, refused without current2 raising", "0 gen 13/13 serial 21 nothing | drain timer(bound,-1)" . P.Refused . "no current2> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with the same, refused without still there1 raising", "0 gen 13/13 serial 21 nothing | drain timer(bound,-1)" . P.Refused . "no still there1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with the same, refused without swap1 raising", "0 gen 13/13 serial 21 nothing | drain timer(bound,-1)" . P.Refused . "no swap1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"update with the same, refused without visible1 raising", "0 gen 13/13 serial 21 one parked nothing | abort! drain timer(bound,-1)" . P.Refused . "no visible1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with the same, refused without place1 raising", "0 gen 13/13 serial 21 one parked nothing | abort! drain timer(bound,-1)" . P.Refused . "no place1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with the same, refused without border1 raising", "0 gen 13/13 serial 21 one parked nothing | abort! drain timer(bound,-1)" . P.Refused . "no border1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with the same, refused without swapped1 raising", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "no swapped1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with the same, refused without SetWindowPos1 raising", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "no SetWindowPos1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with the same, refused without UpdateWindow1 raising", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "no UpdateWindow1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with the same, refused without SetWindowPos2 raising", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "no SetWindowPos2> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with the same, refused without publish1 raising", "0 gen 13/13 serial 21 one parked nothing | drain timer(bound,-1)" . P.Refused . "no publish1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update with the same, refused without presented1 raising", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " E<Visible-decision post-present callback failed: no presented1> switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with the same, refused without switch1 raising", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " E<Tooltip screen-reader notice failed: no switch1> drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update with another shape", "- gen 12/12 serial 20 shown 12 at 102,223 rows 1 windows w2 b2 words 1 | owned current(1) timer(_TooltipTimerFn,0)!" . P.Window . ")" . P.Row . "4 w30 h20|abc) show(Hide w42 h28 x0 y0) region(w2,42,28,6) slow<Tooltip.Build,1 item(s)> where(0)" . P.Place . " SetWindowPos(w2,0) border(102,223,42,28,0) current(1)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped" . P.Safe . " SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(1" . P.Told . "1) switch(announcements) drain visible(w1) timer(bound,-1) slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen]
}

; A bubble updated in place.
_SharedLife_Updates2() {
	P := SharedLifePiece
	return ["update with another color", "- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(1,1)! retire(1,0)! visible(w1)! redraw(w1,0)! back(tintB)! move(41,7,8,16)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! redraw(w1,1)! place(w1,102,223,55,57,21)! redraw now w1! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"update for an owner", "- gen 12/12 serial 20 one parked shown 12 at 102,223 rows 1 windows w2 b2 words 0 | barrier owned timer(_TooltipTimerFn,0)!" . P.Window . "R) font(norm cLABEL s8,Font) text(BackgroundTrans x41 y7 w8 h16|*)" . P.Row . "4 w30 h20|abc) font(s1,Font) text(BackgroundSEP x0 y28 w55 h1|)" . P.Row . "33 w30 h20|de) show(Hide w55 h57 x0 y0) region(w2,55,57,6) slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " SetWindowPos(w2,0) border(102,223,55,57,0) current(0)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped" . P.Safe . " SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(0" . P.Told . "0) switch(announcements) drain visible(w1) free slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"update of a prediction", "- gen 12/12 serial 20 shown 12 at 102,223 rows 1 windows w2 b2 words 2 | owned current(2) timer(_TooltipTimerFn,0)!" . P.Window . "R) font(norm cLABEL s8,Font) text(BackgroundTrans x41 y7 w8 h16|*)" . P.Row . "4 w30 h20|abc) font(s1,Font) text(BackgroundSEP x0 y28 w55 h1|)" . P.Row . "33 w30 h20|de) show(Hide w55 h57 x0 y0) region(w2,55,57,6) slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " SetWindowPos(w2,0) border(102,223,55,57,0) current(2)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped" . P.Safe . " SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"update, its bubble replaced meanwhile", "- gen 13/13 serial 21 one parked nothing | owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp,request_owner,owner,post_present,dispose_schedule> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"update of other controls", "0 gen 13/13 serial 21 one parked nothing | owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(1,1)! retire(1,0)! abort! drain timer(bound,-1)" . P.Refused . "Tooltip reuse refused: the window has a different control set.> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free"]
}

; A bubble put away, then taken again.
_SharedLife_Again() {
	P := SharedLifePiece
	return ["taken again", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(0,1)! retire(0,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without swap1", "0- gen 12/12 serial 20 shown 12 at 102,223" . P.Shown . " owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(1,1)! retire(1,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain timer(bound,-1) slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place" . P.Seen,
		"taken again without clear1", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " refine no more! timer(_TooltipTimerFn,0)! retire(1,none)! hide border(b1)! ShowWindow(w1,0)! swapped! drain visible(w1) free owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(0,1)! retire(0,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without hide border1", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(0,1)! retire(0,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without ShowWindow1", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " swapped! dismiss drain visible(w1) free owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(0,1)! retire(0,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without swapped1", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " dismiss drain visible(w1) free owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(0,1)! retire(0,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without dismiss1", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " drain visible(w1) free owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(0,1)! retire(0,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without visible1", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " free owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(0,1)! retire(0,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without free1", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(0,1)! retire(0,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without owned1", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(0,1)! retire(0,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without current1", "1- gen 13/13 serial 22 one parked nothing | swap(0,0)!" . P.Empty,
		"taken again without where1", "10 gen 14/14 serial 22 nothing |" . P.Place . " timer(bound,-1) swap(0,0)!" . P.Empty,
		"taken again without current2", "1- gen 14/14 serial 22 one parked nothing | drain visible(w1) free slow<Tooltip.Present,candidate,clamp,request_owner,owner,decision,post_present,dispose_schedule> swap(0,0)!" . P.Empty,
		"taken again without still there1", "1- gen 14/14 serial 22 one parked nothing | drain visible(w1) free slow<Tooltip.Present,candidate,clamp" . P.Slow . ",post_present,dispose_schedule> swap(0,0)!" . P.Empty,
		"taken again without swap2", "10 gen 14/14 serial 22 one parked nothing | drain visible(w1) free" . P.Refused . "Navigation owner refused the surface fence.> swap(0,0)!" . P.Empty,
		"taken again without visible2", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without region1", "10 gen 14/14 serial 22 one parked nothing | abort! drain visible(w1) free" . P.Refused . "Tooltip reuse could not reshape the content window.> swap(0,0)!" . P.Empty,
		"taken again without place1", "10 gen 14/14 serial 22 one parked nothing | abort! drain visible(w1) free" . P.Refused . "(5)> swap(0,0)!" . P.Empty,
		"taken again without border1", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without swapped2", "10 gen 14/14 serial 22 one parked nothing | drain" . P.Refused . "Navigation owner surface commit failed.> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"taken again without SetWindowPos1", "10 gen 14/14 serial 22 one parked nothing | drain" . P.Refused . "(5)> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"taken again without UpdateWindow1", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " SetWindowPos(b1,-1)! publish(2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without SetWindowPos2", "10 gen 14/14 serial 22 one parked nothing | drain" . P.Refused . "(5)> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"taken again without publish1", "10 gen 14/14 serial 22 one parked nothing | drain" . P.Refused . "Visible-decision publication refused the revealed surface.> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"taken again without presented1", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without switch1", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without swap1 raising", "raised Error no swap1 |",
		"taken again without clear1 raising", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " timer(bound,-1)! refine no more! timer(_TooltipTimerFn,0)! retire(1,none)! hide border(b1)! ShowWindow(w1,0)! swapped! drain visible(w1) free owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(0,1)! retire(0,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without hide border1 raising", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(0,1)! retire(0,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without ShowWindow1 raising", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " swapped! dismiss drain visible(w1) free owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(0,1)! retire(0,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without swapped1 raising", "raised Error no swapped1 |",
		"taken again without dismiss1 raising", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " E<Visible-decision dismissal failed: no dismiss1> drain visible(w1) free owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " current(2)! still there(0)! swap(0,1)! retire(0,0)! visible(w1)! back(tintR)! move(41,7,8,16)! retext(xyz)! move(6,4,30,20)! move(0,28,55,1)! move(6,33,30,20)! region(w1,55,57,6)! place(w1,102,223,55,57,20)! border(102,223,55,57,1)! swapped" . P.Safe . P.Raise . "2" . P.Told . "2) switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without visible1 raising", "raised Error no visible1 |",
		"taken again without free1 raising", "raised Error no free1 |",
		"taken again without owned1 raising", "raised Error no owned1 |",
		"taken again without current1 raising", "1- gen 13/13 serial 22 one parked nothing | E<Visible-decision freshness check failed: no current1> swap(0,0)!" . P.Empty,
		"taken again without where1 raising", "raised Error no where1 |",
		"taken again without current2 raising", "10 gen 14/14 serial 22 one parked nothing | drain visible(w1) free" . P.Refused . "no current2> swap(0,0)!" . P.Empty,
		"taken again without still there1 raising", "10 gen 14/14 serial 22 one parked nothing | drain visible(w1) free" . P.Refused . "no still there1> swap(0,0)!" . P.Empty,
		"taken again without swap2 raising", "10 gen 14/14 serial 22 one parked nothing | drain visible(w1) free" . P.Refused . "no swap2> swap(0,0)!" . P.Empty,
		"taken again without visible2 raising", "10 gen 14/14 serial 22 one parked nothing | abort! drain visible(w1) free" . P.Refused . "no visible2> swap(0,0)!" . P.Empty,
		"taken again without region1 raising", "10 gen 14/14 serial 22 one parked nothing | abort! drain visible(w1) free" . P.Refused . "no region1> swap(0,0)!" . P.Empty,
		"taken again without place1 raising", "10 gen 14/14 serial 22 one parked nothing | abort! drain visible(w1) free" . P.Refused . "no place1> swap(0,0)!" . P.Empty,
		"taken again without border1 raising", "10 gen 14/14 serial 22 one parked nothing | abort! drain visible(w1) free" . P.Refused . "no border1> swap(0,0)!" . P.Empty,
		"taken again without swapped2 raising", "10 gen 14/14 serial 22 one parked nothing | drain" . P.Refused . "no swapped2> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"taken again without SetWindowPos1 raising", "10 gen 14/14 serial 22 one parked nothing | drain" . P.Refused . "no SetWindowPos1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"taken again without UpdateWindow1 raising", "10 gen 14/14 serial 22 one parked nothing | drain" . P.Refused . "no UpdateWindow1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"taken again without SetWindowPos2 raising", "10 gen 14/14 serial 22 one parked nothing | drain" . P.Refused . "no SetWindowPos2> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"taken again without publish1 raising", "10 gen 14/14 serial 22 one parked nothing | drain" . P.Refused . "no publish1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"taken again without presented1 raising", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " E<Visible-decision post-present callback failed: no presented1> switch(announcements) drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again without switch1 raising", "1- gen 13/13 serial 21 shown 13 at 102,223" . P.Shown . " E<Tooltip screen-reader notice failed: no switch1> drain slow<Tooltip.Present,candidate,clamp" . P.Slow . ",in_place,retire" . P.Seen,
		"taken again otherwise", "1- gen 13/13 serial 21 shown 13 at 102,223 rows 1 windows w2 b2 words 1 | swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free owned current(1) timer(_TooltipTimerFn,0)! release(w1) recycle(b1) destroy(w1) free" . P.Window . ")" . P.Row . "4 w30 h20|abc) show(Hide w42 h28 x0 y0) region(w2,42,28,6) slow<Tooltip.Build,1 item(s)> where(0)" . P.Place . " SetWindowPos(w2,0) border(102,223,42,28,0) current(1)! still there(0)! swap(0,1)! retire(0,0)! swapped" . P.Safe . " SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(1" . P.Told . "1) switch(announcements) drain slow<Tooltip.Present,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"put away while visible", "1 gen 12/12 serial 21 nothing | swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"put away twice", "10 gen 11/11 serial 20 one parked shown 11 at 102,223" . P.Shown . " visible(w1) visible(w1)",
		"put away without a border", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"taken again for a stale request", "- gen 13/13 serial 22 one parked nothing | swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free owned current(2) timer(_TooltipTimerFn,0)! slow<Tooltip.Build,2 item(s)> where(0)" . P.Place . " visible(w1) free",
		"reusable with nothing", "1 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"reusable with two rows", "0 gen 11/11 serial 20 shown 11 at 102,223 rows 2 windows w1 b1 words 2 |",
		"reusable with no rows", "0 gen 11/11 serial 20 shown 11 at 102,223 rows 0 windows w1 b1 words 2 |",
		"reusable with no border", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"reusable with a prediction", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"reusable with no controls", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"reusable with no signature", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"reusable with no window", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"reusable, nothing", "0 gen 10/0 serial 20 nothing |"]
}

; The rows taken down as their time ends.
_SharedLife_Rows() {
	P := SharedLifePiece
	return ["take one down", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | current(2) timer(bound,0)! timer(_TooltipTimerFn,0)!" . P.Window . ")" . P.Row . "4 w10 h20|a) font(s1,Font) text(BackgroundSEP x0 y28 w22 h1|)" . P.Row . "33 w10 h20|c) show(Hide w22 h57 x0 y0) region(w2,22,57,6) SetWindowPos(w2,0) border(102,223,22,57,0) current(2)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped! timer(_TooltipTimerFn,-300)! timer(bound,-300)! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(2" . P.Told . "2) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without current1", "1" . P.None . " swap(1,0)! clear(0)! refine no more! timer(_TooltipTimerFn,0)! timer(bound,0)! retire(1,none)! hide border(b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"take one down without window1", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | back(tint)" . P.Row . "4 w10 h20|a) font(s1,Font) text(BackgroundSEP x0 y28 w22 h1|)" . P.Row . "33 w10 h20|c) show(Hide w22 h57 x0 y0) region(w2,22,57,6) SetWindowPos(w2,0) border(102,223,22,57,0) current(2)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped! timer(_TooltipTimerFn,-300)! timer(bound,-300)! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(2" . P.Told . "2) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without text1", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | font(s1,Font) text(BackgroundSEP x0 y28 w22 h1|)" . P.Row . "33 w10 h20|c) show(Hide w22 h57 x0 y0) region(w2,22,57,6) SetWindowPos(w2,0) border(102,223,22,57,0) current(2)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped! timer(_TooltipTimerFn,-300)! timer(bound,-300)! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(2" . P.Told . "2) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without show1", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | region(w2,22,57,6) SetWindowPos(w2,0) border(102,223,22,57,0) current(2)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped! timer(_TooltipTimerFn,-300)! timer(bound,-300)! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(2" . P.Told . "2) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without region1", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | SetWindowPos(w2,0) region(w2,22,57,6) border(102,223,22,57,0) current(2)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped! timer(_TooltipTimerFn,-300)! timer(bound,-300)! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(2" . P.Told . "2) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without SetWindowPos1", "1 gen 13/13 serial 21 one parked nothing | timer(bound,-1) swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"take one down without border1", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2  words 2 | current(2)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped! timer(_TooltipTimerFn,-300)! timer(bound,-300)! SetWindowPos(w2,-1)! UpdateWindow(w2)! publish(2" . P.Told . "2) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire,reveal_content,reveal_paint,reveal_total,publish,accounting,notify,announce,post_present,dispose_schedule>",
		"take one down without current2", "1 gen 13/13 serial 21 one parked nothing | drain visible(w2) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border,request_owner,owner,decision,post_present,dispose_schedule> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"take one down without still there1", "1 gen 13/13 serial 21 one parked nothing | drain visible(w2) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",post_present,dispose_schedule> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"take one down without swap1", "1 gen 13/13 serial 21 one parked nothing | drain visible(w2) free" . P.Refused . "Navigation owner refused the surface fence.> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"take one down without hide border1", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | ShowWindow(w1,0)! swapped! timer(_TooltipTimerFn,-300)! timer(bound,-300)! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(2" . P.Told . "2) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without ShowWindow1", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | swapped! timer(_TooltipTimerFn,-300)! timer(bound,-300)! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(2" . P.Told . "2) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without swapped1", "1 gen 13/13 serial 21 one parked nothing | drain visible(w1) free" . P.Refused . "Navigation owner surface commit failed.> swap(1,0)!" . P.Down . "b2)! ShowWindow(w2,0)! swapped! dismiss drain visible(w2) timer(bound,-1)",
		"take one down without SetWindowPos2", "1 gen 13/13 serial 21 one parked nothing | drain visible(w1) free" . P.Refused . "(5)> swap(1,0)! clear(0)! refine no more! timer(_TooltipTimerFn,0)! timer(bound,0)! retire(1,none)! hide border(b2)! ShowWindow(w2,0)! swapped! dismiss drain visible(w2) timer(bound,-1)",
		"take one down without UpdateWindow1", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | SetWindowPos(b2,-1)! publish(2" . P.Told . "2) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without SetWindowPos3", "1 gen 13/13 serial 21 one parked nothing | drain visible(w1) free" . P.Refused . "(5)> swap(1,0)! clear(0)! refine no more! timer(_TooltipTimerFn,0)! timer(bound,0)! retire(1,none)! hide border(b2)! ShowWindow(w2,0)! swapped! dismiss drain visible(w2) timer(bound,-1)",
		"take one down without publish1", "1 gen 13/13 serial 21 one parked nothing | drain visible(w1) free" . P.Refused . "Visible-decision publication refused the revealed surface.> swap(1,0)! clear(0)! refine no more! timer(_TooltipTimerFn,0)! timer(bound,0)! retire(1,none)! hide border(b2)! ShowWindow(w2,0)! swapped! dismiss drain visible(w2) timer(bound,-1)",
		"take one down without presented1", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without switch1", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without visible1", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without free1", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without current1 raising", "1" . P.None . " E<Visible-decision freshness check failed during destack: no current1> swap(1,0)! clear(0)! refine no more! timer(_TooltipTimerFn,0)! timer(bound,0)! retire(1,none)! hide border(b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"take one down without window1 raising", "1 gen 13/13 serial 21 one parked nothing | swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"take one down without text1 raising", "1 gen 13/13 serial 21 one parked nothing | timer(bound,-1) swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"take one down without show1 raising", "1 gen 13/13 serial 21 one parked nothing | timer(bound,-1) swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"take one down without region1 raising", "1 gen 13/13 serial 21 one parked nothing | timer(bound,-1) swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"take one down without SetWindowPos1 raising", "1 gen 13/13 serial 21 one parked nothing | timer(bound,-1) swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"take one down without border1 raising", "1 gen 13/13 serial 21 one parked nothing | timer(bound,-1) swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"take one down without current2 raising", "1 gen 13/13 serial 21 one parked nothing | drain visible(w2) free" . P.Refused . "no current2> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"take one down without still there1 raising", "1 gen 13/13 serial 21 one parked nothing | drain visible(w2) free" . P.Refused . "no still there1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"take one down without swap1 raising", "1 gen 13/13 serial 21 one parked nothing | drain visible(w2) free" . P.Refused . "no swap1> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) timer(bound,-1)",
		"take one down without hide border1 raising", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | ShowWindow(w1,0)! swapped! timer(_TooltipTimerFn,-300)! timer(bound,-300)! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(2" . P.Told . "2) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without ShowWindow1 raising", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | swapped! timer(_TooltipTimerFn,-300)! timer(bound,-300)! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(2" . P.Told . "2) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without swapped1 raising", "1 gen 13/13 serial 21 one parked nothing | drain visible(w1) free" . P.Refused . "no swapped1> swap(1,0)!" . P.Down . "b2)! ShowWindow(w2,0)! swapped! dismiss drain visible(w2) timer(bound,-1)",
		"take one down without SetWindowPos2 raising", "1 gen 13/13 serial 21 one parked nothing | drain visible(w1) free" . P.Refused . "no SetWindowPos2> swap(1,0)! clear(0)! refine no more! timer(_TooltipTimerFn,0)! timer(bound,0)! retire(1,none)! hide border(b2)! ShowWindow(w2,0)! swapped! dismiss drain visible(w2) timer(bound,-1)",
		"take one down without UpdateWindow1 raising", "1 gen 13/13 serial 21 one parked nothing | drain visible(w1) free" . P.Refused . "no UpdateWindow1> swap(1,0)! clear(0)! refine no more! timer(_TooltipTimerFn,0)! timer(bound,0)! retire(1,none)! hide border(b2)! ShowWindow(w2,0)! swapped! dismiss drain visible(w2) timer(bound,-1)",
		"take one down without SetWindowPos3 raising", "1 gen 13/13 serial 21 one parked nothing | drain visible(w1) free" . P.Refused . "no SetWindowPos3> swap(1,0)! clear(0)! refine no more! timer(_TooltipTimerFn,0)! timer(bound,0)! retire(1,none)! hide border(b2)! ShowWindow(w2,0)! swapped! dismiss drain visible(w2) timer(bound,-1)",
		"take one down without publish1 raising", "1 gen 13/13 serial 21 one parked nothing | drain visible(w1) free" . P.Refused . "no publish1> swap(1,0)! clear(0)! refine no more! timer(_TooltipTimerFn,0)! timer(bound,0)! retire(1,none)! hide border(b2)! ShowWindow(w2,0)! swapped! dismiss drain visible(w2) timer(bound,-1)",
		"take one down without presented1 raising", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | E<Visible-decision post-present callback failed: no presented1> switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without switch1 raising", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | E<Tooltip screen-reader notice failed: no switch1> drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take one down without visible1 raising", "1 gen 13/13 serial 21 one parked nothing | swap(1,0)! clear(0)! refine no more! timer(_TooltipTimerFn,0)! timer(bound,0)! retire(1,none)! hide border(b2)! ShowWindow(w2,0)! swapped! dismiss drain visible(w2) free",
		"take one down without free1 raising", "1 gen 13/13 serial 21 one parked nothing | swap(1,0)! clear(0)! refine no more! timer(_TooltipTimerFn,0)! timer(bound,0)! retire(1,none)! hide border(b2)! ShowWindow(w2,0)! swapped! dismiss drain visible(w2) timer(bound,-1)",
		"take none down", "- gen 11/11 serial 20 taking down 3 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 |",
		"take all down", "1 gen 12/12 serial 20 one parked taking down 1 rows shown 12 at 102,223 rows 1 windows w2 b2 words 1 | current(1) timer(bound,0)! timer(_TooltipTimerFn,0)!" . P.Window . ")" . P.Row . "4 w10 h20|c) show(Hide w22 h28 x0 y0) region(w2,22,28,6) SetWindowPos(w2,0) border(102,223,22,28,0) current(1)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(1" . P.Told . "1) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take the last down", "1" . P.None . " swap(1,0)! clear(0)! refine no more! timer(_TooltipTimerFn,0)! timer(bound,0)! retire(1,none)! hide border(b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"take down while paused", "0 gen 11/11 serial 20 taking down 3 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 |",
		"take down while one waits", "0 gen 11/11 serial 21 waiting taking down 3 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 | owned! refine no more! timer(bound,-1,0)!",
		"take down another bubble", "0 gen 11/11 serial 20 taking down 3 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 |",
		"take down another generation", "0 gen 11/11 serial 20 taking down 3 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 |",
		"take down of no list", "0 gen 11/11 serial 20 taking down exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 |",
		"take down of another timer", "0 gen 11/1 serial 20 taking down 3 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 |",
		"take down, a newer one made", "1 gen 13/12 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 3 | current(2) timer(bound,0)! timer(_TooltipTimerFn,0)!" . P.Window . ")" . P.Row . "4 w10 h20|a) font(s1,Font) text(BackgroundSEP x0 y28 w22 h1|)" . P.Row . "33 w10 h20|c) show(Hide w22 h57 x0 y0) region(w2,22,57,6) timer(bound,-1)",
		"take down, a newer one checked", "1 gen 12/11 serial 20 taking down 3 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 | current(2)",
		"take down without its place", "1 gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | current(2) timer(bound,0)! timer(_TooltipTimerFn,0)!" . P.Window . ")" . P.Row . "4 w10 h20|a) font(s1,Font) text(BackgroundSEP x0 y28 w22 h1|)" . P.Row . "33 w10 h20|c) show(Hide w22 h57 x0 y0) region(w2,22,57,6) where(0) SetWindowPos(w2,0) border(102,223,22,57,0) current(2)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped! timer(_TooltipTimerFn,-300)! timer(bound,-300)! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(2" . P.Told . "2) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"take down, a newer one placed", "1 gen 13/12 serial 20 shown 11 at 102,223 rows 1 windows w1 b1 words 3 | current(2) timer(bound,0)! timer(_TooltipTimerFn,0)!" . P.Window . ")" . P.Row . "4 w10 h20|a) font(s1,Font) text(BackgroundSEP x0 y28 w22 h1|)" . P.Row . "33 w10 h20|c) show(Hide w22 h57 x0 y0) region(w2,22,57,6) where(0) timer(bound,-1)",
		"take down, asked meanwhile", "1 gen 11/11 serial 21 waiting taking down 3 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 | current(2) owned! refine no more! timer(bound,-1,0)!",
		"exact time", "- gen 12/12 serial 20 one parked taking down 2 rows exact shown 12 at 102,223 rows 1 windows w2 b2 words 2 | current(2) timer(_TooltipTimerFn,0)!" . P.Window . ")" . P.Row . "4 w10 h20|a) font(s1,Font) text(BackgroundSEP x0 y28 w22 h1|)" . P.Row . "33 w10 h20|c) show(Hide w22 h57 x0 y0) region(w2,22,57,6) SetWindowPos(w2,0) border(102,223,22,57,0) current(2)! still there(0)! swap(1,1)! retire(1,0)! hide border(b1)! ShowWindow(w1,0)! swapped! timer(_TooltipTimerFn,-300)! timer(bound,-300)! SetWindowPos(w2,-1)! UpdateWindow(w2)! SetWindowPos(b2,-1)! publish(2" . P.Told . "2) switch(announcements) drain visible(w1) free slow<Tooltip.DequeuePresent,candidate,clamp,prepare,corners,border" . P.Slow . ",retire" . P.Seen,
		"exact time of another", "- gen 11/11 serial 20 taking down 3 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 |",
		"exact time while one waits", "- gen 11/11 serial 21 waiting taking down 3 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 | owned! refine no more! timer(bound,-1,0)! timer(bound,-25)!",
		"exact time while paused", "- gen 11/11 serial 20 taking down 3 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 |",
		"poll armed", " gen 10/0 serial 20 nothing | timer(_TooltipDequeuePollFn,70)"]
}

; The safety timer, and who may hide.
_SharedLife_Safety() {
	P := SharedLifePiece
	return ["safety", "-" . P.None . " swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"safety of another", "- gen 11/3 serial 20 shown 11 at 102,223" . P.Shown,
		"safety while paused", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " timer(bound,-25)",
		"safety refused", "11-25 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " swap(1,0)!",
		"safety refused, tried again", "1 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " swap(1,0)! timer(bound,-25)",
		"safety refused for another", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"safety of nothing", " gen 10/0 serial 20 nothing |",
		"hide", "1" . P.None . " swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"hide without swap1", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"hide without clear1", "1" . P.None . " refine no more! timer(_TooltipTimerFn,0)! retire(1,none)! hide border(b1)! ShowWindow(w1,0)! swapped! drain visible(w1) free",
		"hide without hide border1", "1" . P.None . " ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"hide without ShowWindow1", "1" . P.None . " swapped! dismiss drain visible(w1) free",
		"hide without swapped1", "0" . P.None . " dismiss drain visible(w1) free",
		"hide without dismiss1", "1" . P.None . " drain visible(w1) free",
		"hide without visible1", "1" . P.None . " free",
		"hide without free1", "1" . P.None,
		"hide without swap1 raising", "raised Error no swap1 |",
		"hide without clear1 raising", "1" . P.None . " timer(bound,-1)! refine no more! timer(_TooltipTimerFn,0)! retire(1,none)! hide border(b1)! ShowWindow(w1,0)! swapped! drain visible(w1) free",
		"hide without hide border1 raising", "1" . P.None . " ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"hide without ShowWindow1 raising", "1" . P.None . " swapped! dismiss drain visible(w1) free",
		"hide without swapped1 raising", "raised Error no swapped1 |",
		"hide without dismiss1 raising", "1" . P.None . " E<Visible-decision dismissal failed: no dismiss1> drain visible(w1) free",
		"hide without visible1 raising", "raised Error no visible1 |",
		"hide without free1 raising", "raised Error no free1 |",
		"hide a prediction", "01 gen 12/12 serial 21 nothing | D<KEPT: hide tag=x ignored — a prediction owns the surface.> swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! D<HIDE tag=LLM force=true (was visible=true loading=false).> dismiss drain timer(bound,-1)",
		"hide a loading by LLM", "1 gen 12/12 serial 21 nothing | swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! D<HIDE tag=LLM force=false (was visible=false loading=true).> dismiss drain timer(bound,-1)",
		"hide a prediction by LLM", "1 gen 12/12 serial 21 nothing | swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! D<HIDE tag=LLM force=false (was visible=true loading=false).> dismiss drain timer(bound,-1)",
		"hide a loading by Suspend", "1 gen 12/12 serial 21 nothing | swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! D<HIDE tag=Suspend force=false (was visible=false loading=true).> dismiss drain timer(bound,-1)",
		"hide a prediction by Suspend", "1 gen 12/12 serial 21 nothing | swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! D<HIDE tag=Suspend force=false (was visible=true loading=false).> dismiss drain timer(bound,-1)",
		"hide a loading by TimerFn", "1 gen 12/12 serial 21 nothing | swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! D<HIDE tag=TimerFn force=false (was visible=false loading=true).> dismiss drain timer(bound,-1)",
		"hide a prediction by TimerFn", "1 gen 12/12 serial 21 nothing | swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! D<HIDE tag=TimerFn force=false (was visible=true loading=false).> dismiss drain timer(bound,-1)",
		"hide a loading by Other", "1 gen 12/12 serial 21 nothing | swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! D<HIDE tag=Other force=false (was visible=false loading=true).> dismiss drain timer(bound,-1)",
		"hide a prediction by Other", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " D<KEPT: hide tag=Other ignored — a prediction owns the surface.>",
		"hide rows", "0 gen 11/11 serial 20 taking down 3 rows exact shown 11 at 102,223 rows 1 windows w1 b1 words 3 |",
		"hide rows by force", "1" . P.None . " swap(1,0)! clear(0)! refine no more! timer(_TooltipTimerFn,0)! timer(bound,0)! retire(1,none)! hide border(b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"hide this generation", "1" . P.None . " swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"hide another generation", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"hide this bubble", "1" . P.None . " swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"hide this bubble of a generation", "1" . P.None . " swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"hide this bubble of another generation", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"hide another bubble", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"hide no bubble", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"hide a bubble without a generation", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"hide this bubble while one waits", "0 gen 11/11 serial 21 waiting shown 11 at 102,223" . P.Shown . " owned! refine no more! timer(bound,-1,0)!",
		"hide this request", "1" . P.None . " swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"hide another request", "0 gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"hide any request", "1" . P.None . " swap(1,0)!" . P.Down . "b1)! ShowWindow(w1,0)! swapped! dismiss drain visible(w1) free",
		"hide this bubble from no screen", "0 gen 10/0 serial 20 nothing |",
		"hide nothing", "1 gen 11/11 serial 21 nothing | swap(0,0)!" . P.Empty,
		"seen", "110000 gen 12/11 serial 20 shown 11 at 102,223" . P.Shown,
		"seen nothing", "00 gen 10/0 serial 20 nothing |",
		"said in a hurry", "--- gen 10/0 serial 20 nothing | timer(bound,-1)! timer(bound,-1)! timer(bound,-1)! D<a> E<b> presented(1)"]
}

; What is read aloud.
_SharedLife_Aloud() {
	P := SharedLifePiece
	return ["aloud", "a/key, c/d/e/f, told gen 10/0 serial 20 nothing | switch(announcements) reader timer(closure,-1) announce(0,a\nkey, c\nd\ne\nf)",
		"aloud, off", " gen 10/0 serial 20 nothing | switch(announcements)",
		"aloud, nobody reads", " gen 10/0 serial 20 nothing | switch(announcements) reader",
		"aloud of nothing", " gen 10/0 serial 20 nothing | switch(announcements) reader switch(announcements) reader",
		"aloud twice", "a, told|, told|b, told gen 10/0 serial 20 nothing | switch(announcements) reader timer(closure,-1) announce(0,a) switch(announcements) reader announce(0,a) switch(announcements) reader timer(closure,-1) announce(0,b)",
		"aloud twice, turned off between", "a, told|, told|a, told gen 10/0 serial 20 nothing | switch(announcements) reader timer(closure,-1) announce(0,a) switch(announcements) announce(0,a) switch(announcements) reader timer(closure,-1) announce(0,a)",
		"aloud again later", "a, told gen 10/0 serial 20 nothing | switch(announcements) reader timer(closure,-1) announce(0,a) switch(announcements) reader timer(closure,-1) announce(0,a)",
		"aloud with a final one", "a/two, told gen 10/0 serial 20 nothing | switch(announcements) reader timer(closure,-1) announce(0,a\ntwo)",
		"aloud with no end", "a, told gen 10/0 serial 20 nothing | switch(announcements) reader timer(closure,-1) announce(0,a)",
		"aloud with no slots", "a, told gen 10/0 serial 20 nothing | switch(announcements) reader timer(closure,-1) announce(0,a)",
		"aloud with one awaited", "a, told gen 10/0 serial 20 nothing | switch(announcements) reader timer(closure,-1) announce(0,a)",
		"aloud with one out of reach", "a, told gen 10/0 serial 20 nothing | switch(announcements) reader timer(closure,-1) announce(0,a)",
		"aloud with one to come", "a, told gen 10/0 serial 20 nothing | switch(announcements) reader timer(closure,-1) announce(0,a)",
		"aloud with slots that are none", "a, told gen 10/0 serial 20 nothing | switch(announcements) reader timer(closure,-1) announce(0,a)",
		"aloud on the screen", "a, told gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " switch(announcements) reader timer(closure,-1) announce(w1,a)",
		"aloud on a closed window", " gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " switch(announcements) reader",
		"aloud by its own ways", "a, told gen 10/0 serial 20 nothing | timer(closure,-1) mine a",
		"aloud by its own ways, off", " gen 10/0 serial 20 nothing |"]
}

; The windows given back.
_SharedLife_Back() {
	P := SharedLifePiece
	return ["given back", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " release(w1) recycle(b1) destroy(w1) free",
		"given back without release1", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " recycle(b1) destroy(w1) free",
		"given back without recycle1", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " destroy(w1) free",
		"given back without destroy1", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " free",
		"given back without free1", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"given back without release1 raising", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " recycle(b1) destroy(w1) free",
		"given back without recycle1 raising", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " destroy(w1) free",
		"given back without destroy1 raising", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " free",
		"given back without free1 raising", "raised Error no free1 |",
		"given back without a border", "- gen 11/11 serial 20 shown 11 at 102,223 rows 0 windows  b1 words 2 | free",
		"given back nothing", "--- gen 10/0 serial 20 nothing |",
		"given back, a broken one", '- gen 10/0 serial 20 nothing | W<Deferred tooltip teardown failed for generation 0: This value of type "Object" has no property named "ContentHwnds"..> free',
		"hidden", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " hide border(b1) ShowWindow(w1,0)",
		"hidden without hide border1", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " ShowWindow(w1,0)",
		"hidden without ShowWindow1", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"hidden without hide border1 raising", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " ShowWindow(w1,0)",
		"hidden without ShowWindow1 raising", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown,
		"candidate given back", "- gen 11/11 serial 20 shown 11 at 102,223" . P.Shown . " timer(bound,-1)",
		"drawn once", "1 gen 10/0 serial 20 nothing |",
		"drawn twice", "2 gen 10/0 serial 20 nothing | I<2 render(s) presented; position cascade exits: cache=1, caret=2; snapshot=periodic.>",
		"drawn none", "- gen 10/0 serial 20 nothing | I<0 render(s) presented; position cascade exits: none; snapshot=end.>"]
}

; Places, times and small sizes.
_SharedLife_Sizes() {
	return ["places", "102,123 102,512 102,565 745,123 375,109 375,531 375,565 5,5 gen 10/0 serial 20 nothing |",
		"place of no anchor", "350.0,546 gen 10/0 serial 20 nothing |",
		"place clamped", "745,5 gen 10/0 serial 20 nothing |",
		"plans", "00none:; 10none: 7+2500; 10none: 7+1000; 10none: 7+1500; 10none: 7+4500; 113: 7+1500 7+3500; 112: 7+3500; 101:; 113: 7+1500 7+2500 gen 10/0 serial 20 nothing |",
		"bounds", "0,0,0 0,5,5 0,3,9 1,4,4 00 gen 10/0 serial 20 nothing |",
		"ends", "10000103 gen 10/0 serial 20 nothing |",
		"badges", "14,10,17 0,0,0 102030 B707070 gen 10/0 serial 20 nothing |",
		"header rows", "drawn gen 10/0 serial 20 nothing | window font(norm s1,Font) text(BackgroundtintR x0 y0 w200 h38|) font(norm ctintR s8,Font) text(Center +0x200 BackgroundCHIP x6 y13 w9 h12|G) font(norm cTEXT s10,Font) text(BackgroundTrans x25 y9 w60 h20|a) font(norm cLABEL s8,Font) text(BackgroundTrans x178 y11 w16 h16|x) font(s1,Font) text(BackgroundSEP x0 y38 w200 h1|) font(norm s1,Font) text(Backgroundtint x0 y40 w200 h30|) font(norm ctint s8,Font) text(Center +0x200 Background707070 x6 y49 w9 h12|H) font(norm cDIM strike s10,Font) text(BackgroundTrans x25 y45 w60 h20|b) font(norm cDIM s8,Font) text(BackgroundTrans x178 y45 w16 h24|y) font(s1,Font) text(BackgroundSEP x0 y70 w200 h1|)",
		"header rows without labels", "drawn gen 10/0 serial 20 nothing | window font(norm s1,Font) text(BackgroundtintR x0 y0 w200 h38|) font(norm ctintR s8,Font) text(Center +0x200 BackgroundCHIP x6 y13 w9 h12|G) font(norm cTEXT s10,Font) text(BackgroundTrans x25 y9 w60 h20|a) font(s1,Font) text(BackgroundSEP x0 y38 w200 h1|) font(norm s1,Font) text(Backgroundtint x0 y40 w200 h30|) font(norm ctint s8,Font) text(Center +0x200 Background707070 x6 y49 w9 h12|H) font(norm cDIM strike s10,Font) text(BackgroundTrans x25 y45 w60 h20|b) font(s1,Font) text(BackgroundSEP x0 y70 w200 h1|)"]
}

_SharedLife_All() {
	Expected := _SharedLife_Updates1()
	Expected.Push(_SharedLife_Updates2()*)
	Expected.Push(_SharedLife_Again()*)
	Expected.Push(_SharedLife_Rows()*)
	Expected.Push(_SharedLife_Safety()*)
	Expected.Push(_SharedLife_Aloud()*)
	Expected.Push(_SharedLife_Back()*)
	Expected.Push(_SharedLife_Sizes()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\shared_bubble_life_body.ahk"))
}
Test("shared bubble life: a bubble is updated, taken down row by row, hidden and given back (shared-bubble-life-steps)", _SharedLife_All)
