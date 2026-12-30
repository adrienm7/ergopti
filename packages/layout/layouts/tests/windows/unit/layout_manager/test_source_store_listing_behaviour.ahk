; tests/unit/layouts/layout_manager/test_source_store_listing_behaviour.ahk

; ==============================================================================
; MODULE: Saved Source Listing Behavior Tests
; DESCRIPTION:
; Which files of the folder of saved layout sources are listed, on the real
; disk (layouts/ui/layout_manager/source_store.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0





_LSL_Listing() {
	Dir := _CRB_TempDir()
	try {
		List := _SourceStore_DiskPorts()["list"]
		AssertEqual(0, List.Call(Dir).Length, "an empty folder holds no source")
		AssertEqual(0, List.Call(Dir . "absent\").Length, "a folder that does not exist holds none")
		FileAppend("a", Dir . "first.toml")
		FileAppend("b", Dir . "second.toml")
		FileAppend("c", Dir . "notes.txt")
		DirCreate(Dir . "folder.toml")
		Found := Map()
		for Name in List.Call(Dir)
			Found[Name] := true
		AssertEqual(2, Found.Count, "only the .toml files are sources")
		AssertTrue(Found.Has("first.toml") && Found.Has("second.toml"), "by their file names")
	} finally DirDelete(Dir, true)
}
Test("layout source store behavior: the saved sources are the folder's .toml files", _LSL_Listing)
