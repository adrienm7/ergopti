; tests/unit/core/ui/tooltip/test_window_steps.ahk

; ==============================================================================
; MODULE: Tooltip Windows Steps
; DESCRIPTION:
; The two windows of a tooltip shown, moved, rounded and redrawn, and its border
; drawn, over a stand-in of Windows (tooltip_windows_body.ahk): the exact calls,
; and what is given back when one of them is refused. A line is the answer, what
; stays held, then the calls after the refused one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class TipWindowPiece {
	; The bitmap leaves its context before both are deleted.
	static Freed := " SelectObject(p#3,p153):p DeleteObject(p#2):i DeleteDC(p#3):i"
	static Unselected := " DeleteObject(p#2):i DeleteDC(p#3):i"
	static Bitmap := " CreateCompatibleDC(p#1):p ReleaseDC(p0,p#1):i SelectObject(p#3,p#2):p"
	static Raised := "raised raised by "
	static NoRing := "raised FrameRgn failed for the tooltip border ring | DeleteObject(p#4):i"
	static Uncleaned := "raised Tooltip border ring region cleanup was refused region debt held #4 |"
}

; The reveal, the retreat and the hidden preparation.
_TipWindow_Shown() {
	return ["reveal", "shown | SetWindowPos(p71,p-1,i0,i0,i0,i0,u83):i <reveal_content> UpdateWindow(p71):i <reveal_paint> SetWindowPos(p72,p-1,i0,i0,i0,i0,u83):i <reveal_border>",
		"reveal refused SetWindowPos1", "OSError (5) at SetWindowPos (tooltip content reveal) |",
		"reveal refused UpdateWindow1", "shown | <reveal_paint> SetWindowPos(p72,p-1,i0,i0,i0,i0,u83):i <reveal_border>",
		"reveal refused SetWindowPos2", "OSError (5) at SetWindowPos (tooltip border reveal) |",
		"reveal raised SetWindowPos1", "Error raised by SetWindowPos1 |",
		"reveal raised UpdateWindow1", "Error raised by UpdateWindow1 |",
		"reveal raised SetWindowPos2", "Error raised by SetWindowPos2 |",
		"reveal without a border", "shown | SetWindowPos(p71,p-1,i0,i0,i0,i0,u83):i <reveal_content> UpdateWindow(p71):i <reveal_paint>",
		"reveal of a border alone", "shown | SetWindowPos(p72,p-1,i0,i0,i0,i0,u83):i <reveal_border>",
		"hide", "hidden | hide(72) ShowWindow(p71,i0) ShowWindow(p71,i0)",
		"hide refused ShowWindow1", "hidden | ShowWindow(p71,i0)",
		"hide refused ShowWindow2", "hidden |",
		"hide raised ShowWindow1", "hidden | ShowWindow(p71,i0)",
		"hide raised ShowWindow2", "hidden |",
		"prepare", "11 | show(Hide w20 h10 x0 y0) DwmSetWindowAttribute(p71,u33,p[4],u4){1} CreateRoundRectRgn(i0,i0,i21,i11,i6,i6):p SetWindowRgn(p71,p#1,i1):i",
		"prepare refused DwmSetWindowAttribute1", "11 |{1} CreateRoundRectRgn(i0,i0,i21,i11,i6,i6):p SetWindowRgn(p71,p#1,i1):i",
		"prepare refused CreateRoundRectRgn1", "1no |",
		"prepare refused SetWindowRgn1", "1no | DeleteObject(p#1):i",
		"prepare raised DwmSetWindowAttribute1", "Error raised by DwmSetWindowAttribute1 |",
		"prepare raised CreateRoundRectRgn1", "Error raised by CreateRoundRectRgn1 |",
		"prepare raised SetWindowRgn1", "Error raised by SetWindowRgn1 | DeleteObject(p#1):i",
		"prepare twice", "11 |",
		"prepare an empty one", "1no | show(Hide w0 h10 x0 y0) DwmSetWindowAttribute(p71,u33,p[4],u4){1}",
		"prepare a flat one", "1no | show(Hide w10 h0 x0 y0) DwmSetWindowAttribute(p71,u33,p[4],u4){1}",
		"prepare no row", "TypeError Tooltip row must be an object. |",
		"round no row", "none |",
		"position", "1 | show(Hide w20 h10 x0 y0) DwmSetWindowAttribute(p71,u33,p[4],u4){1} CreateRoundRectRgn(i0,i0,i21,i11,i6,i6):p SetWindowRgn(p71,p#1,i1):i SetWindowPos(p71,p0,i5,i6,i0,i0,u21):i",
		"position refused SetWindowPos1", "OSError (5) at SetWindowPos |",
		"position raised SetWindowPos1", "Error raised by SetWindowPos1 |"]
}

; A new border, step by step.
_TipWindow_Border() {
	P := TipWindowPiece
	return ["border", "border 4x3:3:64 | GetDC(p0):p CreateDIBSection(p#1,p[40],u0,p&0,p0,u0):p{40 4 -3 1 32 0 0 0 0 0 0}" . P.Bitmap . " PatBlt(p#3,i0,i0,i4,i3,u66) CreateRoundRectRgn(i0,i0,i5,i4,i3,i3):p GetStockObject(i0):p FrameRgn(p#3,p#4,p136,i1,i1):i DeleteObject(p#4):i slow<Tooltip.BorderPixelLoop,12 px> DwmSetWindowAttribute(pborder,u33,p[4],u4){1} UpdateLayeredWindow(pborder,p0,p[8],p[8],p#3,p[8],u0,p[4],u2){at 50,60 size 4,3 from 0,0 blend 1FF0000 ring 40404040..40404040}" . P.Freed,
		"border refused GetDC1", "raised GetDC failed for the tooltip border |",
		"border refused CreateDIBSection1", "none<> |{40 4 -3 1 32 0 0 0 0 0 0} CreateCompatibleDC(p#1):p ReleaseDC(p0,p#1):i DeleteDC(p#2):i",
		"border refused CreateCompatibleDC1", "none<> | ReleaseDC(p0,p#1):i DeleteObject(p#2):i",
		"border refused ReleaseDC1", "raised ReleaseDC failed for the tooltip border |" . P.Unselected . " ReleaseDC(p0,p#1):i",
		"border refused SelectObject1", "raised SelectObject refused the tooltip border bitmap |" . P.Unselected,
		"border refused PatBlt1", "raised PatBlt failed for the tooltip border |" . P.Freed,
		"border refused CreateRoundRectRgn1", "raised CreateRoundRectRgn failed for the tooltip border ring |" . P.Freed,
		"border refused GetStockObject1", P.NoRing . P.Freed,
		"border refused FrameRgn1", P.NoRing . P.Freed,
		"border refused DeleteObject1", P.Uncleaned . P.Freed,
		"border refused DwmSetWindowAttribute1", "border 4x3:3:64 |{1} UpdateLayeredWindow(pborder,p0,p[8],p[8],p#3,p[8],u0,p[4],u2){at 50,60 size 4,3 from 0,0 blend 1FF0000 ring 40404040..40404040}" . P.Freed,
		"border refused UpdateLayeredWindow1", "raised UpdateLayeredWindow failed for the tooltip border (Win32 5) |{at 50,60 size 4,3 from 0,0 blend 1FF0000 ring 40404040..40404040}" . P.Freed,
		"border refused SelectObject2", "raised Tooltip border GDI cleanup was refused debt held #2 #3 |",
		"border refused DeleteObject2", "raised Tooltip border GDI cleanup was refused debt held #2 #3 |",
		"border refused DeleteDC1", "raised Tooltip border GDI cleanup was refused debt held #3 |",
		"border raised GetDC1", P.Raised . "GetDC1 |",
		"border raised CreateDIBSection1", P.Raised . "CreateDIBSection1 | ReleaseDC(p0,p#1):i",
		"border raised CreateCompatibleDC1", P.Raised . "CreateCompatibleDC1 | DeleteObject(p#2):i ReleaseDC(p0,p#1):i",
		"border raised ReleaseDC1", P.Raised . "ReleaseDC1 |" . P.Unselected . " ReleaseDC(p0,p#1):i",
		"border raised SelectObject1", P.Raised . "SelectObject1 |" . P.Unselected,
		"border raised PatBlt1", P.Raised . "PatBlt1 |" . P.Freed,
		"border raised CreateRoundRectRgn1", P.Raised . "CreateRoundRectRgn1 |" . P.Freed,
		"border raised GetStockObject1", P.Raised . "GetStockObject1 | DeleteObject(p#4):i" . P.Freed,
		"border raised FrameRgn1", P.Raised . "FrameRgn1 | DeleteObject(p#4):i" . P.Freed,
		"border raised DeleteObject1", P.Uncleaned . P.Freed,
		"border raised DwmSetWindowAttribute1", P.Raised . "DwmSetWindowAttribute1 |" . P.Freed,
		"border raised UpdateLayeredWindow1", P.Raised . "UpdateLayeredWindow1 |" . P.Freed,
		"border raised SelectObject2", "raised Tooltip border GDI cleanup was refused debt held #2 #3 |",
		"border raised DeleteObject2", "raised Tooltip border GDI cleanup was refused debt held #2 #3 |",
		"border raised DeleteDC1", "raised Tooltip border GDI cleanup was refused debt held #3 |",
		"border of nothing", "none<> |",
		"border without height", "none<> |",
		"border of one pixel", "border 1x1:1:64 | GetDC(p0):p CreateDIBSection(p#1,p[40],u0,p&0,p0,u0):p{40 1 -1 1 32 0 0 0 0 0 0}" . P.Bitmap . " PatBlt(p#3,i0,i0,i1,i1,u66) CreateRoundRectRgn(i0,i0,i2,i2,i1,i1):p GetStockObject(i0):p FrameRgn(p#3,p#4,p136,i1,i1):i DeleteObject(p#4):i slow<Tooltip.BorderPixelLoop,1 px> DwmSetWindowAttribute(pborder,u33,p[4],u4){1} UpdateLayeredWindow(pborder,p0,p[8],p[8],p#3,p[8],u0,p[4],u2){at 50,60 size 1,1 from 0,0 blend 1FF0000 ring 40404040..40404040}" . P.Freed,
		"border while another is drawn", "none<> busy |"]
}

; The border of a visible tooltip drawn at another size.
_TipWindow_Target() {
	P := TipWindowPiece
	return ["border of a target", "target 4x3:3:64 | GetDC(p0):p CreateDIBSection(p#1,p[40],u0,p&0,p0,u0):p{40 4 -3 1 32 0 0 0 0 0 0}" . P.Bitmap . " PatBlt(p#3,i0,i0,i4,i3,u66) CreateRoundRectRgn(i0,i0,i5,i4,i3,i3):p GetStockObject(i0):p FrameRgn(p#3,p#4,p136,i1,i1):i DeleteObject(p#4):i slow<Tooltip.BorderPixelLoop,12 px> UpdateLayeredWindow(p72,p0,p[8],p[8],p#3,p[8],u0,p[4],u2){at 50,60 size 4,3 from 0,0 blend 1FF0000 ring 40404040..40404040}" . P.Freed,
		"border of a target refused GetDC1", "raised GetDC failed for the tooltip border |",
		"border of a target refused CreateDIBSection1", "raised Tooltip border repaint refused: Windows gave no bitmap for it. |{40 4 -3 1 32 0 0 0 0 0 0} CreateCompatibleDC(p#1):p ReleaseDC(p0,p#1):i DeleteDC(p#2):i",
		"border of a target refused CreateCompatibleDC1", "raised Tooltip border repaint refused: Windows gave no bitmap for it. | ReleaseDC(p0,p#1):i DeleteObject(p#2):i",
		"border of a target refused ReleaseDC1", "raised ReleaseDC failed for the tooltip border |" . P.Unselected . " ReleaseDC(p0,p#1):i",
		"border of a target refused SelectObject1", "raised SelectObject refused the tooltip border bitmap |" . P.Unselected,
		"border of a target refused PatBlt1", "raised PatBlt failed for the tooltip border |" . P.Freed,
		"border of a target refused CreateRoundRectRgn1", "raised CreateRoundRectRgn failed for the tooltip border ring |" . P.Freed,
		"border of a target refused GetStockObject1", P.NoRing . P.Freed,
		"border of a target refused FrameRgn1", P.NoRing . P.Freed,
		"border of a target refused DeleteObject1", P.Uncleaned . P.Freed,
		"border of a target refused UpdateLayeredWindow1", "raised UpdateLayeredWindow failed for the tooltip border (Win32 5) |{at 50,60 size 4,3 from 0,0 blend 1FF0000 ring 40404040..40404040}" . P.Freed,
		"border of a target refused SelectObject2", "target 4x3:3:64 debt held #2 #3 |",
		"border of a target refused DeleteObject2", "target 4x3:3:64 debt held #2 #3 |",
		"border of a target refused DeleteDC1", "target 4x3:3:64 debt held #3 |",
		"border of a target raised GetDC1", P.Raised . "GetDC1 |",
		"border of a target raised CreateDIBSection1", P.Raised . "CreateDIBSection1 | ReleaseDC(p0,p#1):i",
		"border of a target raised CreateCompatibleDC1", P.Raised . "CreateCompatibleDC1 | DeleteObject(p#2):i ReleaseDC(p0,p#1):i",
		"border of a target raised ReleaseDC1", P.Raised . "ReleaseDC1 |" . P.Unselected . " ReleaseDC(p0,p#1):i",
		"border of a target raised SelectObject1", P.Raised . "SelectObject1 |" . P.Unselected,
		"border of a target raised PatBlt1", P.Raised . "PatBlt1 |" . P.Freed,
		"border of a target raised CreateRoundRectRgn1", P.Raised . "CreateRoundRectRgn1 |" . P.Freed,
		"border of a target raised GetStockObject1", P.Raised . "GetStockObject1 | DeleteObject(p#4):i" . P.Freed,
		"border of a target raised FrameRgn1", P.Raised . "FrameRgn1 | DeleteObject(p#4):i" . P.Freed,
		"border of a target raised DeleteObject1", P.Uncleaned . P.Freed,
		"border of a target raised UpdateLayeredWindow1", P.Raised . "UpdateLayeredWindow1 |" . P.Freed,
		"border of a target raised SelectObject2", "target 4x3:3:64 debt held #2 #3 |",
		"border of a target raised DeleteObject2", "target 4x3:3:64 debt held #2 #3 |",
		"border of a target raised DeleteDC1", "target 4x3:3:64 debt held #3 |",
		"target only moved", "target 4x3:3:64 | SetWindowPos(p72,p0,i50,i60,i0,i0,u21):i",
		"target not moved", "raised (5) |",
		"target while another is drawn", "raised Tooltip border repaint refused: another border build is in progress. busy |"]
}

; A tooltip redrawn for another preview.
_TipWindow_Redrawn() {
	P := TipWindowPiece
	return ["redrawn hidden", "0 20x10:6:64 | IsWindowVisible(p71):i color(101010) text(new) place(1,2,3,4) CreateRoundRectRgn(i0,i0,i21,i11,i6,i6):p SetWindowRgn(p71,p#1,i1):i SetWindowPos(p71,p0,i5,i6,i20,i10,u20):i SetWindowPos(p72,p0,i5,i6,i0,i0,u21):i",
		"redrawn hidden refused IsWindowVisible1", "0 20x10:6:64 | color(101010) text(new) place(1,2,3,4) CreateRoundRectRgn(i0,i0,i21,i11,i6,i6):p SetWindowRgn(p71,p#1,i1):i SetWindowPos(p71,p0,i5,i6,i20,i10,u20):i SetWindowPos(p72,p0,i5,i6,i0,i0,u21):i",
		"redrawn hidden refused SetWindowRgn1", "Error Tooltip reuse could not reshape the content window. | DeleteObject(p#1):i",
		"redrawn hidden refused SetWindowPos1", "OSError (5) at SetWindowPos (tooltip in-place update) |",
		"redrawn hidden refused SetWindowPos2", "OSError (5) at SetWindowPos (tooltip border move) |",
		"redrawn hidden raised IsWindowVisible1", "Error raised by IsWindowVisible1 |",
		"redrawn hidden raised SetWindowRgn1", "Error raised by SetWindowRgn1 | DeleteObject(p#1):i",
		"redrawn hidden raised SetWindowPos1", "Error raised by SetWindowPos1 |",
		"redrawn hidden raised SetWindowPos2", "Error raised by SetWindowPos2 |",
		"redrawn smaller", "0 12x10:6:64 | IsWindowVisible(p71):i SendMessageW(p71,u11,p0,p0) text(new) place(1,2,3,4) CreateRoundRectRgn(i0,i0,i13,i11,i6,i6):p SetWindowRgn(p71,p#1,i1):i SendMessageW(p71,u11,p1,p0) SetWindowPos(p71,p0,i5,i6,i12,i10,u20):i RedrawWindow(p71,p0,p0,u0x385):i GetDC(p0):p CreateDIBSection(p#2,p[40],u0,p&0,p0,u0):p{40 12 -10 1 32 0 0 0 0 0 0} CreateCompatibleDC(p#2):p ReleaseDC(p0,p#2):i SelectObject(p#4,p#3):p PatBlt(p#4,i0,i0,i12,i10,u66) CreateRoundRectRgn(i0,i0,i13,i11,i6,i6):p GetStockObject(i0):p FrameRgn(p#4,p#5,p136,i1,i1):i DeleteObject(p#5):i slow<Tooltip.BorderPixelLoop,120 px> UpdateLayeredWindow(p72,p0,p[8],p[8],p#4,p[8],u0,p[4],u2){at 5,6 size 12,10 from 0,0 blend 1FF0000 ring 40404040..40404040} SelectObject(p#4,p153):p DeleteObject(p#3):i DeleteDC(p#4):i",
		"redrawn smaller refused CreateRoundRectRgn1", "Error Tooltip reuse could not reshape the content window. | SendMessageW(p71,u11,p1,p0)",
		"redrawn smaller refused SetWindowRgn1", "Error Tooltip reuse could not reshape the content window. | DeleteObject(p#1):i SendMessageW(p71,u11,p1,p0)",
		"redrawn smaller refused SetWindowPos1", "OSError (5) at SetWindowPos (tooltip in-place update) |",
		"redrawn smaller raised CreateRoundRectRgn1", "Error raised by CreateRoundRectRgn1 | SendMessageW(p71,u11,p1,p0)",
		"redrawn smaller raised SetWindowRgn1", "Error raised by SetWindowRgn1 | DeleteObject(p#1):i SendMessageW(p71,u11,p1,p0)",
		"redrawn smaller raised SetWindowPos1", "Error raised by SetWindowPos1 |",
		"only moved", "1 20x10:6:64 | IsWindowVisible(p71):i SetWindowPos(p71,p-1,i5,i6,i0,i0,u81):i SetWindowPos(p72,p-1,i5,i6,i0,i0,u81):i",
		"only moved refused IsWindowVisible1", "1 20x10:6:64 | SetWindowPos(p71,p-1,i5,i6,i0,i0,u81):i SetWindowPos(p72,p-1,i5,i6,i0,i0,u81):i",
		"only moved refused SetWindowPos1", "OSError (5) at SetWindowPos (tooltip caret move) |",
		"only moved refused SetWindowPos2", "OSError (5) at SetWindowPos (tooltip caret move) |",
		"only moved raised IsWindowVisible1", "Error raised by IsWindowVisible1 |",
		"only moved raised SetWindowPos1", "Error raised by SetWindowPos1 |",
		"only moved raised SetWindowPos2", "Error raised by SetWindowPos2 |",
		"redrawn with another text", "0 20x10:6:64 | IsWindowVisible(p71):i SendMessageW(p71,u11,p0,p0) text(new) place(1,2,3,4) SendMessageW(p71,u11,p1,p0) SetWindowPos(p71,p0,i5,i6,i20,i10,u21):i RedrawWindow(p71,p0,p0,u0x385):i SetWindowPos(p72,p0,i5,i6,i0,i0,u21):i",
		"redrawn with another text refused SetWindowPos1", "OSError (5) at SetWindowPos (tooltip in-place update) |",
		"redrawn with another text refused SetWindowPos2", "OSError (5) at SetWindowPos (tooltip border move) |",
		"redrawn with another text raised SetWindowPos1", "Error raised by SetWindowPos1 |",
		"redrawn with another text raised SetWindowPos2", "Error raised by SetWindowPos2 |",
		"redrawn in another colour", "0 20x10:6:64 | IsWindowVisible(p71):i SendMessageW(p71,u11,p0,p0) color(202020) place(1,2,3,4) SendMessageW(p71,u11,p1,p0) SetWindowPos(p71,p0,i5,i6,i20,i10,u21):i RedrawWindow(p71,p0,p0,u0x385):i SetWindowPos(p72,p0,i5,i6,i0,i0,u21):i",
		"redrawn lower", "0 20x8:6:64 | IsWindowVisible(p71):i SendMessageW(p71,u11,p0,p0) place(1,2,3,4) CreateRoundRectRgn(i0,i0,i21,i9,i6,i6):p SetWindowRgn(p71,p#1,i1):i SendMessageW(p71,u11,p1,p0) SetWindowPos(p71,p0,i5,i6,i20,i8,u20):i RedrawWindow(p71,p0,p0,u0x385):i GetDC(p0):p CreateDIBSection(p#2,p[40],u0,p&0,p0,u0):p{40 20 -8 1 32 0 0 0 0 0 0} CreateCompatibleDC(p#2):p ReleaseDC(p0,p#2):i SelectObject(p#4,p#3):p PatBlt(p#4,i0,i0,i20,i8,u66) CreateRoundRectRgn(i0,i0,i21,i9,i6,i6):p GetStockObject(i0):p FrameRgn(p#4,p#5,p136,i1,i1):i DeleteObject(p#5):i slow<Tooltip.BorderPixelLoop,160 px> UpdateLayeredWindow(p72,p0,p[8],p[8],p#4,p[8],u0,p[4],u2){at 5,6 size 20,8 from 0,0 blend 1FF0000 ring 40404040..40404040} SelectObject(p#4,p153):p DeleteObject(p#3):i DeleteDC(p#4):i",
		"redrawn with a border of another size", "0 20x10:6:64 | IsWindowVisible(p71):i SetWindowPos(p71,p0,i5,i6,i20,i10,u21):i GetDC(p0):p CreateDIBSection(p#1,p[40],u0,p&0,p0,u0):p{40 20 -10 1 32 0 0 0 0 0 0}" . P.Bitmap . " PatBlt(p#3,i0,i0,i20,i10,u66) CreateRoundRectRgn(i0,i0,i21,i11,i6,i6):p GetStockObject(i0):p FrameRgn(p#3,p#4,p136,i1,i1):i DeleteObject(p#4):i slow<Tooltip.BorderPixelLoop,200 px> UpdateLayeredWindow(p72,p0,p[8],p[8],p#3,p[8],u0,p[4],u2){at 5,6 size 20,10 from 0,0 blend 1FF0000 ring 40404040..40404040}" . P.Freed,
		"redrawn over other controls", "Error Tooltip reuse refused: the window has a different control set. |"]
}

; The hidden borders kept for the next tooltip.
_TipWindow_Pool() {
	return ["taken but ", "took 3 left a#1 b#2 order 2 count 2 | hide(1) hide(2) hide(3) IsWindow(p3):i SetWindowPos(p3,p0,i5,i6,i0,i0,u21):i",
		"taken but IsWindow1", "took 1 left b#2 order 1 count 1 | destroy(3) IsWindow(p1):i SetWindowPos(p1,p0,i5,i6,i0,i0,u21):i",
		"taken but SetWindowPos1", "took 1 left b#2 order 1 count 1 | destroy(3) IsWindow(p1):i SetWindowPos(p1,p0,i5,i6,i0,i0,u21):i",
		"taken but IsWindow1 IsWindow2", "none left b#2 order 1 count 1 | destroy(3) IsWindow(p1):i destroy(1)",
		"taken of another size", "none left a#1 order 1 count 1 | hide(1)",
		"taken last", "took 1 left order 0 count 0 | hide(1) IsWindow(p1):i SetWindowPos(p1,p0,i5,i6,i0,i0,u21):i",
		"nine kept", "111111111 left b#2 c#3 d#4 e#5 f#6 g#7 h#8 i#9 order 8 count 8 | hide(1) hide(2) hide(3) hide(4) hide(5) hide(6) hide(7) hide(8) hide(9) destroy(1)",
		"kept without a size", "1 left order 0 count 0 | destroy(1)",
		"nothing kept", "0 |",
		"no room", "1 left order 0 count 0 | hide(1) destroy(1)",
		"forgotten", "0000 |",
		"drawn", "12 again: 4 destroyed: 7"]
}

_TipWindow_All() {
	Expected := _TipWindow_Shown()
	Expected.Push(_TipWindow_Border()*)
	Expected.Push(_TipWindow_Target()*)
	Expected.Push(_TipWindow_Redrawn()*)
	Expected.Push(_TipWindow_Pool()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\tooltip_windows_body.ahk"))
}
Test("tooltip windows: every refused call gives back what it drew with, and says so (tooltip-window-steps)", _TipWindow_All)
