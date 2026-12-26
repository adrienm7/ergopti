; tests/unit/gestures/adapters/test_touchpad_registry_ports.ahk

; ==============================================================================
; MODULE: Touchpad Registry Owner Port Tests
; DESCRIPTION:
; What gestures/adapters/touchpad_registry.ahk does through its own ports: the
; backup it creates and keeps, the values it writes and restores, what it logs
; and tells the user, and the private key of an isolated profile. The registry,
; the files and the device are recorders in a child process
; (fixtures/platform_child_touchpad_registry.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

; What the child says, run once per scenario and compared line by line.
_TRP_Expect(Scenario, Lines*) {
	PlatformChildExpect("touchpad_registry.ahk", Scenario, Lines*)
}

_TRP_Key() => TouchpadRegistryData()["key"]
_TRP_Total() => TouchpadRegistryData()["values"].Length
_TRP_Families() => TouchpadRegistryData()["factory_defaults"].Count

_TRP_BackupIsCreatedOnce() {
	Path := "C:\cfg\win\touchpad_registry_backup.txt"
	Probe := "probe Software\Microsoft\Windows\CurrentVersion\PrecisionTouchPad"
	Kept := "debug Keeping the touchpad backup of the values from before Ergopti's first write."
	Created := "error The touchpad backup '" . Path . "' could not be created."
	Refused(Why) => "error The touchpad values could not be backed up: " . Why . "."
	_TRP_Expect("backups", "path " . Path,
		Probe, "directory C:\cfg\win", "create " . Path,
		"info Backed up " . _TRP_Total() . " touchpad value(s) to '" . Path . "' before the first write.",
		"ensure 1", "absent 1", Kept, "ensure 1",
		Probe, "directory C:\cfg\win", "create " . Path, "ensure 1",
		Probe, "directory C:\cfg\win", "create " . Path,
		Refused("the backup header is not " . TouchpadRegistryBackupHeader()), "ensure 0",
		Probe, "directory D:\kept", "create D:\kept\backup.txt",
		"error The touchpad backup 'D:\kept\backup.txt' could not be created.", "ensure 0",
		Refused("key refused"), "ensure 0")
}
Test("touchpad registry ports: one backup, never an unprovable one (touchpad-ports)", _TRP_BackupIsCreatedOnce)

_TRP_ApplyWritesEveryValue() {
	Key := _TRP_Key(), Total := _TRP_Total()
	Start := "start gestures.touchpad Writing the Precision Touchpad gesture values…"
	Family := "write " . Key . " ThreeFingerSlideEnabled=65535"
	Up := "write " . Key . " ThreeFingerUp=65535"
	Path := "C:\cfg\win\touchpad_registry_backup.txt"
	_TRP_Expect("apply", Start, "probe " . SubStr(Key, StrLen("HKEY_CURRENT_USER\") + 1),
		"directory C:\cfg\win", "create " . Path,
		"info Backed up " . Total . " touchpad value(s) to '" . Path . "' before the first write.",
		Family, Up, "success " . Total . " touchpad value(s) written.", "apply 1",
		"writes " . Total . " deletes 0",
		Start, "debug Keeping the touchpad backup of the values from before Ergopti's first write.",
		Family, Up, "error 2 of " . Total . " touchpad value(s) could not be written.", "apply 0",
		"writes " . Total . " deletes 0",
		Start, "error The touchpad values could not be backed up: the backup header is not "
			. TouchpadRegistryBackupHeader() . ".",
		"error No touchpad value was written: the prior values are not backed up.", "apply 0",
		"writes 0 deletes 0")
}
Test("touchpad registry ports: apply writes every value after the backup (touchpad-ports)", _TRP_ApplyWritesEveryValue)

_TRP_RestoreSaysWhatItDid() {
	Key := _TRP_Key(), Total := _TRP_Total(), Families := _TRP_Families()
	Path := "C:\cfg\win\touchpad_registry_backup.txt"
	Start := "start gestures.touchpad Restoring the Windows touchpad gestures…"
	None := "info No touchpad backup: restoring the Windows factory defaults."
	From := "info Restoring the touchpad values backed up in '" . Path . "'."
	Factory := "write " . Key . " ThreeFingerSlideEnabled=1"
	Backed := "write " . Key . " ThreeFingerSlideEnabled=5"
	Defaults := "success " . Total . " touchpad value(s) reset to the Windows factory defaults."
	Restored := "success " . Total . " touchpad value(s) restored from the backup."
	Both := "writes 1 deletes " . (Total - 1)
	Reset := "writes " . Families . " deletes " . (Total - Families)
	_TRP_Expect("restore",
		Start, None, Factory, "restart with completion", Defaults, "restore factory_defaults", Reset,
		Start, From, Backed, "delete file " . Path, "restart 0", Restored, "restore restored", Both,
		"kept 0",
		Start, From, Backed,
		"error 2 of " . Total . " touchpad value(s) could not be restored; the backup is kept for a retry.",
		"restore failed", Both, "kept 1",
		Start, None, Factory,
		"error 2 of " . Total . " touchpad value(s) could not be reset to the Windows factory defaults.",
		"restore failed", Reset,
		Start, From, Backed, "delete file " . Path,
		"error The touchpad values were restored but the backup '" . Path . "' could not be removed.",
		"restore failed", Both,
		Start, From, Backed, "delete file " . Path, "restart 0",
		"error The touchpad values were restored but the touchpad could not be restarted; they apply at the next sign-in.",
		Restored, "restore restored", Both,
		Start, "error The touchpad backup could not be read: read refused. Nothing was changed.",
		"restore failed", "writes 0 deletes 0")
}
Test("touchpad registry ports: restore reports each path and failure (touchpad-ports)", _TRP_RestoreSaysWhatItDid)

_TRP_ClearTellsTheUser() {
	Restored := "text of notify.touchpad.restored"
	Factory := "text of notify.touchpad.factory_defaults"
	_TRP_Expect("clears",
		"notify " . Restored . " success", "result restored",
		"notify " . Factory . " success", "result factory_defaults",
		"result failed",
		"TypeError The touchpad clear requires its restore owner.",
		"ValueError Unknown touchpad restore result: other",
		"ValueError A clear to the system behavior requires its touchpad_restore port.",
		"ValueError A clear to the system behavior requires its touchpad_restore port.",
		"notify " . Restored . " success", "scope restored",
		"own notice " . Factory, "scope factory_defaults")
}
Test("touchpad registry ports: the clear tells which values came back (touchpad-ports)", _TRP_ClearTellsTheUser)

_TRP_IsolatedProfileUsesItsOwnKey() {
	Key := _TRP_Key(), Total := _TRP_Total(), Families := _TRP_Families()
	Path := "C:\smoke\touchpad_registry_private.txt"
	Skipped := "info Isolated profile: the touchpad device is not restarted."
	Header := TouchpadRegistryPrivateHeader()
	Lines := ["path <>", "skips 0", "path <>", "path <" . Path . ">", Skipped, "skips 1",
		Skipped, "once 1", "done 1", "skips 1", "ports 4",
		"ValueError The touchpad owner has no private port named format_disk.",
		"read 0", "directory C:\smoke", "delete 1", "directory C:\smoke", "write 1",
		"directory C:\smoke", "write 1",
		Header, "key " . Key, "values 2"]
	; The two stored values, in the file's order.
	Lines.Push("Extra dword 4294967295", "ThreeFingerSlideEnabled dword 3",
		"read 1 REG_DWORD 3", "directory C:\smoke", "delete 1", "directory C:\smoke", "delete 1",
		Header, "key " . Key, "values 1", "ThreeFingerSlideEnabled dword 3")
	Only := "The private touchpad key stands for " . Key . " only."
	Unwritten := "the private touchpad key '" . Path . "' could not be written."
	Lines.Push("error The private touchpad value Extra could not be written: " . Only . ".", "write 0",
		"error The private touchpad value Extra could not be deleted: " . Only . ".", "delete 0",
		"ValueError " . Only,
		"directory C:\smoke", "error The private touchpad value Extra could not be written: " . Unwritten, "write 0",
		"directory C:\smoke",
		"error The private touchpad value ThreeFingerSlideEnabled could not be deleted: " . Unwritten, "delete 0")
	Invalid := "ValueError the private touchpad key '" . Path . "' has no valid header"
	loop 4
		Lines.Push(Invalid)
	loop 6
		Lines.Push("ValueError malformed private touchpad key line 3")
	Note := "info Isolated profile: the touchpad values go to the private key '" . Path . "', never to the machine's."
	Lines.Push("read 4294967295 0", "---",
		"start gestures.touchpad Writing the Precision Touchpad gesture values…", Note,
		"directory C:\cfg\win", "create C:\cfg\win\touchpad_registry_backup.txt",
		"info Backed up " . Total . " touchpad value(s) to 'C:\cfg\win\touchpad_registry_backup.txt' before the first write.")
	loop Total
		Lines.Push("directory C:\smoke")
	Lines.Push("success " . Total . " touchpad value(s) written.", "apply 1",
		"start gestures.touchpad Restoring the Windows touchpad gestures…", Note,
		"info Restoring the touchpad values backed up in 'C:\cfg\win\touchpad_registry_backup.txt'.")
	loop Total
		Lines.Push("directory C:\smoke")
	Lines.Push("delete file C:\cfg\win\touchpad_registry_backup.txt", Skipped,
		"success " . Total . " touchpad value(s) restored from the backup.", "restore restored",
		"writes 0 deletes 0")
	_TRP_Expect("isolated", Lines*)
}
Test("touchpad registry ports: an isolated profile keeps to its private key (touchpad-ports)",
	_TRP_IsolatedProfileUsesItsOwnKey)
