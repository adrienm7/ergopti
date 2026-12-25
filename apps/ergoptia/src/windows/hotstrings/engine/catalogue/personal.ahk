; hotstrings/engine/catalogue/personal.ahk

; ==============================================================================
; MODULE: Hotstrings — Personal & Extension TOML
; DESCRIPTION:
; Registers the user's personal hotstring sections from personal_hotstrings.toml,
; in forward declaration order (most-prominent section wins tie-breaks by Seq),
; then loads any extension *.toml files found in the hotstrings\ folder. Extracted
; from hotstrings/hotstrings.ahk to keep personal-data registration in its own file.
; ==============================================================================





; ============================================================
; ============================================================
; ======= 1/ Personal hotstrings registration function =======
; ============================================================
; ============================================================

; The personal sections the settings know: name → settings.
HotstringsPersonalSections() {
	global Features
	return Features.Has("hotstrings") ? Features["hotstrings"].Get("personal", Map()) : Map()
}

; Registers every personal section that is on, in the order of the user's file: of
; two sections with the same trigger, the first one registered wins, as on macOS
; and Linux. A Map lists its keys in alphabetical order, so it cannot give it.
HotstringsLoadPersonalSections() {
	Sections := HotstringsPersonalSections()
	for SectionKey in ReadPersonalToml()["sections_order"] {
		SectionConfig := Sections.Get(SectionKey, 0)
		if IsObject(SectionConfig) && SectionConfig.Get("enabled", false)
			LoadHotstringsSection("personal", SectionKey, SectionConfig)
	}
}

; Registers Section 6 (personal + extension TOML) hotstrings.
; Called once by RegisterAllHotstrings() in hotstrings/hotstrings.ahk.
_HS_RegisterPersonal() {





	; ===========================================
	; ======================================
	; ======= 6/ Personal hotstrings =======
	; ======================================
	; ===========================================

	; Load every section declared in personal_hotstrings.toml (e.g. emailshortcuts,
	; code, professionalvocabulary, autocorrection). Each section has its own
	; toggle in Features["hotstrings"]["personal"] — disabled sections are
	; skipped silently.
	HotstringsLoadPersonalSections()

	; Explicit adoption grants each additional file its independent native gate.
	; Generic loaders still accept provenance without acquiring that capability.
	PersonalFileControls.Register()
	try BootProfile_Mark("HS sub: personal + extension TOML registered")
}
