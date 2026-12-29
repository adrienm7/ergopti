; tests/unit/core/fs/edges/test_file_system_tables.ahk

; ==============================================================================
; MODULE: Tables Of The File System Adapter
; DESCRIPTION:
; The names under which the adapter offers its functions, and the statuses of a
; classified read, are a contract other modules look up by name: a name spelled
; otherwise is a method nobody finds. Read in the process itself, without the
; child of the fixture that records the same tables.
; ==============================================================================

#Requires AutoHotkey v2.0

_TFST_Names(Table) {
	Text := ""
	for Name, Fn in Table
		Text .= Name . "=" . Fn.Name . " "
	return RTrim(Text)
}

_TFST_PortableAndOwnerNames() {
	AssertEqual("append=FSAppend delete=FSDelete exists=FSExists read=FSRead write=FSWrite",
		_TFST_Names(ADAPTER_FILE_SYSTEM), "the portable port")
	AssertEqual("append=FSAppend configuration_ports=FSConfigurationPorts delete=FSDelete exists=FSExists "
		. "read=FSRead read_with_status=FSReadWithStatus write=FSWrite write_if_unchanged=FSWriteIfUnchanged "
		. "write_if_unchanged_admitted=FSWriteIfUnchangedAdmitted", _TFST_Names(FILE_SYSTEM_OWNER), "the owner")
}
Test("file system tables: each function is offered under its name (file-system-tables)", _TFST_PortableAndOwnerNames)

_TFST_Statuses() {
	AssertEqual("ok absent error", FS_STATUS_OK . " " . FS_STATUS_ABSENT . " " . FS_STATUS_ERROR)
	Dir := A_Temp . "\test_file_system_tables_" . A_TickCount . "_" . Random(1, 999999)
	DirCreate(Dir)
	try {
		FileAppend("x", Dir . "\here.txt", "UTF-8-RAW")
		AssertEqual("ok", FSReadWithStatus(Dir . "\here.txt")["status"], "a file read")
		AssertEqual("absent", FSReadWithStatus(Dir . "\gone.txt")["status"], "a file that is not there")
	} finally DirDelete(Dir, true)
}
Test("file system tables: a classified read says ok or absent in words (file-system-tables)", _TFST_Statuses)
