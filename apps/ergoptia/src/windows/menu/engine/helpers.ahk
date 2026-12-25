; menu/engine/helpers.ahk

; ==============================================================================
; MODULE: Tray-Menu & Personal-Editor Build Helpers
; DESCRIPTION:
; Support functions consumed by the tray-menu build and the personal
; hotstrings editor submenu: section counting, ext-TOML section parsing,
; number formatting, and the small closures that wire menu items to their
; handlers. Pure helpers — no boot-time side effects.
; ==============================================================================

#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\_generated\menu_section_header.ahk




; ==================================
; ==================================
; ======= 1/ Helpers ===============
; ==================================
; ==================================

; Count the exact number of hotstrings that will be generated for a DynamicHotstrings
; section — mirrors the same threshold logic used in hotstrings.ahk section 5.
; This must stay in sync with the registration code whenever prefix rules change.
; Uses a global cache to avoid redundant calculations during menu build.
CountDynamicSection(SectionName) {
		; Loaded user metadata can change asynchronously; never freeze its count.
		if SectionName == ConfigLeaf.USER_CODE
			return UserHotstringsCount()
		global PersonalInformation, _TomlCountCache
		CacheKey := "dynamic|" . StrLower(SectionName)
		if _TomlCountCache.Has(CacheKey)
				return _TomlCountCache[CacheKey]

		Phone := PersonalInformation["phone_number"]
		FPhone := PersonalInformation["phone_number_clean"]
		Ssn := PersonalInformation["social_security_number"]
		Iban := PersonalInformation["iban"]
		SsnRaw := StrReplace(Ssn, " ", "")
		IbanRaw := StrReplace(Iban, " ", "")

		Count := 0
		switch SectionName {
				case "DateFr", "DateLongFr", "Date", ConfigLeaf.DATE_FR, ConfigLeaf.DATE_LONG_FR, "date":
						Count := 1
				case "PhonePrefixes", ConfigLeaf.PHONE_PREFIXES:
						N := 0
						if !_DynHS_CompletesPhone(Phone) {
								if StrLen(Phone) >= 2
										N += 1  ; the example number keeps only phone[1:2]+★
						} else {
								if StrLen(Phone) >= 2
										N += 2  ; phone[1:2]+★ and +33+phone[1:2]
								if StrLen(Phone) >= 4
										N += 2  ; phone[1:4] and +33+phone[2:4]
								if StrLen(Phone) >= 6
										N += 1  ; phone[2:5]
						}
						if _DynHS_CompletesPhone(FPhone, "phone_number_clean") && StrLen(FPhone) >= 5
								N += 1  ; fphone[1:5]
						Count := N
				case "SsnPrefixes", ConfigLeaf.SSN_PREFIXES:
						; The no-space trigger fires from 5 digits; the spaced one is only
						; registered when it differs, so an unspaced value has one trigger.
						Count := StrLen(SsnRaw) >= 5
								? (SpacedPrefix(Ssn, 5) != SubStr(SsnRaw, 1, 5) ? 2 : 1) : 0
				case "IbanPrefixes", ConfigLeaf.IBAN_PREFIXES:
						; 6 raw chars (no-space) and, only when it differs, the spaced trigger
						Count := StrLen(IbanRaw) >= 6
								? (SpacedPrefix(Iban, 6) != SubStr(IbanRaw, 1, 6) ? 2 : 1) : 0
				case "TextExpansionPersonalInformation", ConfigLeaf.TEXT_EXPANSION_PERSONAL_INFORMATION:
						N := 0
						for Key, Val in PersonalInformation {
								if (Val != "")
										N++
						}
						Count := N
		}
		_TomlCountCache[CacheKey] := Count
		return Count
}
_MakeOpenSectionFn(SecName) {
		return (*) => OpenPersonalEditor(SecName)
}
; DisambiguatedLabels is the Map built by _HS_BuildDisambiguatedSectionLabels —
; the tick must land on the SAME (possibly-suffixed) label the menu was
; actually built with, or a duplicate description would resolve to the wrong
; item (duplicate-personal-section-desc-menu-mistarget).
; DefaultChild is the renderer's handle on the default-section child: the
; renderer refuses the whole change, preference write included, once it no
; longer publishes that child under PersonalMenu.
_SetPersonalDefaultSection(SecName, PersonalMenu, TomlData, DefaultChild, DisambiguatedLabels) {
		global _PrevDefaultLabel
		NewLabel := (SecName == "") ? t("menu.hotstrings.default_none")
				: (DisambiguatedLabels.Has(SecName) ? DisambiguatedLabels[SecName] : SecName)
		OldCaption := MenuRenderer_GroupRow("hotstring_personal_default_parent", "personal_default_caption",
			DefaultChild, Map("personal_default_label", (*) => _PrevDefaultLabel))
		NewCaption := MenuRenderer_GroupRow("hotstring_personal_default_parent", "personal_default_caption",
			DefaultChild, Map("personal_default_label", (*) => NewLabel))
		if !(OldCaption is Map) || !(NewCaption is Map)
			return false
		Checked := (SecName == "") ? t("menu.hotstrings.default_none")
				: (TomlData["sections"].Has(SecName) ? DisambiguatedLabels[SecName] : "")
		if !MenuRenderer_RepaintTemplateChild(DefaultChild, PersonalMenu, OldCaption, NewCaption, Checked,
			(*) => _EditorPrefSet("default_section", SecName))
			return false
		_PrevDefaultLabel := NewLabel
		return true
}

_MakeSetDefaultSectionFn(SecName, PersonalMenu, TomlData, DefaultChild, DisambiguatedLabels) {
		return (*) => _SetPersonalDefaultSection(SecName, PersonalMenu, TomlData, DefaultChild, DisambiguatedLabels)
}
_TogglePersonalCloseOnAdd(PersonalMenu) {
		Label  := t("menu.hotstrings.close_on_add")
		NewVal := _EditorCloseOnAddEnabled() ? "0" : "1"
		_EditorPrefSet("close_on_add", NewVal)
		if (NewVal == "1") {
				PersonalMenu.Check(Label)
		} else {
				PersonalMenu.Uncheck(Label)
		}
}
_MakeOpenFileFn(FilePath) {
		return (*) => Run(FilePath)
}
_ParseExtTomlSections(FilePath) {
		global _ParseExtTomlSectionsCache
		if _ParseExtTomlSectionsCache.Has(FilePath)
				return _ParseExtTomlSectionsCache[FilePath]
		Result := []
		if !FileExist(FilePath) {
				_ParseExtTomlSectionsCache[FilePath] := Result
				return Result
		}
		Content := HotstringsFileText(FilePath)
		Q := Chr(34)
		SectionDescs := Map()
		SectionOrder := []
		InMetaSections := false
		loop parse, Content, "`n`r" {
				Trimmed := Trim(A_LoopField, " `t")
				if RegExMatch(Trimmed, "^\[([^\[\]]+)\]$", &HM) {
						InMetaSections := (Trim(HM[1]) == "_meta.sections")
						continue
				}
				if (SubStr(Trimmed, 1, 2) == "[[") {
						InMetaSections := false
						continue
				}
				if !InMetaSections
						continue
				if RegExMatch(Trimmed, '^([A-Za-z0-9_]+)\s*=\s*"((?:[^"\\]|\\.)*)"', &KM) {
						SectionKey := StrLower(KM[1])
						SectionDescs[SectionKey] := UnescapeTomlString(KM[2])
						SectionOrder.Push(SectionKey)
				}
		}
		SectionCounts := Map()
		CurSec := ""
		loop parse, Content, "`n`r" {
				Trimmed := Trim(A_LoopField, " `t")
				if RegExMatch(Trimmed, "^\[+([^\[\]]+)\]+$", &SecM) {
						CurSec := StrLower(Trim(SecM[1]))
						if (CurSec == ConfigLeaf._META or CurSec == "_meta.sections") {
								CurSec := ""
						} else if !SectionCounts.Has(CurSec) {
								SectionCounts[CurSec] := 0
						}
						continue
				}
				if (CurSec != "" and Trimmed != "" and SubStr(Trimmed, 1, 1) != "#") {
						if RegExMatch(Trimmed, '^(?:"[^"]+"|[A-Za-z0-9_.-]+)\s*=') {
								SectionCounts[CurSec] := SectionCounts.Get(CurSec, 0) + 1
						}
				}
		}
		Seen := Map()
		for _, SecKey in SectionOrder {
				Seen[SecKey] := true
				Result.Push(Map("description", SectionDescs.Get(SecKey, SecKey), "count", SectionCounts.Get(SecKey, 0)))
		}
		OtherSections := []
		for SecKey, Count in SectionCounts {
				if !Seen.Has(SecKey)
						OtherSections.Push(SecKey)
		}
		_HS_BubbleSort(OtherSections)
		for _, SecKey in OtherSections {
				Result.Push(Map("description", SecKey, "count", SectionCounts[SecKey]))
		}
		_ParseExtTomlSectionsCache[FilePath] := Result
		return Result
}
_HS_BubbleSort(Array) {
	n := Array.Length
	if (n < 2)
		return
	Loop n - 1 {
		i := A_Index
		Loop n - i {
			j := A_Index
			if (StrCompare(Array[j], Array[j + 1], false) > 0) {
				Tmp := Array[j]
				Array[j] := Array[j + 1]
				Array[j + 1] := Tmp
			}
		}
	}
}
; Formatted menu counts, owned here so every includer (the driver and the
; test runner) starts with the cache; menu_init.ahk clears it on rebuild.
global _FmtCountCache := Map()

FmtCount(N) {
		global _FmtCountCache
		if _FmtCountCache.Has(N)
				return _FmtCountCache[N]
		S := String(Round(N))
		Result := ""
		Len := StrLen(S)
		loop Len {
				i := A_Index
				Result := SubStr(S, Len - i + 1, 1) . Result
				if (Mod(i, 3) == 0 and i < Len)
						Result := " " . Result
		}
		_FmtCountCache[N] := Result
		return Result
}
; Whether a hotstring family's parent row (a category whose sections open in
; its submenu) is drawn checked: its gate open and at least one hotstring
; active. Never « checked (0) » (maintainer, 2026-11-25); the gate stays the
; submenu's own switch. The Lua drivers hold the same rule in
; _shared/menu/engine/labels.lua (family_checked).
HS_FamilyChecked(GateOpen, ActiveCount) {
	return (GateOpen && ActiveCount > 0) ? true : false
}
NoAction(*) {
}
; Frames a translated title as a disabled menu section header. The frame is the
; one format of _shared/menu/data/section_header.json, which macOS and Linux
; read through menu.labels too.
MenuSectionTitle(Text) {
		return MENU_SECTION_HEADER_PREFIX . Text . MENU_SECTION_HEADER_SUFFIX
}

; Build a Map(SecName -> disambiguated description) for the personal-hotstrings
; section list. AHK's Menu.Check/Uncheck resolves a name to the FIRST menu item
; carrying it, so two user-typed sections sharing the same description made
; toggling/selecting the SECOND section silently paint the checkmark on the
; FIRST (duplicate-personal-section-desc-menu-mistarget). Only the 2nd+
; occurrence of a given description gets a numeric " #N" suffix, so the common
; (unique) case renders identically to before, and every label built from the
; result is guaranteed unique — no i18n string needed since the disambiguator
; is a bare digit.
; @param TomlData {Map} Parsed personal_hotstrings.toml (ReadPersonalToml shape).
; @returns {Map} SecName -> disambiguated description string.
_HS_BuildDisambiguatedSectionLabels(TomlData) {
		Seen := Map(), Used := Map()
		; AHK Menu.Add matches labels without regard to case.
		Used.CaseSense := false
		Out := Map()
		for _, SecName in TomlData["sections_order"] {
				if (SecName == "-" or !TomlData["sections"].Has(SecName))
						continue
				Desc := TomlData["sections"][SecName]["description"]
				Ordinal := (Seen.Has(Desc) ? Seen[Desc] : 0) + 1
				Candidate := Ordinal > 1 ? Desc . " #" . Ordinal : Desc
				while Used.Has(Candidate) {
						Ordinal := Max(2, Ordinal + 1)
						Candidate := Desc . " #" . Ordinal
				}
				Seen[Desc] := Ordinal
				Used[Candidate] := true
				Out[SecName] := Candidate
		}
		return Out
}
