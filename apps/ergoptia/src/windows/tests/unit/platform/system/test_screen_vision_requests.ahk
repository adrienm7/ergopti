; tests/unit/platform/system/test_screen_vision_requests.ahk

; ==============================================================================
; MODULE: Screen Vision Requests Tests
; DESCRIPTION:
; What platform/system/vision/screen_vision.ahk writes for each operation and
; answers from the worker's reply: the request JSON, the deadlines, the image,
; match, words, scan and import answers, in a child process
; (fixtures/platform_child_*) with a stubbed worker.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

; A scenario writes nothing when every check holds.
Test("screen vision: a request is written as JSON by the type of each value",
	PlatformChildExpect.Bind("screen_vision_requests.ahk", "1"))
Test("screen vision: a call expires after its timeout, longer while the worker starts",
	PlatformChildExpect.Bind("screen_vision_requests.ahk", "2"))
Test("screen vision: a late call answers ocr_timeout and withdraws its request",
	PlatformChildExpect.Bind("screen_vision_requests.ahk", "3"))
Test("screen vision: a request that cannot be queued answers unavailable",
	PlatformChildExpect.Bind("screen_vision_requests.ahk", "4"))
Test("screen vision: a capture names its file and answers the image with its scales",
	PlatformChildExpect.Bind("screen_vision_requests.ahk", "5"))
Test("screen vision: a match and a read answer what the worker found or refused",
	PlatformChildExpect.Bind("screen_vision_requests.ahk", "6"))
Test("screen vision: a scan asks for OCR only for text targets and answers image, hits and text",
	PlatformChildExpect.Bind("screen_vision_requests.ahk", "7"))
Test("screen vision: an import answers the written size, and text is found among words",
	PlatformChildExpect.Bind("screen_vision_requests.ahk", "8"))
