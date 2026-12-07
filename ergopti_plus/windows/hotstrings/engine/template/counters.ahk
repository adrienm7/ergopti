; hotstrings/engine/template/counters.ahk

; ==============================================================================
; MODULE: Hotstring Template Counters (Windows)
; DESCRIPTION:
; The persistent value of every {counter:NAME} of a hotstring output template:
; one JSON file in the configuration folder (Identifiers.HotstringTemplate
; .COUNTERS_FILE), in the layout macOS writes:
;     {"counters":{"invoice":12},"version":1}
;
; FEATURES & RATIONALE:
; 1. Two steps, like the renderer: HsTplCountersNext only reads the value an
;    expansion would use, HsTplCountersCommit writes the renderer's commits once
;    every operation ran, so a refused or failed expansion consumes no number.
; 2. A damaged or newer file refuses the counter ("" from Next, false from
;    Commit) instead of restarting at 1, which would reissue invoice numbers.
; 3. The write is published only when the file still holds what was read
;    (FSWriteIfUnchanged), so a second writer's newer number is never lost.
; ==============================================================================

#Requires AutoHotkey v2.0

; The layout version this driver reads and writes; a newer file is refused.
global HSTPL_COUNTERS_VERSION := 1

; The counters file of the configuration folder.
; @returns {String}
HsTplCountersPath() {
	global _ConfigDir
	return RTrim(_ConfigDir, "\") . "\" . Identifiers.HotstringTemplate.COUNTERS_FILE
}

; Reads the stored values.
; @param {String} Path
; @param {Map} Source Set to the read the write is conditioned on.
; @returns {Map|Integer} name -> last value used, or 0 when the file cannot be trusted.
_HsTplCountersRead(Path, &Source := 0) {
	global HSTPL_COUNTERS_VERSION, FS_STATUS_ABSENT, FS_STATUS_OK
	Read := FSReadWithStatus(Path)
	if (Read["status"] == FS_STATUS_ABSENT) {
		Source := Map("status", FS_STATUS_ABSENT)
		return Map()
	}
	if (Read["status"] != FS_STATUS_OK) {
		LoggerError("HsTemplate", "The template counters file cannot be read; counters are refused.")
		return 0
	}
	try Decoded := JsonParse(Read["content"])
	catch {
		LoggerError("HsTemplate", "The template counters file is not JSON; counters are refused until it is fixed.")
		return 0
	}
	if !(Decoded is Map) || Decoded.Get("version", "") !== HSTPL_COUNTERS_VERSION
			|| !(Decoded.Get("counters", "") is Map) {
		LoggerError("HsTemplate", "The template counters file has another layout; counters are refused.")
		return 0
	}
	Values := Map()
	for Name, Value in Decoded["counters"] {
		if !(Name is String) || !(Value is Integer) || Value < 0 {
			LoggerError("HsTemplate", "The template counters file holds an invalid value; counters are refused.")
			return 0
		}
		Values[Name] := Value
	}
	Source := Map("status", FS_STATUS_OK, "content", Read["content"])
	return Values
}

; The value the next use of a counter takes, without persisting it.
; @param {String} Path
; @param {String} Name
; @returns {Integer|String} The last value plus one, "" when the file cannot be trusted.
HsTplCountersNext(Path, Name) {
	Values := _HsTplCountersRead(Path)
	if !(Values is Map)
		return ""
	return Values.Get(Name, 0) + 1
}

; The file text of a set of values: names sorted, so a rewrite is stable.
; @param {Map} Values
; @returns {String}
HsTplCountersEncode(Values) {
	global HSTPL_COUNTERS_VERSION
	Names := ""
	for Name in Values
		Names .= (Names == "" ? "" : "`n") . Name
	Body := ""
	if (Names != "") {
		for Name in StrSplit(Sort(Names, "C"), "`n")
			Body .= (Body == "" ? "" : ",") . JsonStringLiteral(Name) . ":" . Values[Name]
	}
	return '{"counters":{' . Body . '},"version":' . HSTPL_COUNTERS_VERSION . "}`n"
}

; Persists the counter values one successful expansion used.
; @param {String} Path
; @param {Array} Commits The renderer's Map("counter", name, "value", n) list.
; @returns {Boolean} Written (true when there is nothing to write).
HsTplCountersCommit(Path, Commits) {
	if (Commits.Length == 0)
		return true
	Values := _HsTplCountersRead(Path, &Source)
	if !(Values is Map)
		return false
	for Commit in Commits
		Values[Commit["counter"]] := Commit["value"]
	Result := FSWriteIfUnchanged(Path, HsTplCountersEncode(Values), Source)
	if !Result["committed"] {
		LoggerError("HsTemplate", "The template counters file was not written ({1}); {2} counter(s) keep their value.",
			Result["detail"], Commits.Length)
		return false
	}
	LoggerDebug("HsTemplate", "Persisted {1} template counter(s).", Commits.Length)
	return true
}
