; tests/unit/platform/system/test_second_launch_native.ahk

; ==============================================================================
; MODULE: Second Launch Native Adapter Tests
; DESCRIPTION:
; What platform/system/second_launch.ahk answers from each Win32 fact: which
; session file is read and how far, which refusal is reported, when the process
; handle is released, what is asked of the owner and shown to the user. The
; native boundary is recorded in a child process
; (fixtures/platform_child_second_launch.ahk); a real owner is exercised by the
; takeover tests.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

; The lines of one identification of the session naming process 5.
_SLN_Identification(Extra*) {
	Lines := ["attributes 0 36", "open 5 4096", "find AutoHotkey", "find AutoHotkey", "title 32 65536 32767",
		"image 900 0 65536 32767", "times 900 32 8 16 24"]
	Lines.Push(Extra*)
	return Lines
}

_SLN_Join(Lists*) {
	All := []
	for List in Lists
		All.Push(List*)
	return All
}

_SLN_Product() => ["versize C:\x\driver.exe", "verread C:\x\driver.exe 0 100 100", "query \VarFileInfo\Translation",
	"query \StringFileInfo\040c04b0\ProductName",
	"facts created=111;image=C:\x\driver.exe;own_session=1042;product=My Product;published=777;session=1005;title=the title;"]

_SLN_SessionPaths() {
	Lines := []
	loop 4
		Lines.Push("C:\Data\Current\control\session.json", "C:\Data\Old\control\session.json",
			"C:\Data\Older\control\session.json")
	PlatformChildExpect("second_launch.ahk", "paths", Lines*)
}
Test("second launch: the current folder's session comes first, former ones after, any root spelling", _SLN_SessionPaths)

_SLN_EachFileHasItsRefusal() {
	PlatformChildExpect("second_launch.ahk", "files", "owner refusal=no_session;", "attributes 0 36", "owner refusal=malformed_session;",
		"attributes 0 36", "owner refusal=no_session;",
		"attributes 0 36", "open 5 4096", "owner refusal=session_process_gone;",
		"owner refusal=no_session;", "attributes 0 36", "owner refusal=unreadable_session;")
}
Test("second launch: absent, foreign, oversized and locked session files each say why", _SLN_EachFileHasItsRefusal)

_SLN_FirstRealRefusalIsReported() {
	PlatformChildExpect("second_launch.ahk", "order", "owner refusal=no_session;", "owner refusal=no_session;",
		"attributes 0 36", "owner refusal=malformed_session;",
		"attributes 0 36", "owner refusal=malformed_session;",
		"attributes 0 36", "attributes 0 36", "open 5 4096", "owner refusal=malformed_session;",
		"attributes 0 36", "open 5 4096", "attributes 0 36", "owner refusal=session_process_gone;")
}
Test("second launch: the first reason other than an absent file is reported", _SLN_FirstRealRefusalIsReported)

_SLN_IdentifiedOwnerKeepsItsHandle() {
	PlatformChildExpect("second_launch.ahk", "identify", _SLN_Join(
		_SLN_Identification(_SLN_Product()*), ["owner handle=900;pid=5;window=32;"],
		_SLN_Identification(_SLN_Product()*), ["close 900", "owner refusal=not_this_application;"],
		_SLN_Identification(_SLN_Product()*), ["close 900", "owner refusal=unreadable_process;"],
		_SLN_Identification("close 900", "owner refusal=unreadable_process;"))*)
}
Test("second launch: only an identified owner keeps its process handle", _SLN_IdentifiedOwnerKeepsItsHandle)

_SLN_AskTellsDeniedFromFailed() {
	PlatformChildExpect("second_launch.ahk", "ask", "post 64 16 0 0", "asked", "post 64 16 0 0", "denied", "post 64 16 0 0", "failed")
}
Test("second launch: a close request is asked, denied by a higher owner, or failed", _SLN_AskTellsDeniedFromFailed)

_SLN_MainWindowOfTheProcessOnly() {
	PlatformChildExpect("second_launch.ahk", "windows", "find AutoHotkey", "0 <>",
		"find AutoHotkey", "find AutoHotkey", "title 32 65536 32767", "32 <the title>",
		"find AutoHotkey", "find AutoHotkey", "find AutoHotkey", "find AutoHotkey", "0 <>",
		"find AutoHotkey", "find AutoHotkey", "title 35 65536 32767", "35 <>")
}
Test("second launch: the main window is the first AutoHotkey window of that process", _SLN_MainWindowOfTheProcessOnly)

_SLN_NativeFactsAndTheirFailures() {
	PlatformChildExpect("second_launch.ahk", "facts", "1009", "times 77 32 8 16 24", "111", "attributes 0 36", "777",
		"image 88 0 65536 32767", "C:\x\driver.exe",
		"OSError 87 in SecondLaunch_WindowsSession ProcessIdToSessionId", "times 77 32 8 16 24", "OSError 6 in SecondLaunch_CreationTime GetProcessTimes",
		"attributes 0 36", "OSError 2 in SecondLaunch_FileWriteTime GetFileAttributesExW",
		"image 88 0 65536 32767", "OSError 31 in SecondLaunch_ImagePath QueryFullProcessImageNameW")
}
Test("second launch: session, start, write time and image are read, a failure raises", _SLN_NativeFactsAndTheirFailures)

_SLN_ProductNameOrNothing() {
	Size := "versize C:\a.exe", Read := "verread C:\a.exe 0 100 100", Tr := "query \VarFileInfo\Translation"
	Name := "query \StringFileInfo\040c04b0\ProductName"
	PlatformChildExpect("second_launch.ahk", "product", Size, Read, Tr, Name, "<My Product>",
		Size, Read, Tr, "<>",
		Size, Read, Tr, Name, "<>",
		Size, Read, Tr, Name, "<>",
		Size, Read, Tr, "<>",
		Size, Read, "<>",
		Size, "<>")
}
Test("second launch: a product name is read from the version resource, empty without one", _SLN_ProductNameOrNothing)

_SLN_TakeoverPortsReachTheirOwners() {
	PlatformChildExpect("second_launch.ahk", "ports", "wait 1 70 250", "6 258", "attributes 0 36", "owner refusal=malformed_session;",
		"post 64 16 0 0", "asked", "close 33", "bootstrap INFO SecondLaunch a line",
		"bootstrap INFO SecondLaunch lost", "now is the tick")
}
Test("second launch: the takeover ports wait, look, ask, close and log", _SLN_TakeoverPortsReachTheirOwners)

_SLN_RefusalBoxOffersRetry() {
	PlatformChildExpect("second_launch.ahk", "box", "box xx/denied <> Icon!", "1", "box xx/still_running <> RetryCancel Icon!", "1",
		"box xx/denied <> RetryCancel Icon!", "0", "box xx/denied <> RetryCancel Icon!", "0")
}
Test("second launch: the refusal box offers a retry only when asked to and answers it", _SLN_RefusalBoxOffersRetry)

_SLN_RelaunchRunsThisCopyAgain() {
	Output := PlatformChildRun("second_launch.ahk", "relaunch")
	Expected := "run " . Chr(34) . A_AhkPath . Chr(34) . " " . Chr(34)
	AssertEqual(Expected, SubStr(Output, 1, StrLen(Expected)), "through this interpreter")
	AssertTrue(RegExMatch(Output, "i)\\platform_child_second_launch\.ahk" . Chr(34) . " \| initial`n$") > 0,
		"this script, from the initial working folder: " . Output)
}
Test("second launch: a retry launches this copy again from where it was launched", _SLN_RelaunchRunsThisCopyAgain)
