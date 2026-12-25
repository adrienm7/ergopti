; tests/unit/core/lifecycle/engine/reload/test_second_launch_bounds.ahk

; ==============================================================================
; MODULE: Second Launch Bound Tests
; DESCRIPTION:
; When the wait of a second launch ends, how often it looks, what it reads from
; a window title, and the exact lines it leaves. Who is asked to quit is in
; test_second_launch.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Ports over a clock that each look moves by Step; the mutex is freed at FreeAt.
_SLB_World(Step, FreeAt := -1, Owner := 0) {
	World := {Now: 1000, Looks: [], Log: [], Closed: 0, Asked: 0}
	Wait(Ms) {
		World.Looks.Push(Ms)
		World.Now += Step
		return FreeAt >= 0 && World.Now >= FreeAt ? 0 : 0x102
	}
	World.Ports := Map("wait", Wait, "now", () => World.Now, "log", (Text) => World.Log.Push(Text),
		"owner", () => IsObject(Owner) ? Owner : Map("refusal", "no_session"),
		"ask", (*) => (World.Asked += 1, "asked"), "close", (*) => World.Closed += 1)
	return World
}

_SLB_TheBudgetIsExact() {
	for Take in [SecondLaunch_TakeOver, SecondLaunch_AwaitExit] {
		World := _SLB_World(100)
		Result := Take.Call(World.Ports, 300)
		AssertEqual(3, World.Looks.Length, "the wait ends on its bound, after the third tenth")
		AssertEqual(0x102, Result["wait"])
		AssertEqual(200, World.Looks[1], "a look lasts the shared poll time")
		World := _SLB_World(100)
		Take.Call(World.Ports, 301)
		AssertEqual(4, World.Looks.Length, "one millisecond more is one look more")
		Freed := _SLB_World(100, 1300)
		Result := Take.Call(Freed.Ports, 300)
		AssertEqual(0, Result["wait"], "a mutex freed on the bound is taken")
		AssertEqual("", Result["reason"])
	}
}
Test("second launch: the wait ends on its bound (second-launch-bounds)", _SLB_TheBudgetIsExact)

_SLB_ASilentTakeOver() {
	Free := _SLB_World(100, 1100)
	SecondLaunch_TakeOver(Free.Ports, 1000)
	AssertEqual(0, Free.Log.Length, "a mutex nobody was asked for is no take-over")
	Left := _SLB_World(100, 1100)
	SecondLaunch_AwaitExit(Left.Ports, 1000)
	AssertEqual("The running copy released the single-owner mutex; this launch takes over.", _RTP_Join(Left.Log))
	Unknown := _SLB_World(100)
	Result := SecondLaunch_TakeOver(Unknown.Ports, 200)
	AssertEqual(SecondLaunchText.REASON_UNIDENTIFIED, Result["reason"])
	AssertEqual("The running copy was not identified (no_session).", _RTP_Join(Unknown.Log))
	AssertEqual(0, Unknown.Closed, "an owner that was not found holds no handle")
	Known := _SLB_World(100, -1, Map("pid", 77))
	Result := SecondLaunch_TakeOver(Known.Ports, 400)
	AssertEqual(SecondLaunchText.REASON_STILL_RUNNING, Result["reason"])
	AssertEqual(1, Known.Asked)
	AssertEqual(3, Known.Closed, "each look opens a handle and releases it")
	AssertEqual("Another copy runs (pid 77); asked it to quit so this launch restarts the application.", _RTP_Join(Known.Log))
}
Test("second launch: the log says what was asked and nothing else (second-launch-bounds)", _SLB_ASilentTakeOver)

_SLB_AFailedAskReleasesTheOwner() {
	World := _SLB_World(100, -1, Map("pid", 77))
	World.Ports["ask"] := _SLB_Raise
	Threw := false
	try SecondLaunch_TakeOver(World.Ports, 400)
	catch
		Threw := true
	AssertTrue(Threw)
	AssertEqual(1, World.Closed, "the owner's handle is released whatever happens")
}
_SLB_Raise(*) {
	throw Error("no window")
}
Test("second launch: a request that fails keeps no handle (second-launch-bounds)", _SLB_AFailedAskReleasesTheOwner)

_SLB_TheTitleLosesItsVersion() {
	for Title, Expected in Map(
		"D:\x\a.ahk - AutoHotkey v2.0.26", "D:\x\a.ahk",
		"D:\x\a.ahk - AutoHotkey v2.1-alpha.18", "D:\x\a.ahk",
		"D:\x\a.exe", "D:\x\a.exe",
		"D:\ - AutoHotkey v2\a.ahk", "D:\ - AutoHotkey v2\a.ahk",
		"D:\x\a.ahk - AutoHotkey", "D:\x\a.ahk - AutoHotkey")
		AssertEqual(Expected, SecondLaunch_TitlePath(Title))
}
Test("second launch: only the interpreter's own suffix leaves a title (second-launch-bounds)", _SLB_TheTitleLosesItsVersion)

_SLB_TheYoungestOwner() {
	Executable := "C:\Tools\" . Identifiers.App.EXE
	Facts := Map("own_session", 3, "session", 3, "created", 200, "published", 200,
		"image", Executable, "product", Identifiers.App.NAME, "title", Executable)
	AssertEqual("", SecondLaunch_OwnerRefusal(Facts), "a driver may publish in the instant it starts")
	Facts["created"] := 201
	AssertEqual("younger_than_its_session", SecondLaunch_OwnerRefusal(Facts))
	Facts["created"] := 1
	AssertEqual("", SecondLaunch_OwnerRefusal(Facts))
	Facts["product"] := StrUpper(Identifiers.App.NAME)
	AssertEqual("not_this_application", SecondLaunch_OwnerRefusal(Facts), "a product name is exact")
}
Test("second launch: an owner is as old as its session, or older (second-launch-bounds)", _SLB_TheYoungestOwner)

_SLB_TheLines() {
	AssertEqual("Another instance owns the single-owner mutex after 14000 ms; terminating without registering any hook.",
		SecondLaunch_YieldLine(false, 14000))
	AssertEqual("Another instance owns the former single-owner mutex after 3000 ms; terminating without registering any hook.",
		SecondLaunch_YieldLine(true, 3000))
	AssertEqual("Single-owner mutex acquisition failed (wait=0x000000FF, error=5); terminating without registering any hook.",
		SecondLaunch_LockFailureLine(255, 5))
}
Test("second launch: a launch that leaves says which mutex and how long (second-launch-bounds)", _SLB_TheLines)

_SLB_OnlyWaitFailedIsAFailedWait() {
	AssertEqual(1, DriverMutex_WaitFailed(0xFFFFFFFF))
	for Wait in [0, 0x80, 0x102, 0xFFFFFFFE, -1]
		AssertEqual(0, DriverMutex_WaitFailed(Wait), "a wait of " . Wait)
}
Test("second launch: only WAIT_FAILED carries a Windows error (second-launch-bounds)", _SLB_OnlyWaitFailedIsAFailedWait)
