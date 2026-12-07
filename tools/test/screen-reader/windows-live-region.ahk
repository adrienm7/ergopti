; tools/test/screen-reader/windows-live-region.ahk

; ==============================================================================
; MODULE: Windows Live-Region Probe
; DESCRIPTION:
; Drives the Windows driver's own screen-reader notice of a hotstring
; preview (platform/system/accessibility.ahk, A11ySystem_Announce) the way
; the preview bubble does: a window that never takes the focus shows the
; preview, then becomes a polite live region named by the text. Run by
; tools/test/screen-reader/run.cjs while NVDA listens, which asserts that
; NVDA said the text. Also refuses a run where Windows does not report the
; screen reader as running (SPI_GETSCREENREADER), since the driver announces
; nothing then.
; Usage: AutoHotkey64.exe /ErrorStdOut windows-live-region.ahk "<text>"
; Exit codes: 0 announced, 2 bad usage, 3 the announcement failed, 4 no
; screen reader reported by Windows.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, StdOut

#Include ../../../static/ergopti_plus/windows/platform/system/accessibility.ahk

; How long the bubble stays shown after its notice, so the reader says it
; while the window still exists.
global PROBE_HOLD_MS := 5000

; The driver's logger, reduced to standard error for the probe.
LoggerWarn(Source, Message, Args*) {
	FileAppend(Source . ": " . Format(Message, Args*) . "`n", "**")
}

if (A_Args.Length != 1 || A_Args[1] == "")
	ExitApp(2)
Text := A_Args[1]
if !A11ySystem_ScreenReaderOn() {
	FileAppend("Windows reports no screen reader running.`n", "**")
	ExitApp(4)
}
; WS_EX_NOACTIVATE (0x08000000): shown like the bubble, without the focus.
Bubble := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000000")
Bubble.SetFont("s12")
Bubble.Add("Text", , StrReplace(Text, ", ", "  "))
Bubble.Show("NoActivate x40 y40")
Sleep(300)
Announced := A11ySystem_Announce(Bubble.Hwnd, Text)
Sleep(PROBE_HOLD_MS)
ExitApp(Announced ? 0 : 3)
