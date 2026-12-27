; tests/unit/onboarding/test_start_at_login_toggle.ahk

; ==============================================================================
; MODULE: Login Startup Toggle Tests
; DESCRIPTION:
; The start at login switch of the menu, run whole in a private child: what it
; creates, announces and refuses when another program, another checkout or
; Windows itself undoes the change.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\fixtures\onboarding\onboarding_child.ahk

_SALT_Expect(Mode, Lines, Fixture := "start_at_login_body.ahk") {
	AssertEqual(OnboardingChildLines(Lines), OnboardingChildRun("onboarding\engine\start_at_login.ahk", Fixture, Mode), Mode)
}

_SALT_Private() => "info Startup: Isolated profile: the login startup shortcut goes to the private folder "
	. "'<folder>\profile\startup_private', never to the user's Startup folder."

; What a toggle that failed says, after the folder it reached.
_SALT_Failed(Reason) => "error Startup: Startup setting could not be changed: " . Reason . ".`n"
	. "told <dialog.start_at_login.failed> <menu.global.start_at_login> Icon!"

_SALT_Cycle() {
	_SALT_Expect("Cycle", [_SALT_Private(), "menu rebuilt", "notified 1", "first: changed=1 shortcuts=1 enabled=1",
		_SALT_Private(), "menu rebuilt", "notified 0", "second: changed=1 shortcuts=0 enabled=0"])
}
Test("startup toggle: on creates the shortcut, off removes it, each announced once (startup-toggle)", _SALT_Cycle)

_SALT_Undone() {
	_SALT_Expect("Undone", [_SALT_Private(), "opened ms-settings:startupapps",
		"info Startup: Startup waits for the user's approval in Startup Apps.",
		"told <dialog.start_at_login.approval> <menu.global.start_at_login> Iconi",
		"removed at once: changed=0 shortcuts=0 enabled=0",
		_SALT_Private(), _SALT_Failed("Windows did not confirm the requested startup state"),
		"removed after: changed=0 shortcuts=0 enabled=0",
		_SALT_Private(), _SALT_Failed("Startup shortcut change was not confirmed"),
		"restored: changed=0 shortcuts=1 enabled=1",
		_SALT_Private(), _SALT_Failed("Startup shortcut removal was not confirmed"),
		"still there: changed=0 shortcuts=1 enabled=1"])
}
Test("startup toggle: a change something undoes is never announced as done (startup-toggle)", _SALT_Undone)

_SALT_Silent() {
	_SALT_Expect("Silent", [_SALT_Private(), _SALT_Failed("Startup shortcut creation was not confirmed"),
		"nothing created: changed=0 shortcuts=0 enabled=0"], "start_at_login_silent_body.ahk")
}
Test("startup toggle: a shortcut that never appears is a failure (startup-toggle)", _SALT_Silent)

_SALT_Conflict() {
	_SALT_Expect("Conflict", ["available=1", "available=0", _SALT_Private(),
		_SALT_Failed("Another startup command is configured"), "conflict: changed=0 shortcuts=1 enabled=0"])
}
Test("startup toggle: an installed build yields to the checkout already started at login (startup-toggle)",
	_SALT_Conflict)

_SALT_Approval() {
	Key := "read HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder | "
	_SALT_Expect("Approval", [Key . "Known.lnk", "known=030000000000000000000000", Key . "New.lnk", "unknown=."])
}
Test("startup toggle: Windows' approval is read under the shortcut's own name (startup-toggle)", _SALT_Approval)
