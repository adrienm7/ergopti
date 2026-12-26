; tests/unit/platform/system/test_screen_vision_lifecycle.ahk

; ==============================================================================
; MODULE: Screen Vision Lifecycle Tests
; DESCRIPTION:
; What platform/system/vision/screen_vision.ahk answers around its worker: how
; it is spawned, each refused start, readiness, its timeout and its end, the
; stop, the stale queue sweep and the capture retention. The worker, the shell
; and the timers are recorded in a child process (fixtures/platform_child_*), since
; no PowerShell exists under Wine; the queue files are written by hand.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

; A scenario writes nothing when every check holds.
Test("screen vision: the worker is spawned on its own queue with its arguments",
	PlatformChildExpect.Bind("screen_vision_lifecycle.ahk", "1"))
Test("screen vision: a worker that refuses to start leaves the service unavailable",
	PlatformChildExpect.Bind("screen_vision_lifecycle.ahk", "2"))
Test("screen vision: a bundle lacking a worker file answers unavailable",
	PlatformChildExpect.Bind("screen_vision_lifecycle.ahk", "3"))
Test("screen vision: the queue starts empty, and a folder that cannot be made refuses",
	PlatformChildExpect.Bind("screen_vision_lifecycle.ahk", "4"))
Test("screen vision: readiness gives each part's availability or its reason",
	PlatformChildExpect.Bind("screen_vision_lifecycle.ahk", "5"))
Test("screen vision: a worker that never gets ready is stopped and unavailable",
	PlatformChildExpect.Bind("screen_vision_lifecycle.ahk", "6"))
Test("screen vision: a worker that exits answers every call with why",
	PlatformChildExpect.Bind("screen_vision_lifecycle.ahk", "7"))
Test("screen vision: a stop retires the worker, removes the queue and may start again",
	PlatformChildExpect.Bind("screen_vision_lifecycle.ahk", "8"))
Test("screen vision: the sweep removes the queues of dead processes only",
	PlatformChildExpect.Bind("screen_vision_lifecycle.ahk", "9"))
Test("screen vision: a capture as old as the window goes, a newer one and other files stay",
	PlatformChildExpect.Bind("screen_vision_lifecycle.ahk", "10"))
