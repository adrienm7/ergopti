; tests/unit/onboarding/test_start_at_login_gaps.ahk

; ==============================================================================
; MODULE: Login Startup Edge Tests
; DESCRIPTION:
; Refusals of the login startup module that the ownership and conflict suites do
; not reach: malformed commands and approvals, sibling source proofs, isolated
; ports and a toggle that must fail. Temporary folders only.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; A private folder holding an inert script and interpreter; never run.
_SALG_WithFolder(Body) {
	static Serial := 0
	Folder := TestLongTemp() . '\ergopti-startup-gaps-' . A_ScriptHwnd . '-' . A_TickCount . '-' . ++Serial
	DirCreate(Folder)
	try {
		AssertTrue(FSWriteDurable(Folder . '\driver.ahk', '; inert'))
		AssertTrue(FSWriteDurable(Folder . '\host.exe', 'inert'))
		Body.Call(Folder)
	} finally DirDelete(Folder, true)
}





; =========================================
; =========================================
; ======= 2/ Commands and shortcuts =======
; =========================================
; =========================================

_SALG_Command(Folder) {
	Script := Folder . '\driver.ahk', Host := Folder . '\host.exe'
	for Bad in [2, -1, '1', 1.0]
		AssertThrows(StartupLaunchCommand.Bind(Bad, Script, Host), 'the launch mode is true or false')
	Source := StartupLaunchCommand(true, Script, Host)
	AssertEqual(Host, Source['target'])
	AssertEqual('"' . Script . '"', Source['arguments'])
	AssertEqual(Script, Source['script'])
	AssertEqual(1, Source['source'])
	Built := StartupLaunchCommand(false, Script, Host)
	AssertEqual(Script, Built['target'])
	AssertEqual('', Built['arguments'])
	AssertEqual(0, Built['source'])
	AssertThrows(StartupLaunchCommand.Bind(true, Folder . '\*.ahk', Host), 'a wildcard names no script')
	AssertThrows(StartupLaunchCommand.Bind(true, 'driver.ahk', Host), 'a relative path names no script')
}
Test('startup gaps: the launch command refuses a mode or path it cannot launch', _SALG_WithFolder.Bind(_SALG_Command))

_SALG_Created(Folder) {
	Link := Folder . '\mine.lnk'
	AssertTrue(SetStartupShortcut(true, Link, Folder . '\host.exe'))
	FileGetShortcut(Link, , &Directory, , &Description)
	AssertEqual(_StartupDirectoryPath(Folder), _StartupDirectoryPath(Directory), 'the target folder is the working folder')
	AssertEqual(Identifiers.ProductNames.ByName['app'], Description, 'Explorer names the application')
	DirCreate(Folder . '\elsewhere')
	AssertThrows(StartupShortcutOwned.Bind(Link, Folder . '\host.exe', '', Folder . '\elsewhere'),
		'another working folder is another command')
	AssertThrows(StartupShortcutOwned.Bind(Link, Folder . '\host.exe', '--other'), 'other arguments are another command')
	AssertThrows(StartupShortcutOwned.Bind(Link, Folder . '\driver.ahk'), 'another target is another command')
	AssertTrue(FileExist(Link))
}
Test('startup gaps: the created shortcut is named for the application and checked whole',
	_SALG_WithFolder.Bind(_SALG_Created))

_SALG_Targets(Folder) {
	Expected := Folder . '\host.exe'
	AssertTrue(_StartupShortcutTargetMatches(Expected, Expected))
	AssertFalse(_StartupShortcutTargetMatches(Folder . '\driver.ahk', Expected))
	AssertFalse(_StartupShortcutTargetMatches(Folder . '\gone.exe', Expected))
	AssertFalse(_StartupShortcutTargetMatches(Folder, Folder), 'a folder is never a launch target')
	AssertFalse(_StartupShortcutTargetMatches(Folder . '\*.exe', Expected))
	AssertFalse(_StartupShortcutTargetMatches('host.exe', Expected))
	AssertThrows(_StartupExecutablePath.Bind(Folder . '\*.exe'))
	AssertThrows(_StartupExecutablePath.Bind(Folder . '\h?st.exe'))
	AssertThrows(_StartupExecutablePath.Bind(Folder . '\gone.exe'))
}
Test('startup gaps: only an existing single file matches a launch target', _SALG_WithFolder.Bind(_SALG_Targets))

_SALG_Approval() {
	AssertTrue(StartupApprovalEnabled('060000000000000000000000'))
	AssertTrue(StartupApprovalEnabled('06AbCdEf0000000000000000'))
	for Bad in ['02', '02000000000000000000000', '0200000000000000000000000', '02000000000000000000000g', 2,
		'080000000000000000000000', '000000000000000000000000']
		AssertThrows(StartupApprovalEnabled.Bind(Bad), 'an unknown approval is not guessed: ' . Bad)
}
Test('startup gaps: an approval value is read only when well formed and known', _SALG_Approval)

_SALG_LinkName() {
	Name := StartupLinkName()
	AssertTrue(RegExMatch(Name, '\.lnk$'))
	AssertEqual(SubStr(Identifiers.App.EXE, 1, -4) . '.lnk', Name)
}
Test('startup gaps: the shortcut takes the executable name', _SALG_LinkName)





; =======================================
; =======================================
; ======= 3/ Sibling source proof =======
; =======================================
; =======================================

; The three sources of a sibling product checkout, served from memory.
_SALG_Sources() {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO
	Entry := '#Requires Autohotkey v2.0+`n#Include core/lifecycle/engine/bundle.ahk`n#Include updater/updater.ahk`n'
	Bundle := 'global BUNDLE_VERSION := "__BUNDLE_VERSION__"`n'
	Defaults := '{"github":{"owner":"' . UPDATER_GH_OWNER . '","repo":"' . UPDATER_GH_REPO . '"}}'
	return Map('entry', Entry, 'bundle', Bundle, 'defaults', Defaults)
}

_SALG_Identity(Script, Sources) {
	Read(Path, Limit) {
		AssertEqual(1048576, Limit, 'every source read is bounded')
		if InStr(Path, 'defaults.json')
			return Sources['defaults']
		return InStr(Path, 'bundle.ahk') ? Sources['bundle'] : Sources['entry']
	}
	return _StartupOtherSourceIdentity(Script, Read)
}

_SALG_Identify(Folder) {
	Script := Folder . '\' . Identifiers.App.AHK
	AssertTrue(FSWriteDurable(Script, '; inert'))
	AssertTrue(_SALG_Identity(Script, _SALG_Sources()), 'a complete sibling checkout is recognised')
	AssertFalse(_SALG_Identity(Folder . '\driver.ahk', _SALG_Sources()), 'another file name is not the driver')
	AssertFalse(_SALG_Identity(Folder . '\gone\' . Identifiers.App.AHK, _SALG_Sources()))
	AssertFalse(_SALG_Identity(Identifiers.App.AHK, _SALG_Sources()), 'a relative script proves nothing')
	for Key in ['entry', 'bundle', 'defaults'] {
		Sources := _SALG_Sources()
		Sources[Key] := false
		AssertFalse(_SALG_Identity(Script, Sources), 'an unreadable ' . Key . ' proves nothing')
	}
	for Line in ['#Requires Autohotkey v2.0+', '#Include core/lifecycle/engine/bundle.ahk', '#Include updater/updater.ahk'] {
		Sources := _SALG_Sources()
		Sources['entry'] := StrReplace(Sources['entry'], Line, '; ' . Line)
		AssertFalse(_SALG_Identity(Script, Sources), 'the entry must hold ' . Line)
	}
	Sources := _SALG_Sources()
	Sources['bundle'] := 'global BUNDLE_VERSION := "1.2.3"`n'
	AssertFalse(_SALG_Identity(Script, Sources), 'a built version is not a source checkout')
	for Json in ['not json', '[]', '{}', '{"github":[]}', '{"github":{}}'] {
		Sources := _SALG_Sources()
		Sources['defaults'] := Json
		AssertFalse(_SALG_Identity(Script, Sources), 'no identity in ' . Json)
	}
}
Test('startup gaps: a sibling source is recognised only when every proof holds', _SALG_WithFolder.Bind(_SALG_Identify))





; ===================================
; ===================================
; ======= 4/ Ports and toggle =======
; ===================================
; ===================================

_SALG_Ports(Folder) {
	global _DriverStartupSmokeDir
	Had := IsSet(_DriverStartupSmokeDir) ? [_DriverStartupSmokeDir] : []
	try {
		_DriverStartupSmokeDir := Folder
		AssertThrows(_StartAtLoginIsolate.Bind({ Folder: A_Startup }), 'both ports are required')
		AssertThrows(_StartAtLoginIsolate.Bind({ Approval: _StartupReadApproval }))
		Given := { Folder: A_Startup, Approval: _StartupReadApproval }
		Ports := _StartAtLoginIsolate(Given)
		AssertEqual(Folder . '\startup_private', Ports.Folder)
		AssertEqual('', Ports.Approval.Call('any.lnk'))
		AssertFalse(DirExist(Ports.Folder), 'a read creates nothing')
		_StartAtLoginIsolate(Given, true)
		AssertTrue(DirExist(Ports.Folder), 'a write prepares the private folder')
		_DriverStartupSmokeDir := ''
		AssertTrue(_StartAtLoginIsolate(Given) == Given, 'a real profile keeps its ports')
		AssertEqual('', StartAtLoginPrivateFolder())
	} finally _DriverStartupSmokeDir := Had.Length ? Had[1] : unset
}
Test('startup gaps: an isolated profile swaps both ports and only a write creates its folder',
	_SALG_WithFolder.Bind(_SALG_Ports))

; A foreign shortcut under the driver's own name: the toggle refuses, says so
; and leaves it.
_SALG_ForeignLink(Folder) {
	global _DriverStartupSmokeDir
	Had := IsSet(_DriverStartupSmokeDir) ? [_DriverStartupSmokeDir] : []
	Notices := [], Rebuilt := [], Sent := []
	try {
		_DriverStartupSmokeDir := Folder
		Private := StartAtLoginPrivateFolder()
		DirCreate(Private)
		Link := Private . '\' . StartupLinkName()
		FileCreateShortcut(Folder . '\host.exe', Link, Folder)
		Before := FSReadBytesStrict(Link)
		Result := StartAtLoginToggle(() => Rebuilt.Push(1), (Args*) => Notices.Push(Args), (*) => Sent.Push(1))
		AssertEqual(0, Result)
		AssertEqual(1, Notices.Length)
		AssertEqual(t('dialog.start_at_login.failed'), Notices[1][1])
		AssertEqual(t('menu.global.start_at_login'), Notices[1][2])
		AssertEqual('Icon!', Notices[1][3])
		AssertEqual(0, Rebuilt.Length)
		AssertEqual(0, Sent.Length, 'no state change is announced')
		AssertEqual(CryptoSha256Bytes(Before), CryptoSha256Bytes(FSReadBytesStrict(Link)))
		AssertFalse(StartAtLoginEnabled())
	} finally _DriverStartupSmokeDir := Had.Length ? Had[1] : unset
}
Test('startup gaps: a foreign shortcut under our name fails the toggle and stays',
	_SALG_WithFolder.Bind(_SALG_ForeignLink))

_SALG_Failure() {
	Notices := []
	_StartAtLoginReportFailure(StartupApprovalPending('x'), (Args*) => Notices.Push(Args))
	_StartAtLoginReportFailure(Error('x'), (Args*) => Notices.Push(Args))
	AssertEqual(t('dialog.start_at_login.approval'), Notices[1][1])
	AssertEqual('Iconi', Notices[1][3])
	AssertEqual(t('dialog.start_at_login.failed'), Notices[2][1])
	AssertEqual('Icon!', Notices[2][3])
}
Test('startup gaps: an approval to give is information, anything else a failure', _SALG_Failure)

; The message is what the toggle's failure log shows the user.
_SALG_UnresolvedReason(Folder) {
	Link := Folder . '\mine.lnk'
	AssertTrue(SetStartupShortcut(true, Link, Folder . '\host.exe'))
	Said := ''
	try StartupShortcutOwned(Link, Folder . '\gone.exe')
	catch as Err
		Said := Err.Message
	AssertContains(Said, 'cannot be resolved', 'a missing executable is named as the reason')
}
Test('startup gaps: a missing executable is refused with its reason', _SALG_WithFolder.Bind(_SALG_UnresolvedReason))
