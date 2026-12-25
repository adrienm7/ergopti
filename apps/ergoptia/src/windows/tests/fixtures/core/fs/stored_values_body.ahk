; tests/fixtures/core/fs/stored_values_body.ahk

; ==============================================================================
; MODULE: Stored Values
; DESCRIPTION:
; Writes, reads, lists and clears the values kept by the driver, in the registry
; then in the private file of a trial run, over stand-ins of both. Each call is
; refused or raises in turn. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

global _DriverStartupSmokeDir := ""
AppDirsFolderName() => "App"
class Kept {
	static Values := Map(), File := "", Written := ""
}
Base(Path) => StrReplace(Path, "HKCU\Software\App\Storage", "BASE")
Reg_WriteString(Path, Name, Text) => (Done := Story.Ask("write", 1, Base(Path) . "," . Name . "," . Text), Done ? Kept.Values[Name] := Text : 0, Done)
Reg_TryRead(Path, Name, &Text) => (Found := Story.Ask("try", Kept.Values.Has(Name), Base(Path) . "," . Name), Text := Found ? Kept.Values[Name] : "", Found)
RegRead(Path, Name) => Story.Ask("read", Kept.Values.Has(Name) ? Kept.Values[Name] : OSError(2), Base(Path) . "," . Name)
Reg_DeleteValue(Path, Name) => Story.Ask("delete", 1, Base(Path) . "," . Name)
Reg_TryEnumValueNames(Path, &Names) {
	Done := Story.Ask("list", 1, Base(Path)), Names := []
	for Name in Kept.Values
		Names.Push(Name)
	return Done
}
FSStrictExists(Path) => Story.Ask("exists", Kept.File != "", Path)
FSReadStrict(Path) => Story.Ask("load", Kept.File, Path)
FSEnsureDirectoryStrict(Path) => Story.Ask("folder", 1, Path)
FSWriteDurable(Path, Text) => (Done := Story.Ask("save", 1, Path . "," . StrReplace(Text, "`n", "\n")), Done ? Kept.File := Text : 0, Done)
#Include ..\..\..\..\core\text\engine\json.ahk
#Include ..\..\..\..\core\fs\adapters\storage.ahk

Shown(Value) {
	Text := ""
	if Value is Array {
		for Item in Value
			Text .= (A_Index > 1 ? " " : "") . Shown(Item)
		return "[" . Text . "]"
	}
	if Value is Map {
		for Name, Item in Value
			Text .= (A_Index > 1 ? " " : "") . Name . "=" . Shown(Item)
		return "{" . Text . "}"
	}
	if IsObject(Value)
		return Type(Value) . (Value.HasOwnProp("Ok") ? " " . Value.Ok . (Value.HasOwnProp("Value") ? " " . Shown(Value.Value) : "") : "")
	return Value is String ? "'" . Whole(Value) . "'" : Type(Value) . " " . Value
}
; A text with the character that ends a text for Windows made visible.
Whole(Text) {
	Result := ""
	Loop StrLen(Text)
		Code := NumGet(StrPtr(Text), (A_Index - 1) * 2, "UShort"), Result .= Code ? Chr(Code) : "<0>"
	return Result
}
Fresh(Private) {
	global _DriverStartupSmokeDir := Private ? "T:\trial" : ""
	Kept.Values := Map(), Kept.File := ""
}
Run(Label, Work, Said := 0, Every := false, Private := false) {
	Before() => (Fresh(Private), Shown(Work()))
	Every ? Story.Each(Label, Before, Said) : Story.One(Label, Before, Said)
}
; A text that holds the character that ends a text for Windows.
Cut := "a" . Chr(0) . "b"
class Thing {
}
Deep(Levels) {
	Value := []
	Loop Levels - 1
		Value := [Value]
	return Value
}
Cycle() {
	Value := Map(), Value["me"] := [Value]
	return Value
}

; A value put, then read again.
Values := Map("a text", "é b", "nothing", "", "a text cut", Cut, "a number", 5, "a negative", -5, "a real", 1.5, "a list", [1, "x", 2.5, ["y"]], "an object", Map("k", "v", "n", Map("z", 1)), "an empty list", [], "an empty object", Map(), "a list of objects", [Map("a", 1), Map("b", 2)], "a thing", Thing(), "a thing in a list", [Thing()], "a key that is a number", Map(5, 1), "a cycle", Cycle(), "a value twice", (Twice := [1], [Twice, Twice]), "as deep as may be", Deep(JSON_MAX_NESTING_DEPTH), "too deep", Deep(JSON_MAX_NESTING_DEPTH + 1), "a cut text in a list", [Cut])
for Name, Value in Values {
	Run("put " . Name, Round1.Bind(Value)), Run("put " . Name . " in private", Round1.Bind(Value), , , true)
	Run("encode " . Name, ((Item) => StrReplace(StrReplace(_ST_EncodeValue(Item), "[[[[", "<<"), "]]]]", ">>")).Bind(Value))
}
Round1(Value) => (Done := ST_Set("k", Value), Back := ST_Get("k", "default"), Story.Trace := RegExReplace(Story.Trace, "(\[){20,}(\]){20,}", "[deep]"), Told := StrReplace(StrReplace(Shown(Back), "[[[[", ""), "]]]]", ""), Done . " " . Told . " " . ST_Has("k"))
for Name, Key in Map("a number", 7, "a real", 1.5, "nothing", "", "a cut text", Cut, "a list", [1])
	Run("under " . Name, Under.Bind(Key)), Run("under " . Name . " in private", Under.Bind(Key), , , true)
Under(Key) => [ST_Set(Key, "v"), ST_Get(Key, "default"), ST_Has(Key), ST_Delete(Key)]
for Private in [false, true] {
	Where := Private ? " in private" : ""
	Run("put" . Where, () => ST_Set("k", "v"), , true, Private), Run("get nothing" . Where, () => ST_Get("k", "default"), , true, Private), Run("has nothing" . Where, () => ST_Has("k"), , true, Private), Run("exact nothing" . Where, () => ST_ReadExact("k"), , true, Private), Run("delete nothing" . Where, () => ST_Delete("k"), , true, Private)
	Run("get" . Where, () => (Filled(), ST_Get("k", "default")), , true, Private), Run("has" . Where, () => (Filled(), ST_Has("k")), , true, Private), Run("exact" . Where, () => (Filled(), ST_ReadExact("k")), , true, Private), Run("delete" . Where, () => (Filled(), [ST_Delete("k"), ST_Has("k")]), , true, Private), Run("list" . Where, () => (Filled(), ST_Keys()), , true, Private), Run("clear" . Where, () => (Filled(), ST_Clear()), , true, Private), Run("put beside" . Where, () => (Filled(), [ST_Set("other", 1), ST_Get("k", "default"), ST_Get("other", "default")]), , , Private)
	for Text in ["plain", "__ERGOPTI_STORAGE_V1__:", "__ERGOPTI_STORAGE_V1__:z:1", "__ERGOPTI_STORAGE_V1__:i:x", "__ERGOPTI_STORAGE_V1__:i:12", "__ERGOPTI_STORAGE_V1__:f:1.5", '__ERGOPTI_STORAGE_V1__:q:"a"', "__ERGOPTI_STORAGE_V1__:q:5", "__ERGOPTI_STORAGE_V1__:q:[]", "__ERGOPTI_STORAGE_V1__:j:[1]", '__ERGOPTI_STORAGE_V1__:j:"a"', "__ERGOPTI_STORAGE_V1__:j:{", "__ERGOPTI_STORAGE_V1__:s:s:"]
		Run("kept as " . Text . Where, Raw.Bind(Text, Private), , , Private)
}
; The value of two names, already there: put quietly.
Filled() {
	Kept.Values := Map("k", "__ERGOPTI_STORAGE_V1__:s:v", "z", "__ERGOPTI_STORAGE_V1__:i:1")
	Kept.File := ST_PrivateHeader() . "`nbase " . STORAGE_REG_BASE . '`n{"k":"__ERGOPTI_STORAGE_V1__:s:v","z":"__ERGOPTI_STORAGE_V1__:i:1"}`n'
}
Raw(Text, Private) => (Kept.Values["k"] := Text, Kept.File := ST_PrivateHeader() . "`nbase " . STORAGE_REG_BASE . "`n" . _ST_JsonEncode(Map("k", Text)) . "`n", [ST_Get("k", "default"), ST_ReadExact("k")])
Run("decode a number", () => _ST_DecodeValue(5)), Run("read refused", () => ST_ReadExact("k"), Map("read1", OSError(5)))
Run("list by another door", () => (_ST_EnumerateKeys(&Names, Door), Names), , true), Run("list by another door in private", () => (_ST_EnumerateKeys(&Names, Door), Names), , , true), Run("clear by other doors", () => _ST_ClearWith(Door, (Name) => Story.Ask("drop", 1, Name)), , true)
Door(Path) => Story.Ask("door", [{name: "a"}, {name: "b"}], Base(Path))

Run("get by another case in private", () => (Filled(), ST_Get("K", "default")), , , true)

; The private file.
Header := "ergopti-storage-private 1`nbase HKCU\Software\App\Storage`n"
for Name, Text in Map("empty", " ", "without header", "x`nbase HKCU\Software\App\Storage`n{}`n", "of another place", "ergopti-storage-private 1`nbase HKCU\Other`n{}`n", "cut", "ergopti-storage-private 1`nbase HKCU\Software\App\Storage", "on CR LF", StrReplace(Header . '{"k":"v"}`n', "`n", "`r`n"), "that is a list", Header . "[]`n", "that is a text", Header . '"a"`n', "broken", Header . "{`n", "that holds a number", Header . '{"k":5}`n', "with a name twice", Header . '{"k":"v","K":"w"}`n', "without its last line end", Header . '{"k":"v"}', "with more line ends", Header . '`n{"k":"v"}`n`n')
	Run("private file " . Name, Loaded.Bind(Text), , , true)
Loaded(Text) => (Kept.File := Text, [ST_Get("k", "default"), ST_ReadExact("k"), ST_Keys(), ST_Set("k", "new"), ST_Delete("k")])
Run("private path", ST_PrivatePath, , , true), Run("no private path", ST_PrivatePath), Run("unknown private path", () => (Unknown(), ST_PrivatePath())), Run("private door unknown", () => _ST_Isolate(Map("x", 1)), , , true), Run("private door", () => _ST_Isolate(Map("write", 1)).Count, , , true), Run("public door", () => _ST_Isolate(Map("x", 1))), Run("private values of another place", () => [_ST_PrivateWrite("P:\p", "HKCU\Other", "k", "v"), _ST_PrivateDelete("P:\p", "HKCU\Other", "k"), _ST_PrivateTryRead("P:\p", "HKCU\Other", "k", &Text), _ST_PrivateEnumerate("P:\p", "HKCU\Other", &Names)], , , true), Run("private value of another place", () => _ST_PrivateRead("P:\p", "HKCU\Other", "k"), , , true)
Unknown() {
	global _DriverStartupSmokeDir := unset
}
; The private store is said once for each place.
Trial(Folder) {
	global _DriverStartupSmokeDir := Folder
	return ST_Set("k", "v")
}
Run("trials", () => [Trial("A:"), Trial("A:"), Trial("B:"), Trial("A:"), ST_Get("k", 0)]), Run("trial read first", () => (Trial2("C:"), ST_Get("k", 0), ST_Has("k"), ST_Keys(), ST_ReadExact("k"), ST_Delete("k")))
Trial2(Folder) {
	global _DriverStartupSmokeDir := Folder
}
ExitApp(0)
