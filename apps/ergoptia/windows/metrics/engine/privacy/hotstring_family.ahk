; metrics/engine/privacy/hotstring_family.ahk

; ==============================================================================
; MODULE: Hotstring Family
; DESCRIPTION: The family a hotstring group is stored and ranked as. The journal
; keeps it in clear (events_hotstring.h_type), so a group no shipped family lists is
; stored as the user's own and an extension pack's as an extension: no name the user
; chose leaves the sealed columns. Twin of the shared
; metrics/engine/privacy/hotstring_family.lua; both replay
; _shared/tests/corpus/metrics/hotstring_usage_vectors.json.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../../../_generated/hotstring_families.ahk

; Returns the family of one hotstring group.
; @param Group {String} The group as the driver names it, or a stored family.
; @returns {String} The family.
KL_HotstringFamily(Group) {
	if !(Group is String) || Group = ""
		return KLHotstringFamilies.UNCLASSIFIED
	Lower := StrLower(Group)
	for Prefix in KLHotstringFamilies.EXTENSION_PREFIXES {
		if InStr(Lower, Prefix, true) = 1
			return KLHotstringFamilies.EXTENSIONS
	}
	return KLHotstringFamilies.GROUPS.Get(StrReplace(Lower, "_"), KLHotstringFamilies.PERSONAL)
}
