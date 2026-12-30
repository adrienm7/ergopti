; tests/unit/metrics/engine/reader_edges/test_ledger_refusals.ahk

; ==============================================================================
; MODULE: Ledger Listing Refusal Tests
; DESCRIPTION:
; A device folder that exists but cannot be listed is a refusal with the number
; Windows gave, never an empty store: an empty one would discard a valid cache.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk

; Sets a folder's access list through an open handle, so that it can be put back
; after the access it takes away.
_RXL_Allow(Handle, Access) {
	Descriptor := 0
	AssertTrue(DllCall("Advapi32\ConvertStringSecurityDescriptorToSecurityDescriptorW",
		"Str", Access, "UInt", 1, "Ptr*", &Descriptor, "Ptr", 0))
	try AssertTrue(DllCall("Advapi32\SetKernelObjectSecurity", "Ptr", Handle, "UInt", 4, "Ptr", Descriptor))
	finally DllCall("Kernel32\LocalFree", "Ptr", Descriptor, "Ptr")
}

; Runs a body while nobody may list Folder.
_RXL_Denied(Folder, Body) {
	; READ_CONTROL | WRITE_DAC, shared with every reader, on a folder.
	Handle := DllCall("Kernel32\CreateFileW", "Str", Folder, "UInt", 0x60000, "UInt", 7, "Ptr", 0,
		"UInt", 3, "UInt", 0x02000000, "Ptr", 0, "Ptr")
	AssertTrue(Handle != -1, "the fixture opens its folder")
	try {
		_RXL_Allow(Handle, "D:(D;;0x1;;;WD)(A;;FA;;;WD)")
		Body.Call()
	} finally {
		try _RXL_Allow(Handle, "D:(A;OICI;FA;;;WD)")
		finally DllCall("Kernel32\CloseHandle", "Ptr", Handle)
	}
}

_RXL_Unlisted() {
	Root := _FSWL_Path() . "-unlisted\"
	DirCreate(Root . "by_device\desk")
	Refusal := ""
	List() {
		try Refusal := "listed " . KLR_ListLedgerPaths(Root).Length
		catch KLRLedgerListingError as Err
			Refusal := "refused " . Err.Number
	}
	try {
		_RXL_Denied(Root . "by_device", List)
		AssertEqual("refused 5", Refusal, "a folder nobody may list is not an empty one")
		List()
		AssertEqual("listed 0", Refusal, "once it may be listed, it holds no ledger")
	} finally DirDelete(RTrim(Root, "\"), true)
}
Test("Reader edges: a device folder that cannot be listed is refused (reader-edge-unlisted)", _RXL_Unlisted)
