; tests/unit/metrics/ui/test_widget_kept_choices.ahk

; ==============================================================================
; MODULE: Widget Kept Choices Tests
; DESCRIPTION:
; What a change of one widget preference leaves alone: the other preference, a
; hidden surface, and a place another writer took while a refusal was handled.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/widget_home.ahk

_KLKC_Colors(Home) {
	for Graph in [true, false] {
		WPMWidget.show_graph := Graph, WPMWidget.use_colors := false
		AssertEqual(true, WPMWidget_ToggleColorsConfig(Home.Writer, Home.Notify))
		AssertEqual("wpm_widget_colors=1 wpm_widget_graph=" . Graph, Home.Writes.Pop())
		AssertEqual("1 " . Graph, WPMWidget.use_colors . " " . WPMWidget.show_graph, "the graph stays as it was")
	}
}
Test("Widget preferences: a change of colors keeps the graph (widget-kept-choices)", WidgetHome_Run.Bind(_KLKC_Colors))

_KLKC_Hidden(Home) {
	Moved := ""
	Reset() => WPMWidget_ResetPosition(Home.Keep, Home.Notify, () => {x: 70, y: 80}, () => {x: 71, y: 81},
		(Surface, X, Y) => Moved .= Surface . ":" . X . "," . Y . " ")
	; Hiding keeps the surface for the next time it shows
	WPMWidget._gui := "pill", WPMWidget.visible := false
	AssertEqual(true, Reset())
	AssertEqual("70,80 70,80|", WPMWidget.pos_x . "," . WPMWidget.pos_y . " " . WidgetHome_Stored(Home) . "|" . Moved,
		"the place is stored and the hidden surface left alone")
	WPMWidget.visible := true
	AssertEqual(true, Reset())
	AssertEqual("pill:71,81 ", Moved)
}
Test("Widget place: a reset does not touch a hidden surface (widget-kept-choices)", WidgetHome_Run.Bind(_KLKC_Hidden))

; An authority another writer takes just after its Lost-th reading.
class _KLKC_Contested {
	published := 0, owner := 0, reads := 0, lost := 0

	active {
		get {
			Read := this.owner
			if ++this.reads == this.lost
				this.owner := "another"
			return Read
		}
		set => this.owner := Value
	}
}

_KLKC_Refused(Home) {
	Home.StoreAccept := false
	; Read once to see that the place is free, and once after the write
	for Lost, Owner in Map(0, 0, 2, "another") {
		State := _KLKC_Contested(), State.lost := Lost
		_WPMWidget_PositionAuthority(State)
		AssertEqual(false, WPMWidget_SavePosition(1, 2, Home.Keep, Home.Notify))
		AssertEqual(Owner, State.owner, "lost after reading " . Lost)
		AssertEqual("10,20", WPMWidget.pos_x . "," . WPMWidget.pos_y)
	}
}
Test("Widget place: a refused write gives up its own turn only (widget-kept-choices)", WidgetHome_Run.Bind(_KLKC_Refused))

_KLKC_Named() {
	Refusal(Raw, Key) {
		try _WPMWidget_ConfigBoolean(Raw, Key)
		catch TypeError as Thrown
			return Thrown.What . ": " . Thrown.Message . " " . Thrown.Extra
		return "nothing thrown"
	}
	AssertEqual("_WPMWidget_ConfigBoolean: WPM config value must be a TOML boolean k", Refusal(2, "k"))
	; Every entry of the manifest that is no boolean is refused as a default
	AssertEqual("_WPMWidget_ConfigBoolean: WPM manifest default must be a boolean disabled_apps", Refusal("_", "disabled_apps"))
}
Test("Widget preferences: a refusal names the reader that made it (widget-kept-choices)", _KLKC_Named)
