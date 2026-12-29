; dictionary/engine/dictionary.ahk

; ==============================================================================
; MODULE: Dictionary Layer Data
; DESCRIPTION:
; What the Windows layer reads beside the word engine
; ({ergoptia.docs}/design/dictionary-autocorrect.md): the languages a release
; publishes words for, the applications where nothing is corrected and the
; letters a word may hold. macOS and Linux read the same files through
; _shared/dictionary/engine/init.lua and charset.lua. Malformed data fails fast
; with the file it is in.
; ==============================================================================

#Requires AutoHotkey v2.0

; The platforms of excluded_apps.json, as _shared/apps/engine/secure_apps.lua names them.
global DICTIONARY_PLATFORMS := ["windows", "macos", "linux"]





; =============================
; =============================
; ======= 1/ Files ============
; =============================
; =============================

; Reads a whole UTF-8 file, failing with its path.
_Dictionary_ReadFile(Path, What) {
	if !FileExist(Path)
		throw Error("Dictionary " . What . " missing: " . Path)
	return FileRead(Path, "UTF-8")
}

; A sorted copy of a list of strings, in code-point order.
_Dictionary_Sorted(List) {
	Copy := []
	for Value in List
		Copy.Push(Value)
	; Insertion sort: the lists hold a handful of language codes.
	loop Copy.Length {
		I := A_Index
		while I > 1 && StrCompare(Copy[I - 1], Copy[I], true) > 0 {
			Tmp := Copy[I - 1], Copy[I - 1] := Copy[I], Copy[I] := Tmp
			I -= 1
		}
	}
	return Copy
}

; Whether a list holds a value (case-sensitive).
_Dictionary_Holds(List, Value) {
	for Item in List
		if Item == Value
			return true
	return false
}





; =============================
; =============================
; ======= 2/ Charset ==========
; =============================
; =============================

/**
 * Parses charset.txt: per letter its lower case, upper case and base.
 * @param {String} Path Absolute path of charset.txt.
 * @returns {Object} {ToLower, ToUpper, Folds, Order}
 */
Dictionary_LoadCharset(Path) {
	Text := _Dictionary_ReadFile(Path, "charset")
	Set := { ToLower: Map(), ToUpper: Map(), Folds: Map(), Order: [] }
	loop parse Text, "`n" {
		Line := A_LoopField
		if Line == "" || SubStr(Line, 1, 1) == "#"
			continue
		if !RegExMatch(Line, "^(\S+) (\S+) (\S+)$", &Fields)
			throw Error("Dictionary charset: malformed line « " . Line . " ».")
		Lower := Fields[1], Upper := Fields[2]
		Set.ToLower[Lower] := Lower
		Set.ToLower[Upper] := Lower
		Set.ToUpper[Lower] := Upper
		Set.Folds[Lower] := Fields[3]
		Set.Order.Push(Lower)
	}
	if !Set.Order.Length
		throw Error("Dictionary charset is empty: " . Path)
	return Set
}




; =============================
; =============================
; ======= 3/ Languages, apps ==
; =============================
; =============================

/**
 * The languages whose words a release publishes (word_downloads.json).
 * @param {String} DataDir
 * @returns {Array} Sorted language codes.
 */
Dictionary_AvailableLanguages(DataDir) {
	Out := []
	for Language in JsonParse(_Dictionary_ReadFile(DataDir . "\word_downloads.json", "word_downloads.json"))["languages"]
		Out.Push(Language["code"])
	return _Dictionary_Sorted(Out)
}

/**
 * The matcher of the shipped exclusions (terminals, code editors) on one
 * platform. excluded_apps.json has the schema of _shared/data/secure_apps.json
 * and its identities: Windows process names compared without case, macOS
 * display names exactly, Linux lowercase fragments of the identity.
 * @param {String} DataDir
 * @param {String} Platform "windows", "macos" or "linux".
 * @returns {Func} Matches(Identity) → Boolean.
 */
Dictionary_ExcludedAppMatcher(DataDir, Platform) {
	if !_Dictionary_Holds(DICTIONARY_PLATFORMS, Platform)
		throw Error("Dictionary excluded apps: unknown platform " . Platform . ".")
	return Dictionary_AppMatcher(JsonParse(_Dictionary_ReadFile(DataDir . "\excluded_apps.json", "excluded_apps.json")),
		Platform)
}

/**
 * The matcher of an application list document (the shape of excluded_apps.json).
 * @param {Map} Document The parsed document, with its `apps`.
 * @param {String} Platform "windows", "macos" or "linux".
 * @returns {Func} (Identity) → Boolean
 */
Dictionary_AppMatcher(Document, Platform) {
	if !(Document is Map) || !Document.Has("apps") || !(Document["apps"] is Array) || !Document["apps"].Length
		throw Error("Dictionary excluded apps: the list declares no application.")
	Exact := Map(), Fragments := [], Seen := Map()
	for App in Document["apps"] {
		if !(App is Map) || !App.Has("id") || !(App["id"] is String) || App["id"] == "" || Seen.Has(App["id"])
			throw Error("Dictionary excluded apps: an application lacks a unique id.")
		Seen[App["id"]] := true
		for Name in DICTIONARY_PLATFORMS
			if !App.Has(Name) || !(App[Name] is Array)
				throw Error("Dictionary excluded apps: " . App["id"] . " lacks its " . Name . " list.")
		for Identity in App[Platform] {
			if !(Identity is String) || Identity == ""
				throw Error("Dictionary excluded apps: " . App["id"] . " holds an empty identity.")
			if Platform == "linux" {
				if Identity !== StrLower(Identity)
					throw Error("Dictionary excluded apps: Linux fragment " . Identity . " is not lowercase.")
				Fragments.Push(Identity)
			} else {
				Exact[Platform == "windows" ? StrLower(Identity) : Identity] := true
			}
		}
	}
	return _Dictionary_MatchesApp.Bind(Platform, Exact, Fragments)
}

_Dictionary_MatchesApp(Platform, Exact, Fragments, Identity) {
	if !(Identity is String) || Identity == ""
		return false
	if Platform == "macos"
		return Exact.Has(Identity)
	Lower := StrLower(Identity)
	if Platform == "windows"
		return Exact.Has(Lower)
	for Fragment in Fragments
		if InStr(Lower, Fragment, true)
			return true
	return false
}
