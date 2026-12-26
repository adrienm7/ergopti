; tests/unit/layouts/engine/keylayout/custody_behaviour_support.ahk

; ==============================================================================
; MODULE: Download Custody Fixtures
; DESCRIPTION:
; A retired download owner on a real staged file, stand-ins around one native
; boundary at a time, and foreign handles, shared by the custody behavior tests.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A handle value no process owns: every native call on it is refused.
_RGC_BogusHandle() => 0xDEAD0

; Runs Body with Target replaced by Stand(Real, Args*); Real calls the original.
_RGC_Hooked(Target, Stand, Body) {
	Around(Self, Params*) => Stand.Call(Real, Params*)
	Real(Params*) {
		Target.DeleteProp("Call")
		try return Target.Call(Params*)
		finally Target.DefineProp("Call", {Call: Around})
	}
	Target.DefineProp("Call", {Call: Around})
	try Body.Call()
	finally Target.DeleteProp("Call")
}

; Runs Body(Owner, Dir) on a retired owner of Dir . "x.download", which must be
; removable again once Body returns.
_RGC_WithOwner(Body) {
	Dir := _CRB_TempDir()
	try {
		Owner := _LayoutRegistryDownload(Dir . "x.download")
		Owner.Retired := true
		try Body.Call(Owner, Dir)
		finally {
			AssertTrue(Owner.Remove(), "the fixture download retires")
			AssertFalse(FileReadActivityBusy(Owner.Path), "and releases its readers")
		}
	} finally DirDelete(Dir, true)
}

_RGC_OpenForeign(Path, Access, Sharing) => DllCall("kernel32\CreateFileW", "Str", Path,
	"UInt", Access, "UInt", Sharing, "Ptr", 0, "UInt", 3, "UInt", 0x80, "Ptr", 0, "Ptr")

_RGC_CloseForeign(Handle) => AssertTrue(DllCall("kernel32\CloseHandle", "Ptr", Handle, "Int") != 0)

_RGC_ActivityHandle(Slot) => _FileReadActivityState().owners[ObjPtr(Slot.Activity)].handle
