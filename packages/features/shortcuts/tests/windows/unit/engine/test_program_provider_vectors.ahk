; tests/unit/shortcuts/engine/test_program_provider_vectors.ahk

; ==============================================================================
; MODULE: Program provider shared cases (Windows)
; DESCRIPTION:
; Replays common/tests/corpus/shortcuts/program_provider_vectors.json, which the
; macOS and Linux suites replay against common/apps/engine/program_providers.lua,
; through the Windows reader of the same catalogue: the texts it admits and the
; limits of a discovery.
;
; ROOT CAUSE ENCODED:
; This reader typed its own patterns and limits. Its « $ » also accepts a text
; followed by a line break, so a command named « python3 » plus a line break was
; admitted here and refused by the other reader.
; ==============================================================================

#Requires AutoHotkey v2.0





; @returns {Map} The decoded cases.
_PPV_Read() {
	global _SharedDir
	Path := _SharedDir . "\tests\corpus\shortcuts\program_provider_vectors.json"
	return JsonParse(FileRead(Path, "UTF-8"))
}

; A catalogue of one provider.
_PPV_Catalogue(ProviderId := "tool", Command := "tool.exe", Extension := "tl") {
	return Format('{"version":1,"providers":[{"id":{},"mode":"script","extensions":[{}],"commands":{"ahk":[{}]},"prefix":[]}]}',
		JsonStringLiteral(ProviderId), JsonStringLiteral(Extension), JsonStringLiteral(Command))
}

_PPV_Texts() {
	Answers := Map(true, 0, false, 0)
	for Vector in _PPV_Read()["texts"] {
		Texts := Map("provider_id", "tool", "command", "tool.exe", "extension", "tl")
		Texts[Vector["text"]] := Vector["value"]
		Catalogue := _PPV_Catalogue(Texts["provider_id"], Texts["command"], Texts["extension"])
		Accepted := ProgramProviderCatalogue(Catalogue) is Array
		AssertEqual(!!Vector["accepted"], Accepted, Vector["text"] . " " . JsonStringLiteral(Vector["value"]))
		Answers[Accepted] += 1
	}
	Assert(Answers[true] >= 8 && Answers[false] >= 15, "both answers are exercised")
}
Test("program providers: the texts of the shared cases and no other", _PPV_Texts)

; A session over a folder of Count scripts, the first name being Longest bytes when given.
_PPV_Session(Count, Longest := 0) {
	Names := []
	loop Count {
		Name := Format("{:05}.tl", A_Index)
		if Longest
			Name := StrReplace(Format("{:0" . Longest - StrLen(Name) . "}", 0), "0", "a") . Name
		Names.Push(Name)
	}
	Identity(Path) => Path == "C:\scripts"
		? Map("kind", "directory", "token", "folder")
		: Map("kind", "file", "token", Path, "readable", true, "executable", Path == "C:\tool.exe")
	return ProgramProviderSession(_PPV_Catalogue(), Map(
		"route", (*) => "C:\scripts", "identity", Identity,
		"interpreter", (*) => Map("executable", "C:\tool.exe", "token", "C:\tool.exe"),
		"list", (*) => Map("names", Names, "truncated", false), "retire", (*) => true))
}

_PPV_Arguments(Bytes) {
	Owner := _PPV_Session(1)
	return Owner.Resolve(Owner.Discover()["choices"][1]["key"], [StrReplace(Format("{:0" . Bytes . "}", 0), "0", "a")])
}

_PPV_Limits() {
	Fields := Map("folder_entries", "MAX_SCAN", "choices", "MAX_CHOICES", "name_bytes", "MAX_SCRIPT_NAME_BYTES",
		"arguments_bytes", "MAX_ARGUMENT_BYTES", "path_bytes", "MAX_PATH_BYTES", "path_folders", "MAX_PATH_DIRECTORIES",
		"catalogue_bytes", "MAX_CATALOGUE_BYTES")
	Reached := Map("folder_entries", (Count) => _PPV_Session(Count).Discover(),
		"choices", (Count) => _PPV_Session(Count).Discover(),
		"name_bytes", (Bytes) => _PPV_Session(1, Bytes).Discover(), "arguments_bytes", _PPV_Arguments)
	Limits := _PPV_Read()["limits"]
	AssertEqual(7, Limits.Length, "every limit has its case")
	for Vector in Limits {
		Name := Vector["limit"], Value := Vector["value"], Past := Vector["past"]
		AssertEqual(Value, ProgramProviderSession.%Fields[Name]%, Name)
		if !Reached.Has(Name)
			continue
		AtLimit := Reached[Name].Call(Value), OneMore := Reached[Name].Call(Value + 1)
		Assert(IsObject(AtLimit) || AtLimit is String, Name . ": the limit itself is admitted")
		if Past == "refused" {
			AssertFalse(OneMore, Name . ": one more is refused")
			continue
		}
		AssertEqual(Value, AtLimit["choices"].Length, Name . ": all fit")
		AssertFalse(AtLimit["truncated"], Name . ": nothing is left out")
		AssertEqual(Value, OneMore["choices"].Length, Name . ": one is left out")
		AssertTrue(OneMore["truncated"], Name . ": and said to be")
	}
}
Test("program providers: the limits of the shared cases", _PPV_Limits)
