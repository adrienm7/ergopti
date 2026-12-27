; tests/unit/hotstrings/ui/test_menu_folder_names.ahk

; ==============================================================================
; MODULE: Hotstring Folders Of One Name
; DESCRIPTION:
; Two of the user's folders whose names differ by their capitals alone, which a
; case-sensitive disk allows: the menu lists both, in the order they were read,
; and that order is the same however many times the menu is drawn.
; ==============================================================================

#Requires AutoHotkey v2.0

_MFN_SameName() {
	Folder := () => Map("tomls", [], "subfolders", Map())
	Body() {
		for Names in [["Work", "work"], ["Home", "Work", "work"], ["WORK", "Work", "work"]] {
			Tree := Map(), Expected := _HUI_Join(Names, " ")
			for Name in Names
				Tree[Name] := Folder()
			loop 2 {
				Owned := [], Rows := []
				try {
					AssertTrue(_HS_RenderTree(Tree, Rows, Owned) == true)
					AssertExact(Expected, _HMX_Labels(Rows), "drawn " . A_Index)
				} finally _HS_PersonalReleaseMenus(Owned)
			}
		}
	}
	_HUI_With([[_HS_NodeTotal, (Node) => 0]], Body)
}
Test("personal hotstring menu: folders of one name keep the order they were read in (folders-of-one-name)", _MFN_SameName)
