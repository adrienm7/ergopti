; tests/unit/metrics/ui/test_widget_put_back.ahk

; ==============================================================================
; MODULE: Widget Put-Back Tests
; DESCRIPTION:
; A preference that is refused after the new place was stored, when the old place
; is refused too: the user hears of one failure, and the place that counts is the
; stored one. Also the idle clocks the widget reads by itself.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/widget_home.ahk

_WPB_Refused(Home) {
	; The disk fills up between the place and the preference
	Writer(*) {
		Home.StoreAccept := false
		return 0
	}
	Graph := () => WPMWidget_ToggleGraphConfig(Writer, Home.Notify, Home.Keep)
	Save := () => WPMWidget_SaveConfig(false, true, 1, 2, Writer, Home.Notify, Home.Keep)
	for Attempt in [[Graph, "-1,-1"], [Save, "1,2"]] {
		WPMWidget.pos_x := 10, WPMWidget.pos_y := 20, Home.StoreAccept := true, Home.Notices := []
		_WPMWidget_PositionAuthority({active: 0, published: 0})
		AssertEqual(false, Attempt[1].Call())
		AssertEqual(1, Home.Notices.Length, "one failure is told once")
		AssertEqual(Attempt[2] . " " . Attempt[2], WPMWidget.pos_x . "," . WPMWidget.pos_y . " " . WidgetHome_Stored(Home), "what shows is what is stored")
		AssertEqual(false, WPMWidget.show_graph)
	}
}
Test("Widget place: one that cannot be put back is told once (widget-put-back)", WidgetHome_Run.Bind(_WPB_Refused))

_WPB_Clocks() {
	Keyboard := A_TimeIdleKeyboard
	AssertEqual(WPMWidget_PointerEndsBurst(A_TimeIdleMouse, Keyboard), WPMWidget_PointerEndedBurst())
}
Test("Widget burst: by itself it reads the clocks of this computer (widget-idle-clocks)", _WPB_Clocks)
