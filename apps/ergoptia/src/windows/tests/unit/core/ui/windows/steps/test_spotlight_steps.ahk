; tests/unit/core/ui/windows/test_spotlight_steps.ahk

; ==============================================================================
; MODULE: Spotlight Of The Pointer
; DESCRIPTION:
; The light put on, followed and put out, each call refused or raising in turn
; (spotlight_body.ahk). A line is what is given, the state of the light, what is
; still owed, then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class _SPSPiece {
	static Library := "timer(_SpotlightTick,0)! LoadLibraryW(Str,gdiplus.dll,Ptr) GdiplusStartup(Ptr*,&,Ptr,<24 1 0 0>,Ptr,0.0) "
	static Reopened := "LoadLibraryW(Str,gdiplus.dll,Ptr) GdiplusStartup(Ptr*,&,Ptr,<24 1 0 0>,Ptr,0.0) "
	static Circle := "bitmap(w1) GdipCreateFromHDC(Ptr,dc,Ptr*,&) GdipSetSmoothingMode(Ptr,h2,Int,4.0) GdipSetCompositingMode(Ptr,h2,Int,0.0) GdipSetCompositingQuality(Ptr,h2,Int,0.0) GdipCreateSolidFill(UInt,1728043520.0,Ptr*,&) GdipFillEllipse(Ptr,h2,Ptr,h3,Float,12.0,Float,12.0,Float,120.0,Float,120.0) GdipCreatePen1(UInt,3875527168.0,Float,6.0,Int,2.0,Ptr*,&) GdipDrawEllipse(Ptr,h2,Ptr,h4,Float,15.0,Float,15.0,Float,114.0,Float,114.0) GdipDeletePen(Ptr,h4)! GdipDeleteBrush(Ptr,h3)! GdipDeleteGraphics(Ptr,h2)"
	static Cross := "bitmap(w2) GdipCreateFromHDC(Ptr,dc,Ptr*,&) GdipSetSmoothingMode(Ptr,h5,Int,4.0) GdipSetCompositingMode(Ptr,h5,Int,0.0) GdipSetCompositingQuality(Ptr,h5,Int,0.0) GdipCreateSolidFill(UInt,1726355981.0,Ptr*,&) GdipFillRectangle(Ptr,h5,Ptr,h6,Float,12.0,Float,65.0,Float,120.0,Float,14.0) GdipFillRectangle(Ptr,h5,Ptr,h6,Float,65.0,Float,12.0,Float,14.0,Float,120.0) GdipCreatePen1(UInt,3873839629.0,Float,6.0,Int,2.0,Ptr*,&) GdipDrawRectangle(Ptr,h5,Ptr,h7,Float,15.0,Float,68.0,Float,114.0,Float,8.0) GdipDrawRectangle(Ptr,h5,Ptr,h7,Float,68.0,Float,15.0,Float,8.0,Float,114.0) GdipDeletePen(Ptr,h7)! GdipDeleteBrush(Ptr,h6)! GdipDeleteGraphics(Ptr,h5)"
	static CircleAgain := "bitmap(w3) GdipCreateFromHDC(Ptr,dc,Ptr*,&) GdipSetSmoothingMode(Ptr,h9,Int,4.0) GdipSetCompositingMode(Ptr,h9,Int,0.0) GdipSetCompositingQuality(Ptr,h9,Int,0.0) GdipCreateSolidFill(UInt,1728043520.0,Ptr*,&) GdipFillEllipse(Ptr,h9,Ptr,h10,Float,12.0,Float,12.0,Float,120.0,Float,120.0) GdipCreatePen1(UInt,3875527168.0,Float,6.0,Int,2.0,Ptr*,&) GdipDrawEllipse(Ptr,h9,Ptr,h11,Float,15.0,Float,15.0,Float,114.0,Float,114.0) GdipDeletePen(Ptr,h11)! GdipDeleteBrush(Ptr,h10)! GdipDeleteGraphics(Ptr,h9)"
	static CrossAgain := "bitmap(w4) GdipCreateFromHDC(Ptr,dc,Ptr*,&) GdipSetSmoothingMode(Ptr,h12,Int,4.0) GdipSetCompositingMode(Ptr,h12,Int,0.0) GdipSetCompositingQuality(Ptr,h12,Int,0.0) GdipCreateSolidFill(UInt,1726355981.0,Ptr*,&) GdipFillRectangle(Ptr,h12,Ptr,h13,Float,12.0,Float,65.0,Float,120.0,Float,14.0) GdipFillRectangle(Ptr,h12,Ptr,h13,Float,65.0,Float,12.0,Float,14.0,Float,120.0) GdipCreatePen1(UInt,3873839629.0,Float,6.0,Int,2.0,Ptr*,&) GdipDrawRectangle(Ptr,h12,Ptr,h14,Float,15.0,Float,68.0,Float,114.0,Float,8.0) GdipDrawRectangle(Ptr,h12,Ptr,h14,Float,68.0,Float,15.0,Float,8.0,Float,114.0) GdipDeletePen(Ptr,h14)! GdipDeleteBrush(Ptr,h13)! GdipDeleteGraphics(Ptr,h12)"
	static ThirdCross := "bitmap(w3) GdipCreateFromHDC(Ptr,dc,Ptr*,&) GdipSetSmoothingMode(Ptr,h8,Int,4.0) GdipSetCompositingMode(Ptr,h8,Int,0.0) GdipSetCompositingQuality(Ptr,h8,Int,0.0) GdipCreateSolidFill(UInt,1726355981.0,Ptr*,&) GdipFillRectangle(Ptr,h8,Ptr,h9,Float,12.0,Float,65.0,Float,120.0,Float,14.0) GdipFillRectangle(Ptr,h8,Ptr,h9,Float,65.0,Float,12.0,Float,14.0,Float,120.0) GdipCreatePen1(UInt,3873839629.0,Float,6.0,Int,2.0,Ptr*,&) GdipDrawRectangle(Ptr,h8,Ptr,h10,Float,15.0,Float,68.0,Float,114.0,Float,8.0) GdipDrawRectangle(Ptr,h8,Ptr,h10,Float,68.0,Float,15.0,Float,8.0,Float,114.0) GdipDeletePen(Ptr,h10)! GdipDeleteBrush(Ptr,h9)! GdipDeleteGraphics(Ptr,h8)"
	static CircleDrawn := "GdipSetSmoothingMode(Ptr,h2,Int,4.0) GdipSetCompositingMode(Ptr,h2,Int,0.0) GdipSetCompositingQuality(Ptr,h2,Int,0.0) GdipCreateSolidFill(UInt,1728043520.0,Ptr*,&) GdipFillEllipse(Ptr,h2,Ptr,h3,Float,12.0,Float,12.0,Float,120.0,Float,120.0) GdipCreatePen1(UInt,3875527168.0,Float,6.0,Int,2.0,Ptr*,&) GdipDrawEllipse(Ptr,h2,Ptr,h4,Float,15.0,Float,15.0,Float,114.0,Float,114.0) GdipDeletePen(Ptr,h4)! GdipDeleteBrush(Ptr,h3)! GdipDeleteGraphics(Ptr,h2)"
	static CrossDrawn := "GdipSetSmoothingMode(Ptr,h5,Int,4.0) GdipSetCompositingMode(Ptr,h5,Int,0.0) GdipSetCompositingQuality(Ptr,h5,Int,0.0) GdipCreateSolidFill(UInt,1726355981.0,Ptr*,&) GdipFillRectangle(Ptr,h5,Ptr,h6,Float,12.0,Float,65.0,Float,120.0,Float,14.0) GdipFillRectangle(Ptr,h5,Ptr,h6,Float,65.0,Float,12.0,Float,14.0,Float,120.0) GdipCreatePen1(UInt,3873839629.0,Float,6.0,Int,2.0,Ptr*,&) GdipDrawRectangle(Ptr,h5,Ptr,h7,Float,15.0,Float,68.0,Float,114.0,Float,8.0) GdipDrawRectangle(Ptr,h5,Ptr,h7,Float,68.0,Float,15.0,Float,8.0,Float,114.0) GdipDeletePen(Ptr,h7)! GdipDeleteBrush(Ptr,h6)! GdipDeleteGraphics(Ptr,h5)"
	static Closed := "GdiplusShutdown(Ptr,h1) FreeLibrary(Ptr,module,Int)"
	static Ended := "destroy(w1) IsWindow(Ptr,w1,Int) "
	static BothEnded := "destroy(w2) IsWindow(Ptr,w2,Int) "
	static Overlay := "window(alwaysOnTop=1 clickThrough=1 h=144 w=144 "
	static Lit := "active 1 lit holds 2 from 100,200 now for 900 | "
	static Off := "idle 0 from 0,0 for 0 |"
	static Told := "timer(_SpotlightTick,33)! reader timer(closure,-1)"
}

; The light put on.
__SPS_On1() {
	P := _SPSPiece
	return ["light", "1 " . P.Lit . P.Library . P.Overlay . "x=28 y=128) " . P.Circle . " show(w1) " . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) " . P.Told,
		"light without timer1 raising", "raised Error no timer1 |",
		"light without LoadLibraryW1 raising", "raised Error no LoadLibraryW1 |",
		"light without GdiplusStartup1 raising", "raised Error no GdiplusStartup1 | FreeLibrary(Ptr,module,Int)",
		"light without window1 raising", "raised Error no window1 | " . P.Closed,
		"light without bitmap1 raising", "raised Error no bitmap1 | destroy(w1) " . P.Closed,
		"light without GdipCreateFromHDC1 raising", "raised Error no GdipCreateFromHDC1 | destroy(w1) " . P.Closed,
		"light without GdipSetSmoothingMode1 raising", "raised Error no GdipSetSmoothingMode1 | GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light without GdipSetCompositingMode1 raising", "raised Error no GdipSetCompositingMode1 | GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light without GdipSetCompositingQuality1 raising", "raised Error no GdipSetCompositingQuality1 | GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light without GdipCreateSolidFill1 raising", "raised Error no GdipCreateSolidFill1 | GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light without GdipFillEllipse1 raising", "raised Error no GdipFillEllipse1 | GdipDeleteBrush(Ptr,h3)! GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light without GdipCreatePen11 raising", "raised Error no GdipCreatePen11 | GdipDeleteBrush(Ptr,h3)! GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light without GdipDrawEllipse1 raising", "raised Error no GdipDrawEllipse1 | GdipDeletePen(Ptr,h4)! GdipDeleteBrush(Ptr,h3)! GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light without GdipDeletePen1 raising", "raised Error Spotlight paint cleanup was refused | GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light without GdipDeleteBrush1 raising", "raised Error Spotlight paint cleanup was refused | GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light without GdipDeleteGraphics1 raising", "raised Error no GdipDeleteGraphics1 | destroy(w1) " . P.Closed,
		"light without show1 raising", "raised Error no show1 | destroy(w1) " . P.Closed,
		"light without window2 raising", "raised Error no window2 | " . P.Ended . P.Closed,
		"light without bitmap2 raising", "raised Error no bitmap2 | destroy(w2) " . P.Ended . P.Closed,
		"light without GdipCreateFromHDC2 raising", "raised Error no GdipCreateFromHDC2 | destroy(w2) " . P.Ended . P.Closed,
		"light without GdipSetSmoothingMode2 raising", "raised Error no GdipSetSmoothingMode2 | GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light without GdipSetCompositingMode2 raising", "raised Error no GdipSetCompositingMode2 | GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light without GdipSetCompositingQuality2 raising", "raised Error no GdipSetCompositingQuality2 | GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light without GdipCreateSolidFill2 raising", "raised Error no GdipCreateSolidFill2 | GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light without GdipFillRectangle1 raising", "raised Error no GdipFillRectangle1 | GdipDeleteBrush(Ptr,h6)! GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light without GdipFillRectangle2 raising", "raised Error no GdipFillRectangle2 | GdipDeleteBrush(Ptr,h6)! GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light without GdipCreatePen12 raising", "raised Error no GdipCreatePen12 | GdipDeleteBrush(Ptr,h6)! GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light without GdipDrawRectangle1 raising", "raised Error no GdipDrawRectangle1 | GdipDeletePen(Ptr,h7)! GdipDeleteBrush(Ptr,h6)! GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light without GdipDrawRectangle2 raising", "raised Error no GdipDrawRectangle2 | GdipDeletePen(Ptr,h7)! GdipDeleteBrush(Ptr,h6)! GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light without GdipDeletePen2 raising", "raised Error Spotlight paint cleanup was refused | GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light without GdipDeleteBrush2 raising", "raised Error Spotlight paint cleanup was refused | GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light without GdipDeleteGraphics2 raising", "raised Error no GdipDeleteGraphics2 | destroy(w2) " . P.Ended . P.Closed,
		"light without show2 raising", "raised Error no show2 | destroy(w2) " . P.Ended . P.Closed,
		"light without timer2 raising", "raised Error no timer2 | timer(_SpotlightTick,0)! " . P.BothEnded . P.Ended . P.Closed,
		"light without reader1 raising", "raised Error no reader1 | " . P.BothEnded . P.Ended . P.Closed,
		"light without timer3 raising", "raised Error no timer3 | " . P.BothEnded . P.Ended . P.Closed,
		"light refused", "1 " . P.Lit . P.Library . P.Overlay . "x=28 y=128) " . P.Circle . " show(w1) " . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) " . P.Told,
		"light refused without timer1", "1 " . P.Lit . P.Reopened . P.Overlay . "x=28 y=128) " . P.Circle . " show(w1) " . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) " . P.Told,
		"light refused without LoadLibraryW1", "raised Error LoadLibraryW refused gdiplus.dll |",
		"light refused without window1", "raised Error Spotlight overlay creation returned a null HWND | " . P.Closed,
		"light refused without bitmap1", "raised Error Spotlight overlay creation returned a null HWND | destroy(w1) " . P.Closed,
		"light refused without show1", "1 " . P.Lit . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) " . P.Told,
		"light refused without window2", "raised Error Spotlight overlay creation returned a null HWND | " . P.Ended . P.Closed,
		"light refused without bitmap2", "raised Error Spotlight overlay creation returned a null HWND | destroy(w2) " . P.Ended . P.Closed,
		"light refused without show2", "1 " . P.Lit . P.Told,
		"light refused without timer2", "1 " . P.Lit . "reader timer(closure,-1)",
		"light refused without reader1", "1 active 1 lit holds 2 from 100,200 now for 900 |",
		"light refused without timer3", "1 active 1 lit holds 2 from 100,200 now for 900 |",
		"light, no status", "1 " . P.Lit . P.Library . P.Overlay . "x=28 y=128) " . P.Circle . " show(w1) " . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) " . P.Told,
		"light, no status without GdiplusStartup1 answering Integer 5", "raised Error GdiplusStartup failed with status 5 | " . P.Closed,
		"light, no status without GdipCreateFromHDC1 answering Integer 5", "raised Error Spotlight could not create its GDI+ Graphics context | GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light, no status without GdipSetSmoothingMode1 answering Integer 5", "raised Error Spotlight could not configure GDI+ smoothing | GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light, no status without GdipSetCompositingMode1 answering Integer 5", "raised Error Spotlight could not configure GDI+ compositing mode | GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light, no status without GdipSetCompositingQuality1 answering Integer 5", "raised Error Spotlight could not configure GDI+ compositing quality | GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light, no status without GdipCreateSolidFill1 answering Integer 5", "raised Error GdipCreateSolidFill for the Spotlight circle failed with status 5 | GdipDeleteBrush(Ptr,h3)! GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light, no status without GdipFillEllipse1 answering Integer 5", "raised Error GdipFillEllipse for the Spotlight circle failed with status 5 | GdipDeleteBrush(Ptr,h3)! GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light, no status without GdipCreatePen11 answering Integer 5", "raised Error GdipCreatePen1 for the Spotlight circle failed with status 5 | GdipDeletePen(Ptr,h4)! GdipDeleteBrush(Ptr,h3)! GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light, no status without GdipDrawEllipse1 answering Integer 5", "raised Error GdipDrawEllipse for the Spotlight circle failed with status 5 | GdipDeletePen(Ptr,h4)! GdipDeleteBrush(Ptr,h3)! GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light, no status without GdipDeletePen1 answering Integer 5", "raised Error Spotlight paint cleanup was refused | GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light, no status without GdipDeleteBrush1 answering Integer 5", "raised Error Spotlight paint cleanup was refused | GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light, no status without GdipDeleteGraphics1 answering Integer 5", "1 " . P.Lit . "show(w1) " . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) " . P.Told,
		"light, no status without GdipCreateFromHDC2 answering Integer 5", "raised Error Spotlight could not create its GDI+ Graphics context | GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light, no status without GdipSetSmoothingMode2 answering Integer 5", "raised Error Spotlight could not configure GDI+ smoothing | GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light, no status without GdipSetCompositingMode2 answering Integer 5", "raised Error Spotlight could not configure GDI+ compositing mode | GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light, no status without GdipSetCompositingQuality2 answering Integer 5", "raised Error Spotlight could not configure GDI+ compositing quality | GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light, no status without GdipCreateSolidFill2 answering Integer 5", "raised Error GdipCreateSolidFill for the Spotlight cross failed with status 5 | GdipDeleteBrush(Ptr,h6)! GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light, no status without GdipFillRectangle1 answering Integer 5", "raised Error horizontal fill for the Spotlight cross failed with status 5 | GdipDeleteBrush(Ptr,h6)! GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light, no status without GdipFillRectangle2 answering Integer 5", "raised Error vertical fill for the Spotlight cross failed with status 5 | GdipDeleteBrush(Ptr,h6)! GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light, no status without GdipCreatePen12 answering Integer 5", "raised Error GdipCreatePen1 for the Spotlight cross failed with status 5 | GdipDeletePen(Ptr,h7)! GdipDeleteBrush(Ptr,h6)! GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed]
}

; The light put on.
__SPS_On2() {
	P := _SPSPiece
	return ["light, no status without GdipDrawRectangle1 answering Integer 5", "raised Error horizontal stroke for the Spotlight cross failed with status 5 | GdipDeletePen(Ptr,h7)! GdipDeleteBrush(Ptr,h6)! GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light, no status without GdipDrawRectangle2 answering Integer 5", "raised Error vertical stroke for the Spotlight cross failed with status 5 | GdipDeletePen(Ptr,h7)! GdipDeleteBrush(Ptr,h6)! GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light, no status without GdipDeletePen2 answering Integer 5", "raised Error Spotlight paint cleanup was refused | GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light, no status without GdipDeleteBrush2 answering Integer 5", "raised Error Spotlight paint cleanup was refused | GdipDeleteGraphics(Ptr,h5) destroy(w2) " . P.Ended . P.Closed,
		"light, no status without GdipDeleteGraphics2 answering Integer 5", "1 " . P.Lit . "show(w2) " . P.Told,
		"light without what GdiplusStartup makes", "raised Error GdiplusStartup failed with status 0 | " . P.Library . "FreeLibrary(Ptr,module,Int)",
		"light, GdiplusStartup fails without anything", "raised Error GdiplusStartup failed with status 5 | " . P.Library . "FreeLibrary(Ptr,module,Int)",
		"light without what GdipCreateFromHDC makes", "raised Error Spotlight could not create its GDI+ Graphics context | " . P.Library . P.Overlay . "x=28 y=128) bitmap(w1) GdipCreateFromHDC(Ptr,dc,Ptr*,&) destroy(w1) " . P.Closed,
		"light, GdipCreateFromHDC fails without anything", "raised Error Spotlight could not create its GDI+ Graphics context | " . P.Library . P.Overlay . "x=28 y=128) bitmap(w1) GdipCreateFromHDC(Ptr,dc,Ptr*,&) destroy(w1) " . P.Closed,
		"light without what GdipCreateSolidFill makes", "raised Error GdipCreateSolidFill for the Spotlight circle failed with status 0 | " . P.Library . P.Overlay . "x=28 y=128) bitmap(w1) GdipCreateFromHDC(Ptr,dc,Ptr*,&) GdipSetSmoothingMode(Ptr,h2,Int,4.0) GdipSetCompositingMode(Ptr,h2,Int,0.0) GdipSetCompositingQuality(Ptr,h2,Int,0.0) GdipCreateSolidFill(UInt,1728043520.0,Ptr*,&) GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light, GdipCreateSolidFill fails without anything", "raised Error GdipCreateSolidFill for the Spotlight circle failed with status 5 | " . P.Library . P.Overlay . "x=28 y=128) bitmap(w1) GdipCreateFromHDC(Ptr,dc,Ptr*,&) GdipSetSmoothingMode(Ptr,h2,Int,4.0) GdipSetCompositingMode(Ptr,h2,Int,0.0) GdipSetCompositingQuality(Ptr,h2,Int,0.0) GdipCreateSolidFill(UInt,1728043520.0,Ptr*,&) GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light without what GdipCreatePen1 makes", "raised Error GdipCreatePen1 for the Spotlight circle failed with status 0 | " . P.Library . P.Overlay . "x=28 y=128) bitmap(w1) GdipCreateFromHDC(Ptr,dc,Ptr*,&) GdipSetSmoothingMode(Ptr,h2,Int,4.0) GdipSetCompositingMode(Ptr,h2,Int,0.0) GdipSetCompositingQuality(Ptr,h2,Int,0.0) GdipCreateSolidFill(UInt,1728043520.0,Ptr*,&) GdipFillEllipse(Ptr,h2,Ptr,h3,Float,12.0,Float,12.0,Float,120.0,Float,120.0) GdipCreatePen1(UInt,3875527168.0,Float,6.0,Int,2.0,Ptr*,&) GdipDeleteBrush(Ptr,h3)! GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light, GdipCreatePen1 fails without anything", "raised Error GdipCreatePen1 for the Spotlight circle failed with status 5 | " . P.Library . P.Overlay . "x=28 y=128) bitmap(w1) GdipCreateFromHDC(Ptr,dc,Ptr*,&) GdipSetSmoothingMode(Ptr,h2,Int,4.0) GdipSetCompositingMode(Ptr,h2,Int,0.0) GdipSetCompositingQuality(Ptr,h2,Int,0.0) GdipCreateSolidFill(UInt,1728043520.0,Ptr*,&) GdipFillEllipse(Ptr,h2,Ptr,h3,Float,12.0,Float,12.0,Float,120.0,Float,120.0) GdipCreatePen1(UInt,3875527168.0,Float,6.0,Int,2.0,Ptr*,&) GdipDeleteBrush(Ptr,h3)! GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light at above the next screen", "1 active 1 lit holds 3 from 900,50 now for 900 | " . P.Library . P.Overlay . "x=828 y=-22) " . P.Circle . " show(w1) " . P.Overlay . "x=328 y=228) " . P.Cross . " show(w2) " . P.Overlay . "x=1228 y=328) " . P.ThirdCross . " show(w3) " . P.Told,
		"light at below the first screen", "1 active 1 lit holds 3 from 100,600 now for 900 | " . P.Library . P.Overlay . "x=28 y=528) " . P.Circle . " show(w1) " . P.Overlay . "x=328 y=228) " . P.Cross . " show(w2) " . P.Overlay . "x=1228 y=328) " . P.ThirdCross . " show(w3) " . P.Told,
		"light at past every screen", "1 active 1 lit holds 3 from 1801,701 now for 900 | " . P.Library . P.Overlay . "x=1729 y=629) " . P.Circle . " show(w1) " . P.Overlay . "x=328 y=228) " . P.Cross . " show(w2) " . P.Overlay . "x=1228 y=328) " . P.ThirdCross . " show(w3) " . P.Told,
		"light at the corner", "1 active 1 lit holds 2 from 0,0 now for 900 | " . P.Library . P.Overlay . "x=-72 y=-72) " . P.Circle . " show(w1) " . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) " . P.Told,
		"light at the end of the next screen", "1 active 1 lit holds 2 from 1800,700 now for 900 | " . P.Library . P.Overlay . "x=1728 y=628) " . P.Circle . " show(w1) " . P.Overlay . "x=328 y=228) " . P.Cross . " show(w2) " . P.Told,
		"light at the next screen", "1 active 1 lit holds 2 from 800,100 now for 900 | " . P.Library . P.Overlay . "x=728 y=28) " . P.Circle . " show(w1) " . P.Overlay . "x=328 y=228) " . P.Cross . " show(w2) " . P.Told,
		"light at the right edge", "1 active 1 lit holds 2 from 799,599 now for 900 | " . P.Library . P.Overlay . "x=727 y=527) " . P.Circle . " show(w1) " . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) " . P.Told,
		"light, put out while made", "raised Error Spotlight start ownership was cancelled before publication | " . P.Library . P.Overlay . "x=28 y=128) " . P.Circle . " show(w1) " . P.Overlay . "x=1228 y=328) timer(_SpotlightTick,0)! bitmap(w9) GdipCreateFromHDC(Ptr,dc,Ptr*,&) " . P.CrossDrawn . " show(w9) destroy(w9) IsWindow(Ptr,w9,Int) " . P.Ended . P.Closed,
		"light, put out while made, then refused", "raised Error Spotlight overlay creation returned a null HWND | " . P.Library . P.Overlay . "x=28 y=128) timer(_SpotlightTick,0)! bitmap(w9) destroy(w9) " . P.Closed,
		"light, paused while made", "raised Error Spotlight cannot publish while the driver is suspended | " . P.Library . P.Overlay . "x=28 y=128) " . P.Circle . " show(w1) " . P.Overlay . "x=1228 y=328) bitmap(w9) GdipCreateFromHDC(Ptr,dc,Ptr*,&) " . P.CrossDrawn . " show(w9) destroy(w9) IsWindow(Ptr,w9,Int) " . P.Ended . P.Closed,
		"light, asked again while made", "1 " . P.Lit . P.Library . P.Overlay . "x=28 y=128) " . P.Circle . " show(w1) " . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) " . P.Told,
		"light again", "1 active 2 lit holds 2 from 300,400 now for 900 | timer(_SpotlightTick,0)! " . P.BothEnded . P.Ended . P.Closed . " " . P.Reopened . P.Overlay . "x=228 y=328) " . P.CircleAgain . " show(w3) " . P.Overlay . "x=1228 y=328) " . P.CrossAgain . " show(w4) " . P.Told,
		"light again without timer1", "1 active 2 lit holds 2 from 300,400 now for 900 | " . P.BothEnded . P.Ended . P.Closed . " " . P.Reopened . P.Overlay . "x=228 y=328) " . P.CircleAgain . " show(w3) " . P.Overlay . "x=1228 y=328) " . P.CrossAgain . " show(w4) " . P.Told,
		"light again without destroy1", "1 active 2 lit holds 2 from 300,400 now for 900 | IsWindow(Ptr,w2,Int) " . P.Ended . P.Closed . " " . P.Reopened . P.Overlay . "x=228 y=328) " . P.CircleAgain . " show(w3) " . P.Overlay . "x=1228 y=328) " . P.CrossAgain . " show(w4) " . P.Told,
		"light again without IsWindow1", "1 active 2 lit holds 2 from 300,400 now for 900 | " . P.Ended . P.Closed . " " . P.Reopened . P.Overlay . "x=228 y=328) " . P.CircleAgain . " show(w3) " . P.Overlay . "x=1228 y=328) " . P.CrossAgain . " show(w4) " . P.Told,
		"light again without destroy2", "1 active 2 lit holds 2 from 300,400 now for 900 | IsWindow(Ptr,w1,Int) " . P.Closed . " " . P.Reopened . P.Overlay . "x=228 y=328) " . P.CircleAgain . " show(w3) " . P.Overlay . "x=1228 y=328) " . P.CrossAgain . " show(w4) " . P.Told,
		"light again without IsWindow2", "1 active 2 lit holds 2 from 300,400 now for 900 | " . P.Closed . " " . P.Reopened . P.Overlay . "x=228 y=328) " . P.CircleAgain . " show(w3) " . P.Overlay . "x=1228 y=328) " . P.CrossAgain . " show(w4) " . P.Told,
		"light again without FreeLibrary1", "1 active 2 lit holds 2 from 300,400 now for 900 | FreeLibrary(Ptr,module,Int) " . P.Reopened . P.Overlay . "x=228 y=328) " . P.CircleAgain . " show(w3) " . P.Overlay . "x=1228 y=328) " . P.CrossAgain . " show(w4) " . P.Told,
		"light again without timer1 raising", "raised Error no timer1 |",
		"light again without destroy1 raising", "1 active 2 lit holds 2 from 300,400 now for 900 | " . P.BothEnded . P.Ended . P.Closed . " " . P.Reopened . P.Overlay . "x=228 y=328) " . P.CircleAgain . " show(w3) " . P.Overlay . "x=1228 y=328) " . P.CrossAgain . " show(w4) " . P.Told,
		"light again without IsWindow1 raising", "1 active 2 lit holds 2 from 300,400 now for 900 | " . P.BothEnded . P.Ended . P.Closed . " " . P.Reopened . P.Overlay . "x=228 y=328) " . P.CircleAgain . " show(w3) " . P.Overlay . "x=1228 y=328) " . P.CrossAgain . " show(w4) " . P.Told,
		"light again without destroy2 raising", "1 active 2 lit holds 2 from 300,400 now for 900 | " . P.Ended . P.Closed . " " . P.Reopened . P.Overlay . "x=228 y=328) " . P.CircleAgain . " show(w3) " . P.Overlay . "x=1228 y=328) " . P.CrossAgain . " show(w4) " . P.Told,
		"light again without IsWindow2 raising", "1 active 2 lit holds 2 from 300,400 now for 900 | " . P.Ended . P.Closed . " " . P.Reopened . P.Overlay . "x=228 y=328) " . P.CircleAgain . " show(w3) " . P.Overlay . "x=1228 y=328) " . P.CrossAgain . " show(w4) " . P.Told,
		"light again without FreeLibrary1 raising", "1 active 2 lit holds 2 from 300,400 now for 900 | FreeLibrary(Ptr,module,Int) " . P.Reopened . P.Overlay . "x=228 y=328) " . P.CircleAgain . " show(w3) " . P.Overlay . "x=1228 y=328) " . P.CrossAgain . " show(w4) " . P.Told,
		"light again, the former one stays", "raised Error Previous Spotlight session cleanup is still pending | timer(_SpotlightTick,0)! destroy(w2) destroy(w2)",
		"light after a debt", "1 " . P.Lit . "timer(_SpotlightTick,0)! destroy(w) IsWindow(Ptr,w,Int) GdiplusShutdown(Ptr,t) FreeLibrary(Ptr,m,Int) " . P.Reopened . P.Overlay . "x=28 y=128) " . P.Circle . " show(w1) " . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) " . P.Told,
		"light after a debt that stays", "raised Error Previous Spotlight session cleanup is still pending | timer(_SpotlightTick,0)! destroy(w) IsWindow(Ptr,w,Int)",
		"light after paint left", "1 " . P.Lit . P.Library . P.Overlay . "x=28 y=128) bitmap(w1) GdipCreateFromHDC(Ptr,dc,Ptr*,&) GdipSetSmoothingMode(Ptr,h2,Int,4.0) GdipSetCompositingMode(Ptr,h2,Int,0.0) GdipSetCompositingQuality(Ptr,h2,Int,0.0) GdipDeleteBrush(Ptr,b)! GdipDeletePen(Ptr,p)! GdipCreateSolidFill(UInt,1728043520.0,Ptr*,&) GdipFillEllipse(Ptr,h2,Ptr,h3,Float,12.0,Float,12.0,Float,120.0,Float,120.0) GdipCreatePen1(UInt,3875527168.0,Float,6.0,Int,2.0,Ptr*,&) GdipDrawEllipse(Ptr,h2,Ptr,h4,Float,15.0,Float,15.0,Float,114.0,Float,114.0) GdipDeletePen(Ptr,h4)! GdipDeleteBrush(Ptr,h3)! GdipDeleteGraphics(Ptr,h2) show(w1) " . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) " . P.Told,
		"light after paint that stays", "raised Error Previous Spotlight paint cleanup is still pending | " . P.Library . P.Overlay . "x=28 y=128) bitmap(w1) GdipCreateFromHDC(Ptr,dc,Ptr*,&) GdipSetSmoothingMode(Ptr,h2,Int,4.0) GdipSetCompositingMode(Ptr,h2,Int,0.0) GdipSetCompositingQuality(Ptr,h2,Int,0.0) GdipDeletePen(Ptr,p)! GdipDeleteGraphics(Ptr,h2) destroy(w1) " . P.Closed,
		"light, paint that stays", "raised Error Spotlight paint cleanup was refused | " . P.Library . P.Overlay . "x=28 y=128) " . P.Circle . " destroy(w1) " . P.Closed,
		"light, nothing cleaned", "raised Error no show | " . P.Library . P.Overlay . "x=28 y=128) " . P.Circle . " show(w1) destroy(w1) GdiplusShutdown(Ptr,h1)",
		"light without a reader", "1 " . P.Lit . P.Library . P.Overlay . "x=28 y=128) " . P.Circle . " show(w1) " . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) timer(_SpotlightTick,33)! reader",
		"light told", " " . P.Library . P.Overlay . "x=28 y=128) " . P.Circle . " show(w1) " . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) " . P.Told . " announce(w1,accessibility.spotlight_shown) " . P.Lit . P.Library . P.Overlay . "x=28 y=128) " . P.Circle . " show(w1) " . P.Overlay . "x=1228 y=328) " . P.Cross . " show(w2) " . P.Told . " announce(w1,accessibility.spotlight_shown)"]
}

; The light followed.
__SPS_Followed() {
	P := _SPSPiece
	return ["follow", "- " . P.Lit . "pointer",
		"follow, out already", "- " . P.Off . " timer(_SpotlightTick,0)",
		"follow, being made", "- starting 1 from 0,0 for 0 | timer(_SpotlightTick,0)! timer(_SpotlightTick,0)",
		"follow while paused", "- idle 1 from 0,0 for 0 | timer(_SpotlightTick,0)! " . P.BothEnded . P.Ended . P.Closed,
		"follow, time spent", "- idle 1 from 0,0 for 0 | timer(_SpotlightTick,0)! " . P.BothEnded . P.Ended . P.Closed,
		"follow, time left", "- " . P.Lit . "pointer",
		"follow, moved down", "- " . P.Lit . "pointer",
		"follow, moved far down", "- idle 1 from 0,0 for 0 | pointer timer(_SpotlightTick,0)! " . P.BothEnded . P.Ended . P.Closed,
		"follow, moved far left", "- idle 1 from 0,0 for 0 | pointer timer(_SpotlightTick,0)! " . P.BothEnded . P.Ended . P.Closed,
		"follow, moved far right", "- idle 1 from 0,0 for 0 | pointer timer(_SpotlightTick,0)! " . P.BothEnded . P.Ended . P.Closed,
		"follow, moved far up", "- idle 1 from 0,0 for 0 | pointer timer(_SpotlightTick,0)! " . P.BothEnded . P.Ended . P.Closed,
		"follow, moved left", "- " . P.Lit . "pointer",
		"follow, moved right", "- " . P.Lit . "pointer",
		"follow, moved up", "- " . P.Lit . "pointer",
		"pointer lost", "lost: no pointer\nSpotlight cleanup: expected=1; returned=1; result=1; current=1; phase=idle; debt=0/0/0; secondary=none | 1 1 1 1 idle 0 0 0 0 idle 1 from 0,0 for 0 | pointer timer(_SpotlightTick,0)! " . P.BothEnded . P.Ended . P.Closed,
		"pointer lost, a window stays", "lost: no pointer\nSpotlight cleanup: expected=1; returned=1; result=0; current=1; phase=idle; debt=1/0/0; secondary=none | 1 1 0 1 idle 1 0 0 0 idle 1 from 0,0 for 0 owes 1 | pointer timer(_SpotlightTick,0)! destroy(w2) IsWindow(Ptr,w2,Int)",
		"pointer lost, the timer too", "lost: no pointer\nSpotlight cleanup: expected=1; returned=0; result=0; current=1; phase=active; debt=0/0/0; secondary=no timer | 1 0 0 1 active 0 0 0 no timer " . P.Lit . "pointer timer(_SpotlightTick,0)!"]
}

; The light put out, and each phase of it.
__SPS_Out1() {
	P := _SPSPiece
	return ["put out", "1 idle 1 from 0,0 for 0 | timer(_SpotlightTick,0)! " . P.BothEnded . P.Ended . P.Closed,
		"put out without timer1", "1 idle 1 from 0,0 for 0 | " . P.BothEnded . P.Ended . P.Closed,
		"put out without destroy1", "1 idle 1 from 0,0 for 0 | IsWindow(Ptr,w2,Int) " . P.Ended . P.Closed,
		"put out without IsWindow1", "1 idle 1 from 0,0 for 0 | " . P.Ended . P.Closed,
		"put out without destroy2", "1 idle 1 from 0,0 for 0 | IsWindow(Ptr,w1,Int) " . P.Closed,
		"put out without IsWindow2", "1 idle 1 from 0,0 for 0 | " . P.Closed,
		"put out without GdiplusShutdown1", "1 idle 1 from 0,0 for 0 | FreeLibrary(Ptr,module,Int)",
		"put out without FreeLibrary1", "0 idle 1 from 0,0 for 0 owes 1 |",
		"put out without timer1 raising", "raised Error no timer1 |",
		"put out without destroy1 raising", "0 idle 1 from 0,0 for 0 owes 1 |",
		"put out without IsWindow1 raising", "0 idle 1 from 0,0 for 0 owes 1 |",
		"put out without destroy2 raising", "0 idle 1 from 0,0 for 0 owes 1 |",
		"put out without IsWindow2 raising", "0 idle 1 from 0,0 for 0 owes 1 |",
		"put out without GdiplusShutdown1 raising", "0 idle 1 from 0,0 for 0 owes 1 |",
		"put out without FreeLibrary1 raising", "0 idle 1 from 0,0 for 0 owes 1 |",
		"put out this one", "1 idle 1 from 0,0 for 0 | timer(_SpotlightTick,0)! " . P.BothEnded . P.Ended . P.Closed,
		"put out another", "0 active 1 lit holds 2 from 100,200 now for 900 |",
		"put out nothing", "0 " . P.Off . " timer(_SpotlightTick,0)!",
		"put out twice", "0 idle 1 from 0,0 for 0 | timer(_SpotlightTick,0)! " . P.BothEnded . P.Ended . P.Closed . " timer(_SpotlightTick,0)!",
		"idle, start", "1 5 0 none none starting 5 from 0,0 for 0 | timer(_SpotlightTick,0)!",
		"idle, put out", "0 4 none 0 none idle 4 from 0,0 for 0 | timer(_SpotlightTick,0)!",
		"idle, put out this one", "0 4 none 0 none idle 4 from 0,0 for 0 | timer(_SpotlightTick,0)!",
		"idle, put out another", "0 4 none 0 none idle 4 from 0,0 for 0 |",
		"idle, abandon", "0 idle 4 from 0,0 for 0 |",
		"idle, abandon another", "0 idle 4 from 0,0 for 0 |",
		"idle, finish", "0 idle 4 from 0,0 for 0 |",
		"idle, finish another", "0 idle 4 from 0,0 for 0 |",
		"idle, publish", "0 idle 4 from 0,0 for 0 |",
		"idle, publish another", "0 idle 4 from 0,0 for 0 |",
		"idle, snapshot", "0 idle 4 from 0,0 for 0 |",
		"starting, start", "0 0 0 none none starting 4 from 0,0 for 0 |",
		"starting, put out", "1 4 none 0 1 cancelling 4 from 0,0 for 0 | timer(_SpotlightTick,0)!",
		"starting, put out this one", "1 4 none 0 1 cancelling 4 from 0,0 for 0 | timer(_SpotlightTick,0)!",
		"starting, put out another", "0 4 none 0 none starting 4 from 0,0 for 0 |",
		"starting, abandon", "1 idle 4 from 0,0 for 0 |",
		"starting, abandon another", "0 starting 4 from 0,0 for 0 |",
		"starting, finish", "0 starting 4 from 0,0 for 0 |",
		"starting, finish another", "0 starting 4 from 0,0 for 0 |",
		"starting, publish", "1 active 4 lit holds 0 from 1,2 now for 3 | timer(_SpotlightTick,33)!",
		"starting, publish another", "0 starting 4 from 0,0 for 0 |",
		"starting, snapshot", "0 starting 4 from 0,0 for 0 |",
		"cancelling, start", "0 0 0 none none cancelling 4 from 0,0 for 0 |",
		"cancelling, put out", "0 4 none 0 none cancelling 4 from 0,0 for 0 |",
		"cancelling" . ", put out this one", "0 4 none 0 none cancelling 4 from 0,0 for 0 |",
		"cancelling, put out another", "0 4 none 0 none cancelling 4 from 0,0 for 0 |",
		"cancelling, abandon", "1 idle 4 from 0,0 for 0 |",
		"cancelling, abandon another", "0 cancelling 4 from 0,0 for 0 |",
		"cancelling, finish", "0 cancelling 4 from 0,0 for 0 |",
		"cancelling, finish another", "0 cancelling 4 from 0,0 for 0 |",
		"cancelling, publish", "0 cancelling 4 from 0,0 for 0 |",
		"cancelling, publish another", "0 cancelling 4 from 0,0 for 0 |",
		"cancelling, snapshot", "0 cancelling 4 from 0,0 for 0 |",
		"cleaning, start", "0 0 0 none none cleaning 4 from 0,0 for 0 |",
		"cleaning, put out", "0 4 none 0 none cleaning 4 from 0,0 for 0 |",
		"cleaning, put out this one", "0 4 none 0 none cleaning 4 from 0,0 for 0 |",
		"cleaning, put out another", "0 4 none 0 none cleaning 4 from 0,0 for 0 |",
		"cleaning, abandon", "0 cleaning 4 from 0,0 for 0 |",
		"cleaning, abandon another", "0 cleaning 4 from 0,0 for 0 |",
		"cleaning, finish", "1 idle 4 from 0,0 for 0 |",
		"cleaning, finish another", "0 cleaning 4 from 0,0 for 0 |",
		"cleaning, publish", "0 cleaning 4 from 0,0 for 0 |",
		"cleaning, publish another", "0 cleaning 4 from 0,0 for 0 |",
		"cleaning, snapshot", "0 cleaning 4 from 0,0 for 0 |",
		"active, start", "1 5 0 none none starting 5 from 0,0 for 0 | timer(_SpotlightTick,0)!",
		"active, put out", "1 4 none 0 0 cleaning 4 from 0,0 for 0 | timer(_SpotlightTick,0)!",
		"active, put out this one", "1 4 none 0 0 cleaning 4 from 0,0 for 0 | timer(_SpotlightTick,0)!",
		"active, put out another", "0 4 none 0 none active 4 from 0,0 for 0 |",
		"active, abandon", "0 active 4 from 0,0 for 0 |",
		"active, abandon another", "0 active 4 from 0,0 for 0 |",
		"active, finish", "0 active 4 from 0,0 for 0 |"]
}

; The light put out, and each phase of it.
__SPS_Out2() {
	P := _SPSPiece
	return ["active, finish another", "0 active 4 from 0,0 for 0 |",
		"active, publish", "0 active 4 from 0,0 for 0 |",
		"active, publish another", "0 active 4 from 0,0 for 0 |",
		"active, snapshot", "0 active 4 from 0,0 for 0 |",
		"publish without a timer", "raised Error no timer | timer(_SpotlightTick,33)! timer(_SpotlightTick,0)!",
		"publish without a place", "raised UnsetItemError Item has no value. at Map.Prototype.__Item.Get [StartX] | timer(_SpotlightTick,33)! timer(_SpotlightTick,0)!",
		"publish nothing", "raised TypeError Spotlight publication requires receipt and data Maps |",
		"publish no place", "raised TypeError Spotlight publication requires receipt and data Maps |",
		"start on nothing", "raised TypeError Spotlight state must be a Map |",
		"bare state, start", "1 1 0 none none starting " . P.Off . " timer(_SpotlightTick,0)!",
		"bare state, put out", "0 0 none 0 none " . P.Off . " timer(_SpotlightTick,0)!",
		"bare state, abandon", "0 " . P.Off,
		"bare state, finish", "0 " . P.Off,
		"bare state, publish", "0 " . P.Off,
		"bare state, snapshot", "0 " . P.Off,
		"state that forgot it is lit", "0 " . P.Off,
		"bare active state, start", "1 1 0 none none " . P.Off . " timer(_SpotlightTick,0)!",
		"bare active state, put out", "1 0 none 0 0 " . P.Off . " timer(_SpotlightTick,0)!",
		"starting without number, abandon", "1 " . P.Off,
		"starting without number, publish", "1 " . P.Off . " timer(_SpotlightTick,33)!",
		"cleaning without number, finish", "1 " . P.Off]
}

; What a light holds, and what it owes.
__SPS_Held() {
	P := _SPSPiece
	return ["open library for no windows", "raised TypeError Spotlight session receipt is invalid |",
		"own a window for no windows", "raised TypeError Spotlight session receipt is invalid |",
		"release no windows", "1 " . P.Off,
		"own paint for no windows", "raised TypeError Spotlight paint receipt is invalid |",
		"release paint of no windows", "1 " . P.Off,
		"announce no windows", "- " . P.Off . " reader",
		"open library for nothing", "raised TypeError Spotlight session receipt is invalid |",
		"own a window for nothing", "raised TypeError Spotlight session receipt is invalid |",
		"release nothing", "1 " . P.Off,
		"own paint for nothing", "raised TypeError Spotlight paint receipt is invalid |",
		"release paint of nothing", "1 " . P.Off,
		"announce nothing", "- " . P.Off . " reader",
		"open library for windows of another kind", "raised TypeError Spotlight session receipt is invalid |",
		"own a window for windows of another kind", "raised TypeError Spotlight session receipt is invalid |",
		"release windows of another kind", "1 " . P.Off,
		"own paint for windows of another kind", "raised TypeError Spotlight paint receipt is invalid |",
		"release paint of windows of another kind", "1 " . P.Off,
		"announce windows of another kind", "- " . P.Off . " reader",
		"own no window", "raised Error Spotlight overlay creation returned a null HWND |",
		"own no paint", "raised ValueError Spotlight cannot own a null pen handle |",
		"release windows alone", "1 " . P.Off . " destroy(w) IsWindow(Ptr,w,Int)",
		"release paint of another kind", "0 " . P.Off,
		"window nobody makes", "raised TypeError Spotlight window creator must be callable |",
		"window for nobody", "raised TypeError Spotlight session receipt is invalid | destroy(w5) IsWindow(Ptr,w5,Int)",
		"draw nothing", "raised TypeError Spotlight draw callback must be callable |",
		"paint nothing", "raised TypeError Spotlight paint callback must be callable |",
		"announce none", "- " . P.Off . " reader",
		"announce, given", "accessibility.spotlight_shown " . P.Off . " timer(closure,-1) said w1,accessibility.spotlight_shown",
		"announce, given no reader", "- " . P.Off,
		"debts", "1 " . P.Off . " FreeLibrary(Ptr,m1,Int) FreeLibrary(Ptr,m2,Int) FreeLibrary(Ptr,m3,Int)",
		"debts without FreeLibrary1", "0 idle 0 from 0,0 for 0 owes 1 | FreeLibrary(Ptr,m2,Int) FreeLibrary(Ptr,m3,Int)",
		"debts without FreeLibrary2", "0 idle 0 from 0,0 for 0 owes 1 | FreeLibrary(Ptr,m3,Int)",
		"debts without FreeLibrary3", "0 idle 0 from 0,0 for 0 owes 1 |",
		"debts without FreeLibrary1 raising", "0 idle 0 from 0,0 for 0 owes 1 | FreeLibrary(Ptr,m2,Int) FreeLibrary(Ptr,m3,Int)",
		"debts without FreeLibrary2 raising", "0 idle 0 from 0,0 for 0 owes 1 | FreeLibrary(Ptr,m3,Int)",
		"debts without FreeLibrary3 raising", "0 idle 0 from 0,0 for 0 owes 1 |",
		"debts of paint", "1 " . P.Off . " GdipDeletePen(Ptr,p1)! GdipDeletePen(Ptr,p2)! GdipDeleteBrush(Ptr,b1)!",
		"debts of paint without GdipDeletePen1 answering Integer 5", "0 idle 0 from 0,0 for 0 owes paint 1 | GdipDeletePen(Ptr,p2)! GdipDeleteBrush(Ptr,b1)!",
		"debts of paint without GdipDeletePen2 answering Integer 5", "0 idle 0 from 0,0 for 0 owes paint 1 |",
		"debts of paint without GdipDeleteBrush1 answering Integer 5", "0 idle 0 from 0,0 for 0 owes paint 1 |",
		"debts of paint without GdipDeletePen1 raising", "0 idle 0 from 0,0 for 0 owes paint 1 | GdipDeletePen(Ptr,p2)! GdipDeleteBrush(Ptr,b1)!",
		"debts of paint without GdipDeletePen2 raising", "0 idle 0 from 0,0 for 0 owes paint 1 |",
		"debts of paint without GdipDeleteBrush1 raising", "0 idle 0 from 0,0 for 0 owes paint 1 |",
		"overlay, given doors", "w7 " . P.Off . " my window(0) my bitmap(w7) my show(w7)",
		"overlay, given doors without my window1", "0 " . P.Off,
		"overlay, given doors without my bitmap1", "0 " . P.Off . " my end(w7)",
		"overlay, given doors without my show1", "w7 " . P.Off,
		"overlay, given doors without my window1 raising", "raised Error no my window1 |",
		"overlay, given doors without my bitmap1 raising", "raised Error no my bitmap1 | my end(w7)",
		"overlay, given doors without my show1 raising", "raised Error no my show1 | my end(w7)"]
}

__SPS_All() {
	Expected := __SPS_On1()
	Expected.Push(__SPS_On2()*)
	Expected.Push(__SPS_Followed()*)
	Expected.Push(__SPS_Out1()*)
	Expected.Push(__SPS_Out2()*)
	Expected.Push(__SPS_Held()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\spotlight_body.ahk"))
}
Test("spotlight: whatever is refused, nothing it made is left behind and one light is on at most (spotlight-steps)", __SPS_All)
