; ai/engine/settings/scope_reset.ahk

; ==============================================================================
; MODULE: AI Preferences Scope Reset
; DESCRIPTION:
; The configuration rows the global scope reset removes for the AI preferences
; the manifest does not declare.
;
; FEATURES & RATIONALE:
; 1. Pure: it reads the foreign ownership registry and the manifest only, so it
;    loads with the AI action catalogue and answers whether or not the AI
;    runtime is in the parse (apps/ergoptia/docs/design/windows-ai-parse-split.md).
; ==============================================================================

#Requires AutoHotkey v2.0

; Foreign scalar/array preferences belong to this owner, not the Features map.
; Removing their overrides reuses this owner's existing load-time defaults.
; A key the Windows manifest also declares is already planned by the manifest
; scope, and a second row for it makes the scope refuse as overlapping owners.
_LLM_Menu_ScopeResetOperations(ScopeId, Mode) {
	if ScopeId != "llm" || !(Mode == "recommended" || Mode == "clear")
		throw ValueError("LLM persistence cannot reset another configuration scope.")
	Rows := []
	for Section, Keys in TomlConfigForeignOwnershipRegistry() {
		for Key, Owner in Keys {
			if Owner != "LLMMenu"
				continue
			if !(Section == "llm" || SubStr(Section, 1, 4) == "llm.")
				throw ValueError("An LLM preference escaped its owned configuration namespace.")
			if ManifestFindEntryByPath(Section . "." . Key) is Map
				continue
			Rows.Push({ Section: Section, Key: Key, Delete: true })
		}
	}
	return Rows
}
