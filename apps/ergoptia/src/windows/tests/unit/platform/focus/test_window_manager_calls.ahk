; tests/unit/platform/focus/test_window_manager_calls.ahk

; ==============================================================================
; MODULE: WindowManager Calls And Refusals
; DESCRIPTION:
; What platform/focus/window_manager.ahk asks Windows and answers when a window
; is gone or a call is refused: lookups, owned handles, child fitting, cloaking,
; the foreground boundary and the port names. The built-ins are recorded in a
; child process (fixtures/platform_child_window_manager.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_WMC_Ports() {
	PlatformChildExpect("window_manager.ahk", "ports", "activate WMActivate", "exists WMExists",
		"getFocused WMGetFocused", "getList WMGetList", "getTitle WMGetTitle", "kill WMKill")
}
Test("window manager: each port name calls its own function (window-manager-calls)",
	_WMC_Ports)

_WMC_Lookups() {
	PlatformChildExpect("window_manager.ahk", "lookups", "WinActivate(ahk_id 600)", "-> <1>",
		"WinActivate(ahk_exe app.exe)", "-> <1>", "WinExist(ahk_exe app.exe)", "-> <1>", "WinKill(ahk_exe app.exe)",
		"-> <1>", "WinGetList()", "-> list 31 32", "WinGetTitle(ahk_id 600)", "-> <a title>", "WinGetID(A)",
		"WinGetTitle(ahk_id 600)", "WinGetProcessName(ahk_id 600)", "-> hwnd=600 title=a title process=app.exe",
		"WinWaitActive(ahk_id 600 3)", "-> <1>", "WinWaitActive(ahk_id 600 3)", "-> <0>",
		"WinExist(ahk_exe app.exe)", "-> <0>", "WinActivate(ahk_id 600)", "-> <0>", "WinExist(x)", "-> <0>",
		"WinKill(x)", "-> <0>", "WinGetList()", "-> list", "WinGetTitle(ahk_id 600)", "-> <>", "WinGetID(A)",
		"WinGetTitle(ahk_id 600)", "WinGetProcessName(ahk_id 600)", "-> hwnd=600 title= process=app.exe",
		"WinGetID(A)", "WinGetTitle(ahk_id 600)", "WinGetProcessName(ahk_id 600)",
		"-> hwnd=600 title=a title process=", "WinGetID(A)", "-> hwnd=0 title= process=")
}
Test("window manager: a refused lookup answers its empty value, not an error (window-manager-calls)",
	_WMC_Lookups)

_WMC_ClosedInList() {
	PlatformChildExpect("window_manager.ahk", "closedinlist", "WinGetList()",
		"debug WindowManager: WMGetList: skipped a window during enumeration: This local variable has not been assigned a value..",
		"-> list 31 32")
}
Test("window manager: a window gone from the list leaves the others in it (window-manager-calls)",
	_WMC_ClosedInList)

_WMC_Handles() {
	PlatformChildExpect("window_manager.ahk", "handles", "IsWindow(Ptr 600 Int)", "-> <1>",
		"IsWindowVisible(Ptr 600 Int)", "-> <1>", "IsWindow(Ptr 600 Int)",
		"GetWindowThreadProcessId(Ptr 600 UInt* & UInt)", "ProcessExist()", "-> <1>", "IsWindow(Ptr 600 Int)",
		"GetWindowThreadProcessId(Ptr 600 UInt* & UInt)", "ProcessExist()",
		"PostMessageW(Ptr 600 UInt 16 Ptr 0 Ptr 0 Int)", "-> <1>", "IsWindow(Ptr 600 Int)", "-> <0>",
		"IsWindowVisible(Ptr 600 Int)", "-> <0>", "IsWindow(Ptr 600 Int)", "-> <0>", "IsWindow(Ptr 600 Int)",
		"-> <0>", "IsWindow(Ptr 600 Int)", "GetWindowThreadProcessId(Ptr 600 UInt* & UInt)", "ProcessExist()",
		"-> <0>", "IsWindow(Ptr 600 Int)", "GetWindowThreadProcessId(Ptr 600 UInt* & UInt)", "ProcessExist()",
		"-> <0>", "-> <0>", "IsWindow(Ptr 600 Int)", "GetWindowThreadProcessId(Ptr 600 UInt* & UInt)",
		"ProcessExist()", "PostMessageW(Ptr 600 UInt 16 Ptr 0 Ptr 0 Int)", "-> <0>", "-> <1>",
		"UnhookWinEvent(Ptr 55)", "-> <1>", "UnhookWinEvent(Ptr 55)", "-> <0>", "UnhookWinEvent(Ptr 55)", "-> <0>")
}
Test("window manager: only an existing window of this process is asked to close (window-manager-calls)",
	_WMC_Handles)

_WMC_Fit() {
	PlatformChildExpect("window_manager.ahk", "fit", "GetAncestor(ptr 600 uint 1 ptr)", "GetDesktopWindow(ptr)",
		"GetClientRect(ptr 700 ptr buffer16 int)", "MoveWindow(ptr 600 int 0 int 0 int 640 int 480 int 1 int)",
		"-> <1>", "GetAncestor(ptr 600 uint 1 ptr)", "-> <0>", "GetAncestor(ptr 600 uint 1 ptr)",
		"GetDesktopWindow(ptr)", "-> <0>", "GetAncestor(ptr 600 uint 1 ptr)", "GetDesktopWindow(ptr)",
		"GetClientRect(ptr 700 ptr buffer16 int)", "MoveWindow(ptr 600 int 0 int 0 int 640 int 480 int 1 int)",
		"OSError 5 in WMFitChildToParentClient MoveWindow", "GetAncestor(ptr 600 uint 1 ptr)",
		"GetDesktopWindow(ptr)", "GetClientRect(ptr 700 ptr buffer16 int)",
		"OSError 5 in WMFitChildToParentClient GetClientRect", "Gui_Create(+ToolWindow)",
		"Add(Text x0 y0 w600 h400 )", "Show(Hide w600 h400)", "host 808", "Destroy()")
}
Test("window manager: a child is fitted to its parent and a refusal raises its code (window-manager-calls)",
	_WMC_Fit)

_WMC_Cloaked() {
	PlatformChildExpect("window_manager.ahk", "cloaked", "DwmGetWindowAttribute(Ptr 600 UInt 14 Int* & UInt 4)",
		"-> <0>", "DwmGetWindowAttribute(Ptr 600 UInt 14 Int* & UInt 4)", "-> <1>",
		"DwmGetWindowAttribute(Ptr 600 UInt 14 Int* & UInt 4)", "-> <1>",
		"DwmGetWindowAttribute(Ptr 600 UInt 14 Int* & UInt 4)", "-> <0>",
		"DwmGetWindowAttribute(Ptr 600 UInt 14 Int* & UInt 4)", "-> <0>")
}
Test("window manager: only a confirmed DWM answer marks a window as cloaked (window-manager-calls)",
	_WMC_Cloaked)

_WMC_Boundary() {
	PlatformChildExpect("window_manager.ahk", "boundary", "IsWindow(Ptr 600 Int)", "-> <1>",
		"AttachThreadInput(UInt 10 UInt 20 Int 1)", "-> <1>", "AttachThreadInput(UInt 10 UInt 20 Int 0)", "-> <1>",
		"BringWindowToTop(Ptr 600 Int)", "-> <1>", "SetForegroundWindow(Ptr 600 Int)", "-> <1>",
		"IsIconic(Ptr 600 Int)", "-> <1>", "IsWindowVisible(Ptr 600 Int)", "-> <1>", "IsWindow(Ptr 600 Int)",
		"-> <0>", "AttachThreadInput(UInt 10 UInt 20 Int 1)", "-> <0>", "AttachThreadInput(UInt 10 UInt 20 Int 0)",
		"-> <0>", "BringWindowToTop(Ptr 600 Int)", "-> <0>", "SetForegroundWindow(Ptr 600 Int)", "-> <0>",
		"IsIconic(Ptr 600 Int)", "-> <0>", "IsWindowVisible(Ptr 600 Int)", "-> <0>", "GetForegroundWindow(Ptr)",
		"-> <99>", "GetWindowThreadProcessId(Ptr 600 Ptr 0 UInt)", "-> <21>",
		"GetWindowThreadProcessId(Ptr 600 UInt* & UInt)", "-> <4242>", "WinActivate(ahk_id 600)", "-> <1>",
		"ShowWindow(Ptr 600 Int 9 Int)", "ShowWindow(Ptr 600 Int 5 Int)",
		"GetWindowThreadProcessId(Ptr 600 UInt* & UInt)", "-> <0>")
}
Test("window manager: each foreground call passes its types and reports refusal (window-manager-calls)",
	_WMC_Boundary)

_WMC_Foreground() {
	PlatformChildExpect("window_manager.ahk", "foreground", "attach 10 20", "detach 10 20", "-> <1>", "-> <0>",
		"-> <1>", "-> <1>", "-> <1>", "-> <0>", "attach 10 20", "-> <0>", "attach 10 20", "detach 10 20", "-> <0>",
		"attach 10 20", "detach 10 20", "-> <0>", "attach 10 20", "detach 10 20", "-> <0>", "attach 10 20",
		"detach 10 20", "-> <0>", "attach 10 20", "detach 10 20", "-> <0>", "attach 10 20", "detach 10 20", "-> <0>",
		"attach 10 20", "detach 10 20", "-> <0>")
}
Test("window manager: any refused step of a foreground request fails it (window-manager-calls)",
	_WMC_Foreground)

_WMC_Present() {
	PlatformChildExpect("window_manager.ahk", "present", "attach 10 20", "detach 10 20", "-> <1>", "restore 42",
		"attach 10 20", "detach 10 20", "-> <1>", "show 42", "attach 10 20", "detach 10 20", "-> <1>",
		"warn WindowManager: Window 42 no longer exists and cannot be presented.", "-> <0>",
		"warn WindowManager: Window 42 could not be prepared for presenting: iconic failed.", "-> <0>",
		"attach 10 20", "detach 10 20",
		"warn WindowManager: Window 42 was refused the foreground; it only flashes in the taskbar.", "-> <0>",
		"attach 10 20", "detach 10 20", "-> <1>",
		"warn WindowManager: Window 0 no longer exists and cannot be presented.", "-> <0>",
		'warn WindowManager: Window 0 could not be prepared for presenting: This value of type "Object" has no property named "Hwnd"..',
		"-> <0>")
}
Test("window manager: presenting restores or shows the window and logs a refusal (window-manager-calls)",
	_WMC_Present)
