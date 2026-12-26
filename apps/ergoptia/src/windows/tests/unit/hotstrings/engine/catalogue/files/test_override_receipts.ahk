; tests/unit/hotstrings/engine/catalogue/files/test_override_receipts.ahk

; ==============================================================================
; MODULE: Settings and the File They Were Read From
; DESCRIPTION:
; Settings remember the exact file they came from. A save goes through only
; while the settings, the file, its place and the right to write are the ones
; the change started with.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Origin =======
; =========================
; =========================

_ORR_Origin() {
	Image(Status, Content) => Map("status", Status, "content", Content)
	Owner := Map(), Receipt := _HotstringsOverrideBindSource(Owner, "C:\a.toml", Image(FS_STATUS_OK, "x"))
	AssertTrue(_HotstringsOverrideSourceFor(Owner, "C:\a.toml") == Receipt)
	AssertExact(FS_STATUS_OK . " x 2", Receipt.Source["status"] . " " . Receipt.Source["content"] . " " . Receipt.Source.Count)
	AssertExact(FS_STATUS_ABSENT, _HotstringsOverrideBindSource(Map(), "C:\a.toml", Image(FS_STATUS_ABSENT, "")).Source["status"])
	Bind(Holder, Source, *) => _HotstringsOverrideBindSource(Holder, "C:\a.toml", Source)
	for Args in [[0, Image(FS_STATUS_OK, "x")], [Map(), 0], [Map(), Image(FS_STATUS_ERROR, "")], [Map(), Image(FS_STATUS_OK, 5)], [Map(), Map("status", FS_STATUS_OK)], [Map(), Map("content", "x")]]
		AssertExact("ValueError: An override source receipt requires an exact classified image.", _EXP_Answer(Bind.Bind(Args*)), "image " . A_Index)
	Named(Value) {
		Other := Map()
		Other.DefineProp("_HotstringsSourceReceipt", { Value: Value })
		return Other
	}
	Computed := Map()
	Computed.DefineProp("_HotstringsSourceReceipt", { Get: (*) => Receipt })
	Of(Other, Fields*) {
		Made := { MapIdentity: ObjPtr(Other), PathKey: Receipt.PathKey, Source: Map() }
		loop Fields.Length // 2
			Made.%Fields[2 * A_Index - 1]% := Fields[2 * A_Index]
		Other.DefineProp("_HotstringsSourceReceipt", { Value: Made })
		return Other
	}
	Without(Name) {
		Other := Of(Map())
		Other._HotstringsSourceReceipt.DeleteProp(Name)
		return Other
	}
	AssertTrue(IsObject(_HotstringsOverrideSourceFor(Of(Map()), "C:\a.toml")))
	for Wrong in [0, "x", Map(), [], Owner.Clone(), Named(5), Named(Receipt), Computed, Of(Map(), "MapIdentity", 1), Of(Map(), "PathKey", "other"), Of(Map(), "Source", 5),
		Without("MapIdentity"), Without("PathKey"), Without("Source")]
		AssertExact("0", String(_HotstringsOverrideSourceFor(Wrong, "C:\a.toml")), "no origin " . A_Index)
	AssertEqual(0, _HotstringsOverrideSourceFor(Owner, "C:\b.toml"), "another file")
}
Test("override origin: only settings read from this file have one (override-receipts)", _ORR_Origin)

_ORR_Current() {
	Body(Path, Logged) {
		global _HotstringsOverrides, _HotstringsOverridesPath
		Mine := _HotstringsOverrides, Receipt := _HotstringsOverrideSourceFor(Mine, Path), Other := _ParseOverrides(Path)
		Fresh := _HotstringsOverrideSourceFor(Other, Path)
		Memory(Args*) => _HotstringsOverrideCommitMemoryCurrent(Args*) ? 1 : 0
		AssertEqual(1, Memory(Mine, Receipt, Path, true))
		AssertEqual(0, Memory(Mine, Fresh, Path, false), "the origin of other settings")
		AssertEqual(0, Memory(Other, Fresh, Path, true), "settings that are not in use")
		AssertEqual(1, Memory(Other, Fresh, Path, false))
		Lease := _ConfigWriteLeaseTryAcquire(Path, "probe")
		AssertEqual("100", Memory(Mine, Receipt, Path, true, Lease) . Memory(Mine, Receipt, Path, true, "x") . Memory(Mine, Receipt, Path, true, 5))
		Swap(*) {
			global _HotstringsOverrides
			_HotstringsOverrides := Other
			return 1
		}
		AssertEqual(0, _HUI_With([[_HotstringsAuthorizeOverrideCommit, Swap]], () => Memory(Mine, Receipt, Path, true, Lease)), "the settings changed meanwhile")
		_HotstringsOverrides := Mine
		Rebind(*) => (_HotstringsOverrideBindSource(Mine, Path, Receipt.Source), 1)
		AssertEqual(0, _HUI_With([[_HotstringsAuthorizeOverrideCommit, Rebind]], () => Memory(Mine, Receipt, Path, false, Lease)), "read again meanwhile")
		Mine.DefineProp("_HotstringsSourceReceipt", { Value: Receipt })
		_ConfigWriteLeaseRelease(Lease)
		AssertEqual(0, Memory(Mine, Receipt, Path, true, Lease), "a right given back")
		Source(Allow, Asked, Live, ReadPath*) => _HotstringsOverrideCommitSourceCurrent(Mine, Receipt, Path, Allow, Asked, Live, ReadPath*) ? 1 : 0
		AssertEqual("1111", Source(0, false, true) . Source((*) => 1, true, true) . Source((*) => 0, false, true) . Source(0, false, true, Path))
		AssertEqual("0000", Source((*) => 0, true, true) . Source((*) => "1", true, true) . Source(5, true, true) . Source(0, false, true, Path . ".none"))
		AssertEqual(0, Source((*) => Swap(), true, true))
		AssertEqual(0, Source(0, false, true), "settings no longer in use")
		_HotstringsOverrides := Mine
		_ORL_Write(Path, "changed")
		AssertEqual(0, Source(0, false, true), "a file changed by hand")
	}
	_ORL_With("[rolls]`npriority = 1`n", Body)
}
Test("override origin: a save needs the same settings, file and right (override-receipts)", _ORR_Current)

; The last look at the written copy before it takes the place of the file.
_ORR_Preflight() {
	Body(Path, Logged) {
		Expected := { Source: FSReadWithStatus(Path) }, Steps := []
		Check(Read, Admit, Content := "Text", Target := Path) {
			Steps.Length := 0
			return _HUI_With([[_FSRewind, (Handle) => Steps.Push("rewind " . Handle)], [_FSReadUtf8ExactHandle, (Args*) => (Steps.Push(_HUI_Join(Args)), Read)],
				[_FSSourceIsUnchanged, (File, Source) => File == Path && Source == Expected.Source]],
				() => _HotstringsOverrideHeldPreflight({ handle: 7 }, Target, Content, Expected, () => Admit)) . " " . _HUI_Join(Steps, ",")
		}
		AssertExact("1 rewind 7,7|0|0", Check("Text", 1))
		AssertExact("0 ", Check("Text", 0))
		AssertExact("0 rewind 7,7|0|0", Check("text", 1), "another text")
		AssertExact("0 rewind 7,7|0|0", Check(0, 1, "0"), "nothing read")
		AssertExact("0 rewind 7,7|0|0", Check("Text", 1, , Path . ".none"))
		State := { handle: -1 }
		AssertExact("9 9", _HUI_With([[_FSCreateHeldStage, (Folder, Name, Attributes) => Folder == 3 && Name == "n" && Attributes == 0 ? 9 : 0]],
			() => _HotstringsOverrideCreateHeldStage(State, 3, "n", 0)) . " " . State.handle)
	}
	_ORL_With("[rolls]`n", Body)
}
Test("override origin: the written copy is read again before it is used (override-receipts)", _ORR_Preflight)
