; tests/live/live_browsers.ahk

; ==============================================================================
; MODULE: Live Browser Windows
; DESCRIPTION:
; Opens a real window of an installed browser and reports what the driver makes of it:
; the private windows of Chrome are told by a name no double can vouch for. The browser
; runs on a profile of the session's own, so no window of the user is read or closed.
; ==============================================================================

#Requires AutoHotkey v2.0

; A first start of a browser on a hosted machine builds its profile.
global LIVE_BROWSER_WINDOW_MS := 60000
global LIVE_BROWSER_VERDICT_MS := 20000

/**
 * Opens a browser window, waits for the driver's verdict, and closes the browser.
 * Arguments: the program, the profile folder, the language, the option of a private
 * window ("-" for an ordinary one), the page ("-" for the blank tab), how its title begins.
 * @returns {String} title, name (for screen readers), tab (a blank private tab), marked
 *     (the name marks it), known (the window is remembered), filtered (nothing is recorded)
 *     and leaked (a moment at which something would have been).
 */
LiveCmdBrowserWindow(Args) {
	Program := Args[1], Private := Args[4] != "-", Page := Args[5]
	SplitPath(Program, &Exe)
	Before := Map()
	for Hwnd in WinGetList("ahk_class Chrome_WidgetWin_1 ahk_exe " . Exe)
		Before[Hwnd] := true
	Run('"' . Program . '" --user-data-dir="' . Args[2] . '" --no-first-run --no-default-browser-check --disable-sync --lang='
		. Args[3] . (Private ? " " . Args[4] : "") . (Page != "-" ? " " . Page : ""))
	Hwnd := LiveWaitFor(() => _LiveNewBrowserWindow(Exe, Before, Page != "-" ? Args[6] : ""), "a window of " . Exe,
		LIVE_BROWSER_WINDOW_MS)
	Target := "ahk_id " . Hwnd, Pid := WinGetPID(Target)
	try {
		WinActivate(Target)
		if !WinWaitActive(Target, , LIVE_BROWSER_WINDOW_MS / 1000)
			throw Error("the window of " . Exe . " did not take the foreground")
		; The page gives its field the focus once it is drawn.
		LivePump(1500)
		Leaked := false, Started := A_TickCount
		loop {
			Filtered := MF_ShouldFilter()
			Leaked := Leaked || !Filtered
			Settled := Private ? PrivateMemory_Has(Hwnd) || MF_IsPrivateTitle(WinGetTitle(Target)) : !Filtered
			if Settled || A_TickCount - Started > LIVE_BROWSER_VERDICT_MS
				break
			LivePump(50)
		}
		Title := WinGetTitle(Target), Name := UIASW_WorkerWindowName(Hwnd)
		return "title=" . Title . " name=" . Name . " tab=" . (PrivateMemory_IsNewTab(Title) ? 1 : 0)
			. " marked=" . (PrivateMemory_IsMarkedName(Title, Name) ? 1 : 0) . " known=" . (PrivateMemory_Has(Hwnd) ? 1 : 0)
			. " filtered=" . (MF_ShouldFilter() ? 1 : 0) . " leaked=" . (Leaked ? 1 : 0)
	} finally {
		if WinExist(Target)
			WinClose(Target)
		if ProcessWaitClose(Pid, LIVE_BROWSER_WINDOW_MS / 1000)
			ProcessClose(Pid)
	}
}

; The visible window that was not there before, once its title begins as expected.
_LiveNewBrowserWindow(Exe, Before, Start) {
	for Hwnd in WinGetList("ahk_class Chrome_WidgetWin_1 ahk_exe " . Exe) {
		if Before.Has(Hwnd) || !DllCall("IsWindowVisible", "Ptr", Hwnd, "Int")
			continue
		Title := WinGetTitle("ahk_id " . Hwnd)
		if Title != "" && InStr(Title, Start, true)
			return Hwnd
	}
	return 0
}

LiveRegister("browser_window", LiveCmdBrowserWindow)
