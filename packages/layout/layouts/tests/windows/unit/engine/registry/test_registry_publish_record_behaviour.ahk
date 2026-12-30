; tests/unit/layouts/engine/registry/test_registry_publish_record_behaviour.ahk

; ==============================================================================
; MODULE: Download Rename Record Behavior Tests
; DESCRIPTION:
; The FILE_RENAME_INFO record a retired download hands Windows to publish its
; file: what it replaces, the name it gives and the length it announces.
; Wine reads the name up to its terminator, so only the record shows them.
; ==============================================================================

#Requires AutoHotkey v2.0





#Include ..\keylayout\custody_behaviour_support.ahk

; Runs Body() and returns the buffers it allocated.
_RPR_Allocated(Body) {
	Original := Buffer.Call, Had := Buffer.HasOwnProp("Call")
	Previous := Had ? Buffer.GetOwnPropDesc("Call") : 0
	Made := []
	Recording(Self, Params*) {
		Result := Original(Self, Params*)
		Made.Push(Result)
		return Result
	}
	Buffer.DefineProp("Call", {Call: Recording})
	try Body.Call()
	finally {
		if Had
			Buffer.DefineProp("Call", Previous)
		else
			Buffer.DeleteProp("Call")
	}
	return Made
}

_RPR_Record(Owner, Dir) {
	Destination := Dir . "published.keylayout", Records := 0, Given := ""
	Stand(Real, Target, Name) {
		Published := false, Given := Name
		Records := _RPR_Allocated(() => Published := Real(Target, Name))
		return Published
	}
	_RGC_Hooked(_LayoutRegistryDownloadPublishNative, Stand, () => AssertTrue(Owner.Publish(Destination)))
	AssertEqual(1, Records.Length, "one record is handed to Windows")
	Info := Records[1]
	NameOffset := A_PtrSize == 8 ? 20 : 12
	AssertEqual(1, NumGet(Info, 0, "UChar"), "an existing file is replaced")
	AssertContains(Given, "published.keylayout", "the destination asked for")
	AssertEqual(StrLen(Given) * 2, NumGet(Info, NameOffset - 4, "UInt"), "the announced length has no terminator")
	AssertEqual(NameOffset + StrLen(Given) * 2 + 2, Info.Size, "the record holds the name and its terminator")
	AssertEqual(Given, StrGet(Info.Ptr + NameOffset, "UTF-16"), "the destination, whole")
}
Test("layout registry publication: Windows is handed the exact destination and length", () => _RGC_WithOwner(_RPR_Record))
