; _generated/program_provider_rules.ahk
; AUTO-GENERATED from actions/catalog/common/program_provider_rules.json.
; DO NOT EDIT BY HAND — run `npm run codegen:program-provider-rules` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Program Provider Rules (Windows)
; DESCRIPTION:
; What a text of the provider catalogue may hold, how much a discovery counts and
; the ports it needs (program_providers.ahk). Functions, so include order cannot matter.
; ==============================================================================

; @returns {Map} The expression of each text of the catalogue.
ProgramProviderTextRules() {
	static Rules := Map("provider_id", "^[a-z_][a-z_]*\z", "command", "^[A-Za-z0-9_.-][A-Za-z0-9_.-]*\z", "extension", "^[a-z][a-z0-9]*\z")
	return Rules
}

; @returns {Map} folder_entries, choices and path_folders.
ProgramProviderCounts() {
	static Counts := Map("folder_entries", 256, "choices", 64, "path_folders", 128)
	return Counts
}

; @returns {Array} The names of the ports every system gives a session.
ProgramProviderPorts() {
	static Ports := ["route", "identity", "interpreter", "list"]
	return Ports
}
