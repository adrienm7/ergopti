; tests/unit/platform/system/test_game_chat_ports.ahk

; ==============================================================================
; MODULE: Game Chat Ports And Session End Tests
; DESCRIPTION:
; What platform/system/game_chat_ports.ahk and session_end_watch.ahk ask of
; Windows and answer their owners: which messages call back, which window frame
; and monitor cover are reported, what is bound and scheduled. The native
; boundary is recorded in a child process (fixtures/platform_child_ports.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_PGC_LockAndUnlockCallBack() {
	PlatformChildExpect("ports.ahk", "lock", "register Ptr own UInt 0 Int", "listen 0x2B1",
		"fired 0x2B1 6 returned <>", "callback", "fired 0x2B1 7 returned <>",
		"callback", "fired 0x2B1 8 returned <>", "fired 0x2B1 9 returned <>")
}
Test("game chat ports: a session lock and an unlock call back, other notices do not", _PGC_LockAndUnlockCallBack)

_PGC_RefusedLockWatchRaises() {
	PlatformChildExpect("ports.ahk", "lockrefused", "register Ptr own UInt 0 Int", "OSError 5 in GameChatPorts_WatchSessionLock WTSRegisterSessionNotification")
}
Test("game chat ports: a refused session notification raises and listens to nothing", _PGC_RefusedLockWatchRaises)

_PGC_SleepAndLockEndTheSession() {
	PlatformChildExpect("ports.ahk", "sessionend", "listen 0x218", "register Ptr own UInt 0 Int", "listen 0x2B1",
		"fired 0x218 3 returned <>", "callback", "fired 0x218 4 returned <>",
		"fired 0x218 5 returned <>", "fired 0x218 7 returned <>",
		"callback", "fired 0x2B1 7 returned <>")
}
Test("session end: a sleep and a lock call back, other power notices do not", _PGC_SleepAndLockEndTheSession)

_PGC_SleepIsWatchedWithoutTheLock() {
	PlatformChildExpect("ports.ahk", "sessionendnolock", "listen 0x218", "register Ptr own UInt 0 Int",
		"error SessionEnd A session lock is not watched: {1}. with-reason",
		"callback", "fired 0x218 4 returned <>")
}
Test("session end: a refused lock watch is logged and the sleep is still watched", _PGC_SleepIsWatchedWithoutTheLock)

_PGC_ScanCodeIsMappedOnTheLayout() {
	PlatformChildExpect("ports.ahk", "keys", "map UInt 57 UInt 1 Ptr 1234 UInt", "81")
}
Test("game chat ports: a scan code is mapped to a key on the given layout", _PGC_ScanCodeIsMappedOnTheLayout)

_PGC_ChordIsBoundUnderItsCriterionOnly() {
	PlatformChildExpect("ports.ahk", "chord", "hotif criterion", "hotkey SC138 & SC029 callback I2", "hotif global",
		"hotif criterion", "hotkey SC138 & SC002 refused I2", "hotif global", "raised")
}
Test("game chat ports: an AltGr chord is bound under its criterion, the global context restored",
	_PGC_ChordIsBoundUnderItsCriterionOnly)

_PGC_FrameOfALiveWindow() {
	PlatformChildExpect("ports.ahk", "frame", "0", "0", "0", "4 1 2 3 4", "4 1 2 3 4")
}
Test("game chat ports: a window frame, none for a gone or minimized window", _PGC_FrameOfALiveWindow)

_PGC_CoverNeedsEveryEdge() {
	PlatformChildExpect("ports.ahk", "covers",
		"monitor Ptr 5 UInt 2 Ptr", "info Ptr 9 Ptr 40 40", "covers 1",
		"monitor Ptr 5 UInt 2 Ptr", "info Ptr 9 Ptr 40 40", "covers 1",
		"monitor Ptr 5 UInt 2 Ptr", "info Ptr 9 Ptr 40 40", "covers 0",
		"monitor Ptr 5 UInt 2 Ptr", "info Ptr 9 Ptr 40 40", "covers 0",
		"monitor Ptr 5 UInt 2 Ptr", "info Ptr 9 Ptr 40 40", "covers 0",
		"monitor Ptr 5 UInt 2 Ptr", "info Ptr 9 Ptr 40 40", "covers 0")
}
Test("game chat ports: a window covers its monitor only when it reaches all four edges", _PGC_CoverNeedsEveryEdge)

_PGC_CoverIsFalseWithoutAMonitor() {
	PlatformChildExpect("ports.ahk", "coversfail", "covers 0", "monitor Ptr 5 UInt 2 Ptr", "covers 0", "monitor Ptr 5 UInt 2 Ptr", "info Ptr 9 Ptr 40 40", "covers 0")
}
Test("game chat ports: a missing window or monitor covers nothing", _PGC_CoverIsFalseWithoutAMonitor)

_PGC_LooksAreScheduledOnce() {
	PlatformChildExpect("ports.ahk", "timers", "timer fn -250", "timer fn -1", "timer fn -1", "timer fn -1", "timer fn 0",
		"activate ahk_id 42")
}
Test("game chat ports: a look runs once after at least 1 ms, a disarm cancels it", _PGC_LooksAreScheduledOnce)

_PGC_BadgeIsOneBanner() {
	PlatformChildExpect("ports.ahk", "badge", "nothing up", "banner new", "show chat 7", "show  0", "close", "show again 0")
}
Test("game chat ports: the chat badge is one banner, shown and taken down", _PGC_BadgeIsOneBanner)

_PGC_ReferenceIsCopiedAndReplaced() {
	PlatformChildExpect("ports.ahk", "save", "1", "new", "1", "newer")
}
Test("game chat ports: a chat reference is copied into a new folder and replaced", _PGC_ReferenceIsCopiedAndReplaced)
