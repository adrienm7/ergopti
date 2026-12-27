; tests/unit/settings/engine/persistence/test_unused_extension_choices.ahk

; ==============================================================================
; MODULE: Unused keys and the choices of extensions
; DESCRIPTION:
; « Clean up config.toml » never offers the choices of an extension, installed or
; not: a pack left out because it is broken, removed for a while or read by
; another build finds them again, as on macOS and Linux.
; ==============================================================================

#Requires AutoHotkey v2.0

; The keys the cleanup offers for a file holding Text, "section|key" each.
_UXC_Offered(Text) {
	Path := A_Temp . "\unused_extension_choices_" . A_TickCount . ".toml"
	FileOpen(Path, "w", "UTF-8-RAW").Write(Text)
	try {
		Scan := ConfigUnusedKeysFind(Path)
		Offered := Scan["status"]
		for Key in Scan["keys"]
			Offered .= " " . Key["section"] . "|" . Key["key"]
	} finally FileDelete(Path)
	return Offered
}

_UXC_ChoicesAreKept() {
	for Text in ['[hotstrings.groups]`n"ext:gone:words" = false`n[hotstrings.modules."ext:gone:words"]`nnear = false`n',
		'[hotstrings]`ngroups."ext:gone:words" = true`nmodules."ext:gone:words".near = true`n',
		'[hotstrings.modules]`n"ext:gone:my words" = { near = false }`n']
		AssertEqual("ok", _UXC_Offered(Text), StrReplace(Text, "`n", "¶"))
}
Test("config unused keys: the choices of an absent extension are never offered (unused-extension-choices)", _UXC_ChoicesAreKept)

_UXC_TheRestIsJudged() {
	for Row in [['[hotstrings.groups]`n"ext:gone" = false`n', "hotstrings.groups|ext:gone"],
		['[hotstrings.groups]`n"ext::words" = false`n', "hotstrings.groups|ext::words"],
		['[hotstrings.groups]`n"xext:gone:words" = false`n', "hotstrings.groups|xext:gone:words"],
		['[hotstrings.modules."gone:words"]`nnear = false`n', 'hotstrings.modules."gone:words"|near'],
		['[hotstrings.others]`n"ext:gone:words" = false`n', "hotstrings.others|ext:gone:words"],
		['[hotstrings.groups]`n"ext:gone:words" = "yes"`n', "hotstrings.groups|ext:gone:words"],
		['[hotstrings.modules."ext:gone:words"]`nnear = 3`n', 'hotstrings.modules."ext:gone:words"|near']]
		AssertEqual("ok " . Row[2], _UXC_Offered(Row[1]), StrReplace(Row[1], "`n", "¶"))
}
Test("config unused keys: what is no choice of an extension is still offered (unused-extension-choices)", _UXC_TheRestIsJudged)
