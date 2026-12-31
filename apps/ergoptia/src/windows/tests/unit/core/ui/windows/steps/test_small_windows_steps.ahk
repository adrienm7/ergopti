; tests/unit/core/ui/windows/steps/test_small_windows_steps.ahk

; ==============================================================================
; MODULE: Small Windows
; DESCRIPTION:
; A picture window, a notice, a choice, the next window and a font, each call of
; Windows refused or raising in turn (small_windows_body.ahk). A line is what is
; given, then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class _SWSPiece {
	static Held := "GetClientRect(Ptr,w,Ptr,<0x16>,Int) GetDC(Ptr,0,Ptr) CreateCompatibleDC(Ptr,screen,Ptr) "
	static Bitmap := "CreateDIBSection(Ptr,screen,Ptr,<40 0x3 5 0x3 249 255 255 255 1 0x1 32 0x25>,UInt,0,Ptr*,&,Ptr,0,UInt,0,Ptr) SelectObject(Ptr,memory,Ptr,picture,Ptr) "
	static Drawn := "draw(memory,5,7) GetWindowRect(Ptr,w,Ptr,<0x16>,Int) UpdateLayeredWindow(Ptr,w,Ptr,0,Ptr,<30 0x3 40 0x3>,Ptr,<5 0x3 7 0x3>,Ptr,memory,Ptr,<0x8>,UInt,0,Ptr,<0x2 255 1 >,UInt,2,Int) "
	static LetGo := "SelectObject(Ptr,memory,Ptr,old,Ptr) "
	static Gone := "DeleteObject(Ptr,picture,Int) DeleteDC(Ptr,memory,Int) ReleaseDC(Ptr,0,Ptr,screen,Int)"
	; The radius and the margin of the style are layout units, scaled to the screen of this PC.
	static Margin := Round(5 * A_ScreenDPI / 96)
	static Region := Format("region(0-0 w300 h61 R{1}-{1}) ", Round(8 * A_ScreenDPI / 96))
	static Placed := Format("room 2 show(x1149 y{1} NoActivate) reader", 102 + this.Margin)
	static Made := "new(+AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound,) BackColor=BG MarginX=6 MarginY=4 style(norm cTEXT s10,Font) add(Text,BackgroundTrans,hello) show(Hide AutoSize NoActivate) place(mine) " . this.Region
	static Main := this.Placed . " timer(-1)"
	static First := Format("room 1 show(x249 y{1} NoActivate) reader timer(-1)", 2 + this.Margin)
	static Two := "text(w440,Text) button(Default w210,Yes) on Click of Yes button(x+20 w210,No) on Click of No on Close on Escape show present"
	static Popup := ",Str,Static,Str,,UInt,2147483648,Int,"
	static Round := "DwmSetWindowAttribute(Ptr,w,UInt,33,Ptr,<1 0x3>,UInt,4)"
	static Asked := "EnumFontFamiliesExW(families) asked(<0x23 1 0x4 87 0x1 97 0x1 110 0x1 116 0x1 101 0x1 100 0x53>,0,0) "
	static Kept := "GetObjectW(Ptr,stock,Int,92,Ptr,<0x23 1 0x4 87 0x1 97 0x1 110 0x1 116 0x1 101 0x1 100 0x53>,Int)"
	static Letters := "97 0x1 98 0x1 99 0x1 100 0x1 101 0x1 102 0x1 103 0x1 104 0x1 105 0x1 106 0x1 107 0x1 108 0x1 109 0x1 110 0x1 111 0x1 112 0x1 113 0x1 114 0x1 115 0x1 116 0x1 117 0x1 118 0x1 119 0x1 120 0x1 121 0x1 122 0x1 48 0x1 49 0x1 50 0x1 51 0x1 52 0x3>"
	static Free := "free address ReleaseDC(Ptr,0,Ptr,screen,Int)"
	static Default := " GetStockObject(Int,17,Ptr) "
}

; The window of a picture, and what it owes.
__SWS_Pictures() {
	P := _SWSPiece
	return ["picture window", "w | CreateWindowEx(UInt,524456" . P.Popup . "0,Int,0,Int,64,Int,64,Ptr,0,Ptr,0,Ptr,0,Ptr,0,Ptr) " . P.Round,
		"picture window without CreateWindowEx1", "0 |",
		"picture window without DwmSetWindowAttribute1", "w |",
		"picture window without CreateWindowEx1 raising", "0 |",
		"picture window without DwmSetWindowAttribute1 raising", "w |",
		"picture window placed", "w | CreateWindowEx(UInt,524456" . P.Popup . "1,Int,2,Int,3,Int,4,Ptr,0,Ptr,0,Ptr,0,Ptr,0,Ptr) " . P.Round,
		"picture window to click", "w | CreateWindowEx(UInt,524424" . P.Popup . "0,Int,0,Int,64,Int,64,Ptr,0,Ptr,0,Ptr,0,Ptr,0,Ptr) " . P.Round,
		"picture window below", "w | CreateWindowEx(UInt,524448" . P.Popup . "0,Int,0,Int,64,Int,64,Ptr,0,Ptr,0,Ptr,0,Ptr,0,Ptr) " . P.Round,
		"destroy", "- | DestroyWindow(Ptr,w)",
		"destroy without DestroyWindow1", "- |",
		"destroy without DestroyWindow1 raising", "- |",
		"destroy nothing", "- |",
		"hide", "- | ShowWindow(Ptr,w,Int,0)",
		"hide without ShowWindow1", "- |",
		"hide without ShowWindow1 raising", "- |",
		"hide nothing", "- |",
		"show", "- | ShowWindow(Ptr,w,Int,4)",
		"show without ShowWindow1", "- |",
		"show without ShowWindow1 raising", "- |",
		"show nothing", "- |",
		"picture", "1 | " . P.Held . P.Bitmap . P.Drawn . P.LetGo . P.Gone,
		"picture without GetClientRect1", "0 |",
		"picture without GetDC1", "0 |",
		"picture without CreateCompatibleDC1", "0 | ReleaseDC(Ptr,0,Ptr,screen,Int)",
		"picture without CreateDIBSection1", "0 | DeleteDC(Ptr,memory,Int) ReleaseDC(Ptr,0,Ptr,screen,Int)",
		"picture without SelectObject1", "0 | " . P.Gone,
		"picture without GetWindowRect1", "0 | " . P.LetGo . P.Gone,
		"picture without UpdateLayeredWindow1", "0 | " . P.LetGo . P.Gone,
		"picture without SelectObject2", "0 owes 1 |",
		"picture without DeleteObject1", "0 owes 1 |",
		"picture without DeleteDC1", "0 owes 1 |",
		"picture without ReleaseDC1", "0 owes 1 |",
		"picture without GetClientRect1 raising", "raised Error no GetClientRect1 |",
		"picture without GetDC1 raising", "raised Error no GetDC1 |",
		"picture without CreateCompatibleDC1 raising", "raised Error no CreateCompatibleDC1 | ReleaseDC(Ptr,0,Ptr,screen,Int)",
		"picture without CreateDIBSection1 raising", "raised Error no CreateDIBSection1 | DeleteDC(Ptr,memory,Int) ReleaseDC(Ptr,0,Ptr,screen,Int)",
		"picture without SelectObject1 raising", "raised Error no SelectObject1 | " . P.Gone,
		"picture without GetWindowRect1 raising", "raised Error no GetWindowRect1 | " . P.LetGo . P.Gone,
		"picture without UpdateLayeredWindow1 raising", "raised Error no UpdateLayeredWindow1 | " . P.LetGo . P.Gone,
		"picture without SelectObject2 raising", "0 owes 1 |",
		"picture without DeleteObject1 raising", "0 owes 1 |",
		"picture without DeleteDC1 raising", "0 owes 1 |",
		"picture without ReleaseDC1 raising", "0 owes 1 |",
		"picture nobody draws", "0 |",
		"picture of nothing", "0 |",
		"picture that fails", "raised IndexError Invalid index. at Array.Prototype.__Item.Get [2] | " . P.Held . P.Bitmap . P.LetGo . P.Gone,
		"picture without width", "0 | GetClientRect(Ptr,w,Ptr,<0x16>,Int)",
		"picture without height", "0 | GetClientRect(Ptr,w,Ptr,<0x16>,Int)",
		"picture of one point", "1 | " . P.Held . "CreateDIBSection(Ptr,screen,Ptr,<40 0x3 1 0x3 255 255 255 255 1 0x1 32 0x25>,UInt,0,Ptr*,&,Ptr,0,UInt,0,Ptr) SelectObject(Ptr,memory,Ptr,picture,Ptr) draw(memory,1,1) GetWindowRect(Ptr,w,Ptr,<0x16>,Int) UpdateLayeredWindow(Ptr,w,Ptr,0,Ptr,<30 0x3 40 0x3>,Ptr,<1 0x3 1 0x3>,Ptr,memory,Ptr,<0x8>,UInt,0,Ptr,<0x2 255 1 >,UInt,2,Int) " . P.LetGo . P.Gone,
		"picture never held", "0 | " . P.Held . P.Bitmap . P.Gone,
		"picture never let go", "0 owes 1 | " . P.Held . P.Bitmap . P.Drawn . "SelectObject(Ptr,memory,Ptr,old,Ptr)",
		"picture after debts", "1 | DeleteDC(Ptr,m1,Int) DeleteDC(Ptr,m2,Int) " . P.Held . P.Bitmap . P.Drawn . P.LetGo . P.Gone,
		"picture after a debt that stays", "0 owes 1 | DeleteDC(Ptr,m1,Int) DeleteDC(Ptr,m2,Int)",
		"release nothing", "1 |",
		"release an empty receipt", "1 |"]
}

; A notice.
__SWS_Notices() {
	P := _SWSPiece
	return ["notice", "1 hello | " . P.Made . P.Main,
		"notice without new1", "1 hello | BackColor=BG MarginX=6 MarginY=4 style(norm cTEXT s10,Font) add(Text,BackgroundTrans,hello) show(Hide AutoSize NoActivate) place(mine) " . P.Region . P.Main,
		"notice without style1", "1 hello | add(Text,BackgroundTrans,hello) show(Hide AutoSize NoActivate) place(mine) " . P.Region . P.Main,
		"notice without add1", "1 hello | show(Hide AutoSize NoActivate) place(mine) " . P.Region . P.Main,
		"notice without show1", "1 hello | place(mine) " . P.Region . P.Main,
		"notice without place1", "raised UnsetError This local variable has not been assigned a value. at  [W] | destroy",
		"notice without region1", "1 hello | " . P.Main,
		"notice without show2", "1 hello | reader timer(-1)",
		"notice without reader1", "1 hello |",
		"notice without timer1", "1 hello |",
		"notice without new1 raising", "raised Error no new1 |",
		"notice without style1 raising", "raised Error no style1 | destroy",
		"notice without add1 raising", "raised Error no add1 | destroy",
		"notice without show1 raising", "raised Error no show1 | destroy",
		"notice without place1 raising", "raised Error no place1 | destroy",
		"notice without region1 raising", "raised Error no region1 | destroy",
		"notice without show2 raising", "raised Error no show2 | destroy",
		"notice without reader1 raising", "raised Error no reader1 |",
		"notice without timer1 raising", "raised Error no timer1 |",
		"notice of nothing", "raised ValueError A notice banner needs a line to show. |",
		"notice twice", "hello | " . P.Made . P.Main,
		"notice changed", "other | " . P.Made . P.Main . " destroy new(+AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound,) BackColor=BG MarginX=6 MarginY=4 style(norm cTEXT s10,Font) add(Text,BackgroundTrans,other) show(Hide AutoSize NoActivate) place(mine) " . P.Region . P.Main,
		"notice closed", "0 | " . P.Made . P.Main . " destroy",
		"notice closed twice", "0 | " . P.Made . P.Main . " destroy",
		"notice that stays", "raised Error no | " . P.Made . P.Main . " destroy",
		"notice told", "told | " . P.Made . P.Main . " announce(g,hello)",
		"notice without a reader", "1 hello | " . P.Made . P.Placed,
		"notice nobody made", "0 |",
		"notice for a window gone", "1 hello | " . P.Made . P.Main,
		"notice near above the next screen", "1 hello | " . P.Made . "place(ahk_id 5) " . P.Main,
		"notice near below", "1 hello | " . P.Made . "place(ahk_id 5) " . P.Main,
		"notice near past the end", "1 hello | " . P.Made . "place(ahk_id 5) " . P.Main,
		"notice near the bottom", "1 hello | " . P.Made . "place(ahk_id 5) " . P.First,
		"notice near the corner", "1 hello | " . P.Made . "place(ahk_id 5) " . P.First,
		"notice near the edge", "1 hello | " . P.Made . "place(ahk_id 5) " . P.First,
		"notice near the end of the next screen", "1 hello | " . P.Made . "place(ahk_id 5) " . P.Main,
		"notice near the first screen", "1 hello | " . P.Made . "place(ahk_id 5) " . P.First,
		"notice near the next screen", "1 hello | " . P.Made . "place(ahk_id 5) " . P.Main,
		"notice in the middle", "200,7 |",
		"notice too wide", "10,7 |",
		"notice too high", "200,3 |",
		"notice higher than the screen", "200,30 |",
		"notice as high as it may", "200,7 |"]
}

; A choice.
__SWS_Choices() {
	P := _SWSPiece
	return ["choice", "asked | new(-MinimizeBox,[Title]) font(s10) " . P.Two,
		"choice without new1", "asked | font(s10) " . P.Two,
		"choice without font1", "asked | " . P.Two,
		"choice without text1", "asked | button(Default w210,Yes) on Click of Yes button(x+20 w210,No) on Click of No on Close on Escape show present",
		"choice without button1", "asked | on Click of Yes button(x+20 w210,No) on Click of No on Close on Escape show present",
		"choice without button2", "asked | on Click of No on Close on Escape show present",
		"choice without show1", "asked | present",
		"choice without present1", "asked |",
		"choice without new1 raising", "raised Error no new1 |",
		"choice without font1 raising", "raised Error no font1 |",
		"choice without text1 raising", "raised Error no text1 |",
		"choice without button1 raising", "raised Error no button1 |",
		"choice without button2 raising", "raised Error no button2 |",
		"choice without show1 raising", "raised Error no show1 |",
		"choice without present1 raising", "raised Error no present1 |",
		"choice among", "Window | new(-MinimizeBox,[Title]) font(s10) text(w560,Text) button(Default,a) on Click of a button(x+20,b) on Click of b button(x+20,c) on Click of c on Close on Escape show present",
		"choice among one", "raised ValueError A choice question needs at least two button labels. |",
		"choice among none", "raised ValueError A choice question needs at least two button labels. |",
		"choice owned", "asked | new(-MinimizeBox +OwnerREAL,[Title]) font(s10) " . P.Two,
		"choice owned by nothing", "asked | new(-MinimizeBox,[Title]) font(s10) " . P.Two,
		"choice, Yes", "pressed | new(-MinimizeBox,[Title]) font(s10) " . P.Two . " destroy chosen(Yes)",
		"choice, Yes twice", "pressed | new(-MinimizeBox,[Title]) font(s10) " . P.Two . " destroy chosen(Yes)",
		"choice, No", "pressed | new(-MinimizeBox,[Title]) font(s10) " . P.Two . " destroy chosen(No)",
		"choice, No twice", "pressed | new(-MinimizeBox,[Title]) font(s10) " . P.Two . " destroy chosen(No)",
		"choice, Close", "pressed | new(-MinimizeBox,[Title]) font(s10) " . P.Two . " destroy chosen",
		"choice, Close twice", "pressed | new(-MinimizeBox,[Title]) font(s10) " . P.Two . " destroy chosen",
		"choice, Escape", "pressed | new(-MinimizeBox,[Title]) font(s10) " . P.Two . " destroy chosen",
		"choice, Escape twice", "pressed | new(-MinimizeBox,[Title]) font(s10) " . P.Two . " destroy chosen"]
}

; The next window.
__SWS_Next() {
	return ["next window", "- | place(2) title(2) class(2) class(2) place(3) title(3) class(3) class(3) activate(2)",
		"next window without place1", "- | D<AltTabAll: skipped ahk_id 2: This local variable has not been assigned a value..> place(3) title(3) class(3) class(3) activate(3)",
		"next window without title1", "- | class(2) class(2) place(3) title(3) class(3) class(3) activate(2)",
		"next window without class1", "- | class(2) place(3) title(3) class(3) class(3) activate(2)",
		"next window without class2", "- | place(3) title(3) class(3) class(3) activate(2)",
		"next window without place2", "- | title(3) class(3) class(3) activate(2)",
		"next window without title2", "- | class(3) class(3) activate(2)",
		"next window without class3", "- | class(3) activate(2)",
		"next window without class4", "- | activate(2)",
		"next window without activate1", "- |",
		"next window without place1 raising", "- | D<AltTabAll: skipped ahk_id 2: no place1.> place(3) title(3) class(3) class(3) activate(3)",
		"next window without title1 raising", "- | D<AltTabAll: skipped ahk_id 2: no title1.> place(3) title(3) class(3) class(3) activate(3)",
		"next window without class1 raising", "- | D<AltTabAll: skipped ahk_id 2: no class1.> place(3) title(3) class(3) class(3) activate(3)",
		"next window without class2 raising", "- | D<AltTabAll: skipped ahk_id 2: no class2.> place(3) title(3) class(3) class(3) activate(3)",
		"next window without place2 raising", "- | D<AltTabAll: skipped ahk_id 3: no place2.> activate(2)",
		"next window without title2 raising", "- | D<AltTabAll: skipped ahk_id 3: no title2.> activate(2)",
		"next window without class3 raising", "- | D<AltTabAll: skipped ahk_id 3: no class3.> activate(2)",
		"next window without class4 raising", "- | D<AltTabAll: skipped ahk_id 3: no class4.> activate(2)",
		"next window without activate1 raising", "- | D<AltTabAll: activation target ahk_id 2 vanished: no activate1.> activate(3)",
		"next window, front alone", "0 |",
		"next window, one", "1 | place(2) title(2) class(2) class(2) activate(2)",
		"next window, none", "0 |",
		"next window, a copy", "- | place(2) title(2) class(2)",
		"next window after a copy", "- | place(2) title(2) class(2) place(3) title(3) class(3) class(3) activate(3)",
		"next window, dragged", "- | place(2) title(2)",
		"next window after dragged", "- | place(2) title(2) place(3) title(3) class(3) class(3) activate(3)",
		"next window, the desk", "- | place(2) title(2) class(2) class(2)",
		"next window after the desk", "- | place(2) title(2) class(2) class(2) place(3) title(3) class(3) class(3) activate(3)",
		"next window, the taskbar", "- | place(2) title(2) class(2) class(2)",
		"next window after the taskbar", "- | place(2) title(2) class(2) class(2) place(3) title(3) class(3) class(3) activate(3)",
		"next window, the wallpaper", "- | place(2) title(2) class(2) class(2)",
		"next window after the wallpaper", "- | place(2) title(2) class(2) class(2) place(3) title(3) class(3) class(3) activate(3)",
		"next window, too low", "- | place(2)",
		"next window after too low", "- | place(2) place(3) title(3) class(3) class(3) activate(3)",
		"next window, too narrow", "- | place(2)",
		"next window after too narrow", "- | place(2) place(3) title(3) class(3) class(3) activate(3)",
		"next window, untitled", "- | place(2) title(2)",
		"next window after untitled", "- | place(2) title(2) place(3) title(3) class(3) class(3) activate(3)",
		"next window here", "- | mouse in Screen place(1) place(2) title(2) class(2) class(2) activate(2)",
		"next window here without place1", "- | D<AltTabMonitor: skipped ahk_id 1: This local variable has not been assigned a value..> place(2) title(2) class(2) class(2) activate(2)",
		"next window here without place2", "- |",
		"next window here without title1", "- | class(2) class(2) activate(2)",
		"next window here without class1", "- | class(2) activate(2)",
		"next window here without class2", "- | activate(2)",
		"next window here without activate1", "- |",
		"next window here without place1 raising", "- | D<AltTabMonitor: skipped ahk_id 1: no place1.> place(2) title(2) class(2) class(2) activate(2)",
		"next window here without place2 raising", "- | D<AltTabMonitor: skipped ahk_id 2: no place2.>",
		"next window here without title1 raising", "- | D<AltTabMonitor: skipped ahk_id 2: no title1.>",
		"next window here without class1 raising", "- | D<AltTabMonitor: skipped ahk_id 2: no class1.>",
		"next window here without class2 raising", "- | D<AltTabMonitor: skipped ahk_id 2: no class2.>",
		"next window here without activate1 raising", "- | D<AltTabMonitor: activation target ahk_id 2 vanished: no activate1.>",
		"next window there", "- | mouse in Screen place(1) place(2) title(2) class(2) class(2) place(3) activate(2)",
		"next window nowhere", "- | mouse in Screen D<AltTabMonitor: the cursor is on no monitor — nothing to cycle.>",
		"next window at the edge", "- | mouse in Screen place(1) title(1) class(1) class(1) place(2) title(2) class(2) class(2) activate(1)",
		"next window in the corner", "- | mouse in Screen place(1) title(1) class(1) class(1) place(2) place(3) title(3) class(3) class(3) activate(1)",
		"screen of above", "0 |",
		"screen of below", "0 |",
		"screen of left", "0 |",
		"screen of past the edge", "0 |",
		"screen of past the end", "0 |",
		"screen of the corner", "1 |",
		"screen of the edge", "1 |",
		"screen of the end", "2 |",
		"screen of the next one", "2 |"]
}

; A font looked up.
__SWS_Fonts() {
	P := _SWSPiece
	return ["font", "Stock | GetDC(Ptr,0,Ptr) callback(F,4) " . P.Asked . P.Free . P.Default . P.Kept,
		"font without GetDC1", "Wanted |",
		"font without callback1", "Stock | " . P.Asked . "free 0 ReleaseDC(Ptr,0,Ptr,screen,Int)" . P.Default . P.Kept,
		"font without EnumFontFamiliesExW1", "Stock | asked(<0x23 1 0x4 87 0x1 97 0x1 110 0x1 116 0x1 101 0x1 100 0x53>,0,0) " . P.Free . P.Default . P.Kept,
		"font without ReleaseDC1", "Stock |" . P.Default . P.Kept,
		"font without GetStockObject1", "Stock | GetObjectW(Ptr,0,Int,92,Ptr,<0x23 1 0x4 87 0x1 97 0x1 110 0x1 116 0x1 101 0x1 100 0x53>,Int)",
		"font without GetObjectW1", "Wanted |",
		"font without GetDC1 raising", "raised Error no GetDC1 |",
		"font without callback1 raising", "raised Error no callback1 |",
		"font without EnumFontFamiliesExW1 raising", "raised Error no EnumFontFamiliesExW1 | " . P.Free,
		"font without ReleaseDC1 raising", "raised Error no ReleaseDC1 |",
		"font without GetStockObject1 raising", "raised Error no GetStockObject1 |",
		"font without GetObjectW1 raising", "raised Error no GetObjectW1 |",
		"font there", "Wanted | GetDC(Ptr,0,Ptr) callback(F,4) " . P.Asked . "family 0 " . P.Free,
		"font there without GetDC1", "Wanted |",
		"font there without callback1", "Wanted | " . P.Asked . "family 0 free 0 ReleaseDC(Ptr,0,Ptr,screen,Int)",
		"font there without EnumFontFamiliesExW1", "Wanted | asked(<0x23 1 0x4 87 0x1 97 0x1 110 0x1 116 0x1 101 0x1 100 0x53>,0,0) family 0 " . P.Free,
		"font there without ReleaseDC1", "Wanted |",
		"font there without GetDC1 raising", "raised Error no GetDC1 |",
		"font there without callback1 raising", "raised Error no callback1 |",
		"font there without EnumFontFamiliesExW1 raising", "raised Error no EnumFontFamiliesExW1 | " . P.Free,
		"font there without ReleaseDC1 raising", "raised Error no ReleaseDC1 |",
		"font with a long name", "Stock | GetDC(Ptr,0,Ptr) callback(F,4) EnumFontFamiliesExW(families) asked(<0x23 1 0x4 " . P.Letters . ",0,0) " . P.Free . P.Default . "GetObjectW(Ptr,stock,Int,92,Ptr,<0x23 1 0x4 " . P.Letters . ",Int)",
		"font of 31 letters", "Stock | GetDC(Ptr,0,Ptr) callback(F,4) EnumFontFamiliesExW(families) asked(<0x23 1 0x4 " . P.Letters . ",0,0) " . P.Free . P.Default . "GetObjectW(Ptr,stock,Int,92,Ptr,<0x23 1 0x4 " . P.Letters . ",Int)",
		"font read badly", "Wanted | GetDC(Ptr,0,Ptr) callback(F,4) " . P.Asked . P.Free . P.Default . P.Kept,
		"font by a long name", "abcdefghijklmnopqrstuvwxyz01234 | GetDC(Ptr,0,Ptr) callback(F,4) " . P.Asked . P.Free . P.Default . P.Kept]
}

__SWS_All() {
	Expected := __SWS_Pictures()
	Expected.Push(__SWS_Notices()*)
	Expected.Push(__SWS_Choices()*)
	Expected.Push(__SWS_Next()*)
	Expected.Push(__SWS_Fonts()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\small_windows_body.ahk"))
}
Test("small windows: whatever Windows refuses, nothing made is left behind and one answer is given (small-windows)", __SWS_All)
