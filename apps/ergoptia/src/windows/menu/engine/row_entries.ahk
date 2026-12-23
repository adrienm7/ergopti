; menu/engine/row_entries.ahk

; ==============================================================================
; MODULE: Menu Row Entries (Windows)
; DESCRIPTION:
; The AutoHotkey port of _shared/menu/engine/rows/row_entries.lua: the stable key of
; a tray row drawn once per entry (one hotstring category, one prompt profile,
; one custom symbol). A provider marks the row it draws for an entry; a menu
; item reference (item_ref.ahk) then names that row, or a row of its submenu,
; as « <menu_key>/<row>@<entry> ».
;
; FEATURES & RATIONALE:
; 1. Only a key that survives a restart and a translation is an entry: an id or
;    a file name, never a label or a position.
; 2. The mark follows the native menu: a row that opens a submenu leaves it on
;    that Menu, a row that runs leaves it on its registration, so a rebuilt tray
;    never reads a retired one's.
; ==============================================================================

#Requires AutoHotkey v2.0

; What separates the entry of a row from the entry of a row of its submenu.
global MENU_ROW_ENTRY_SEPARATOR := "/"

; The entry of each leaf the tray registered, by native item id: Token, Entry.
global _MenuRowEntryLeaves := Map()

/**
 * One entry: Key as a reference spells it, Switches whether a click switches it on
 * or off, and List the « menu_key/list_id » that names a row with no declaration
 * of its own.
 */
class MenuRowEntry {
	__New(Key, Switches) {
		if !(Key is String) || Key == ""
			throw ValueError("A menu row entry needs its stable key.", -2)
		this.Key := MenuRowEntry_Spell(Key)
		this.Switches := Switches
		this.List := ""
	}
}

; A key with the characters a reference may hold, any other UTF-8 byte as %XX.
MenuRowEntry_Spell(Key) {
	Size := StrPut(Key, "UTF-8") - 1
	Bytes := Buffer(Size + 1)
	StrPut(Key, Bytes, "UTF-8")
	Out := ""
	loop Size {
		Byte := NumGet(Bytes, A_Index - 1, "UChar")
		Out .= RegExMatch(Chr(Byte), "^[A-Za-z0-9_.\-]$") ? Chr(Byte) : Format("%{:02X}", Byte)
	}
	return Out
}

/**
 * Marks a provider row as the one drawn for an entry.
 * @param {Map} Row
 * @param {String} Key The entry's stable key.
 * @returns {Map} The same row.
 */
MenuRowEntry_Mark(Row, Key) {
	Row["entry"] := MenuRowEntry(Key, false)
	return Row
}

; Marks the row whose click switches an entry on or off. @returns {Map} The same row.
MenuRowEntry_Switch(Row, Key) {
	Row["entry"] := MenuRowEntry(Key, true)
	return Row
}

; Names the entries of a declared list, nested rows included, after the list.
MenuRowEntry_NameList(Rows, Base) {
	if !(Rows is Array)
		return
	for Row in Rows {
		if !(Row is Map)
			continue
		if Row.Has("entry") && Row["entry"].List == ""
			Row["entry"].List := Base
		if Row.Has("items")
			MenuRowEntry_NameList(Row["items"], Base)
	}
}

; Leaves a drawn row's entry on the submenu it opens.
MenuRowEntry_NoteSubmenu(NativeMenu, Row) {
	if Row.Has("entry")
		Object.Prototype.DefineProp.Call(NativeMenu, "_ErgoptiRowEntry", {Value: Row["entry"]})
}

; Leaves a drawn row's entry on the item just registered in a menu.
MenuRowEntry_NoteLeaf(NativeMenu, Row) {
	global _MenuRowEntryLeaves, _MenuDispatchTokens, _MenuDispatchTokenCounter
	if !Row.Has("entry")
		return
	ItemId := _MenuItemIdAtPosition(NativeMenu, _MenuItemCount(NativeMenu) - 1)
	; A caption the menu already held was updated in place: the last item is another row's.
	if ItemId && _MenuDispatchTokens.Get(ItemId, 0) == _MenuDispatchTokenCounter
		_MenuRowEntryLeaves[ItemId] := {Token: _MenuDispatchTokenCounter, Entry: Row["entry"]}
}

; @returns {MenuRowEntry|Integer} The entry of a leaf the tray holds now, or 0.
MenuRowEntry_OfLeaf(ItemId) {
	global _MenuRowEntryLeaves, _MenuDispatchTokens
	if !_MenuRowEntryLeaves.Has(ItemId)
		return 0
	Noted := _MenuRowEntryLeaves[ItemId]
	return Noted.Token == _MenuDispatchTokens.Get(ItemId, 0) ? Noted.Entry : 0
}

; @returns {MenuRowEntry|Integer} The entry of the row that opens a submenu, or 0.
MenuRowEntry_OfSubmenu(Handle) {
	NativeMenu := MenuFromHandle(Handle)
	return NativeMenu is Menu && Object.Prototype.HasOwnProp.Call(NativeMenu, "_ErgoptiRowEntry")
		? NativeMenu._ErgoptiRowEntry : 0
}

; The entry path of a row: the entries of the rows above it, then its own.
MenuRowEntry_Path(Parent, Entry) {
	global MENU_ROW_ENTRY_SEPARATOR
	if !(Entry is MenuRowEntry)
		return Parent
	return Parent == "" ? Entry.Key : Parent . MENU_ROW_ENTRY_SEPARATOR . Entry.Key
}

; Forgets the leaves of a retired tray.
MenuRowEntry_Clear() {
	global _MenuRowEntryLeaves
	_MenuRowEntryLeaves := Map()
}
