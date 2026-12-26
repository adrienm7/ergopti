; tests/fixtures/metrics/view/open_doubles.ahk

; ==============================================================================
; MODULE: Dashboard Window Doubles
; DESCRIPTION:
; Loads the dashboards' WebView host in a process where the window, the browser
; control, the screen and the clock are recorded doubles: nothing appears.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/view/webview.ahk

global _SharedDir := "C:\shared", _VendorDir := "C:\vendor", Control := Surface("control")

; A window without any control in it.
class Window extends Surface {
	__Enum(Count) => (&Item, *) => false
}
Gui_Create(Options, Title) => (Called("create", Title), Window("gui", 77))
class WebView2 {
	static create(Args*) => (Called("browser"), Control)
}

FileExist(Path) => "A"
DirCreate(Path) => Called("folder", Path)
MouseGetPos(&X, &Y) {
	X := 5, Y := 5
}
MonitorGetCount() => 1
MonitorGet(Index, &Left, &Top, &Right, &Bottom) {
	Left := 0, Top := 0, Right := 1000, Bottom := 800
}
MonitorGetWorkArea(Index, &Left, &Top, &Right, &Bottom) {
	Left := 0, Top := 0, Right := 1000, Bottom := 760
}
WinGetPos(&X := 0, &Y := 0, &Width := 0, &Height := 0, Title := "") {
	Width := 720, Height := 601
}
WinMove(Args*) => Called("move")
WMHandleExists(Hwnd) => 1
TimerArmOneShotMs(Callback, Period) => Called("timer", Period)
SetTimer(Callback, Period) => Called("repeat", Period)
TimingsGet(Section, Key) => Key

; Each reading of the clock is this much later.
global Clock := {wall: 0, step: 1.23456}
BootClockWallMs() => Clock.wall += Clock.step
BootClockCpuMs() => 5
BootProfile_MenuWaitMs() => 0
HotPath_RecordLatency(Label, Elapsed, Slow) => 0
I18nGetLocale() => "fr"
t(Key) => Key
WebView_NewProfilePath(Prefix) => Prefix . "1"
WebView_SweepStaleProfiles(Prefix) => Called("sweep", Prefix)
WebView_WatchProfile(Path, Core) => Called("watch", Path)
WebView_ClearDocumentCache(Core) => Called("clear")
WebView_RetireProfile(Path) => Called("retire", Path)
JsonStringLiteral(Text) => '"' . Text . '"'

Reset() {
	for Name in ["windows", "warm_hosts", "opening", "close_during_open", "retiring"]
		KLWV.%Name% := Map()
	KLWV.epoch := 0, KLWV.available := true
	Child.answers["control.CoreWebView2"] := Surface("page"), Child.answers["page.Settings"] := Surface("settings")
}
