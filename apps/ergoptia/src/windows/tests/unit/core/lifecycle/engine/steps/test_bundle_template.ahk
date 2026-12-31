; tests/unit/core/lifecycle/engine/steps/test_bundle_template.ahk

; ==============================================================================
; MODULE: Files Shipped Without Their Keys
; DESCRIPTION:
; Puts back the keys the archive holds once, on the texts whose keys
; bundle_key_template_mutation_test.py takes out, on the real texts of
; the interface, and in the installation, which refuses a file badly restored.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\fs\scratch_folder.ahk
#Include %A_LineFile%\..\..\..\..\..\..\support\platform_child.ahk

global _BTP_TEMPLATE := '{`n`t"a": "un",`n`t"b.c": "deux: \"x\": y",`n`t"d": "trois"`n}`n'
global _BTP_OTHER := '{`n`t"a": "é 😀",`n`t"b.c": "",`n`t"e": "three"`n}`n'
global _BTP_KEYLESS := '{`n"é 😀",`n"",`n`t"e": "three"`n}`n'

_BTP_KeysComeBack() {
	Keys := _Bundle_KeysOf(_BTP_TEMPLATE)
	AssertEqual(_BTP_OTHER, _Bundle_WithKeys(Keys, _BTP_KEYLESS))
	for Text in ["", "{`n", '{`n`t"a": 5', _BTP_OTHER . _BTP_OTHER]
		AssertEqual(Text, _Bundle_WithKeys(Keys, Text), "a text that lost no key stays as it is")
}
Test("bundle: a line gets back the key the archive holds once (bundle-template)", _BTP_KeysComeBack)

; The texts of two languages, without the keys the second shares with the first.
_BTP_RealTexts() {
	Folder := _SharedDir . "\core\i18n\data\locales\"
	Template := FileRead(Folder . "de.json", "UTF-8"), Text := FileRead(Folder . "ja.json", "UTF-8")
	Keys := _Bundle_KeysOf(Template), Shipped := "", Lost := 0
	loop parse Text, "`n" {
		Key := A_Index <= Keys.Length ? Keys[A_Index] : ""
		Shared := Key != "" && SubStr(A_LoopField, 1, StrLen(Key)) == Key
		Lost += Shared
		Shipped .= (A_Index > 1 ? "`n" : "") . (Shared ? SubStr(A_LoopField, StrLen(Key) + 1) : A_LoopField)
	}
	Assert(Lost > 1000, "the two languages share their keys: " . Lost)
	Assert(StrLen(Shipped) < StrLen(Text))
	Assert(_Bundle_WithKeys(Keys, Shipped) == Text, "the text of the interface is not the one that shipped")
}
Test("bundle: the texts of the interface come back whole (bundle-template)", _BTP_RealTexts)

; What an extracted archive of this build holds, its second text without its keys.
_BTP_Extract(Folder) {
	DirCreate(Folder . "\texts")
	FileAppend(_BTP_TEMPLATE, Folder . "\texts\a.json", "UTF-8-RAW")
	FileAppend(_BTP_KEYLESS, Folder . "\texts\b.json", "UTF-8-RAW")
}

; The inventory of a build whose second text is Expected.
_BTP_Inventory(Expected) {
	Rows := []
	for Name, Text in Map("texts/a.json", _BTP_TEMPLATE, "texts/b.json", Expected) {
		Bytes := Buffer(StrPut(Text, "UTF-8") - 1)
		StrPut(Text, Bytes, "UTF-8")
		Rows.Push([Name, Bytes.Size, _CryptoSha256Cng(Bytes)])
	}
	return Rows
}

; Installs that archive, against a build whose second text is Expected. Interrupt
; gets the staging folder before the installation and gives back what it holds open.
_BTP_Install(Live, Expected, Interrupt := (*) => 0) {
	global _BundleRetryRoots
	Retries := _BundleRetryRoots, _BundleRetryRoots := []
	; A workspace a file is held in stays until the sweep: each installation has its own.
	static Installation := 0
	Workspace := _Bundle_AcquireWorkspace(Live, ++Installation, 2)
	_BTP_Extract(Workspace["staging"])
	FileAppend("archive", Workspace["zip"])
	Held := Interrupt.Call(Workspace["staging"])
	; The extractor of Windows is not what this test is about.
	_Bundle_Unzip.DefineProp("Call", {call: (*) => true})
	try return _Bundle_InstallArchive(Live, Workspace, _BTP_Inventory(Expected),
		{ Template: "texts/a.json", Files: ["texts/b.json"] })
	finally {
		_Bundle_Unzip.DeleteProp("Call"), _BundleRetryRoots := Retries
		if IsObject(Held)
			Held.Close()
	}
}

_BTP_Installs(Folder) {
	AssertEqual("", _BTP_Install(Folder . "\right", _BTP_OTHER))
	AssertEqual(_BTP_OTHER, FileRead(Folder . "\right\texts\b.json", "UTF-8"))
	AssertEqual("staging verification.", _BTP_Install(Folder . "\wrong", _BTP_OTHER . "x"))
	AssertFalse(DirExist(Folder . "\wrong"), "a file badly restored installs nothing")
	AssertTrue(_Bundle_RestoreKeys(Folder), "a build without such a file restores nothing")
}
Test("bundle: the installation restores the keys before it verifies the files (bundle-template)", CoreScratchFolder.Bind(_BTP_Installs))

; A virus scanner that holds a text, or one that is gone, during a first
; installation and during an update: the folder in use never changes.
_BTP_Interruptions(Folder) {
	Live := Folder . "\bundle"
	Interruptions := Map(
		"a text another program holds", (Staging) => FileOpen(Staging . "\texts\b.json", "r -wd"),
		"a text nobody may read", (Staging) => FileOpen(Staging . "\texts\b.json", "r -rwd"),
		"a text that is gone", (Staging) => FileDelete(Staging . "\texts\b.json"),
		"a template that is gone", (Staging) => FileDelete(Staging . "\texts\a.json"))
	for What, Interrupt in Interruptions {
		AssertEqual("staging verification.", _BTP_Install(Live, _BTP_OTHER, Interrupt), What)
		AssertFalse(DirExist(Live), What . " installs nothing the first time")
	}
	DirCreate(Live)
	FileAppend("old", Live . "\old.txt", "UTF-8-RAW")
	for What, Interrupt in Interruptions {
		AssertEqual("staging verification.", _BTP_Install(Live, _BTP_OTHER, Interrupt), What)
		AssertEqual("old", FileRead(Live . "\old.txt"), What . " leaves the build that worked")
		AssertFalse(DirExist(Live . "\texts"), What . " puts no text of the new build in use")
	}
}
Test("bundle: an installation stopped while it restores the keys puts no text in use (bundle-template)", CoreScratchFolder.Bind(_BTP_Interruptions))

; A disk that fills up truncates the text being written, and a power cut can keep the
; folder's new name but lose the text: a start never takes such a file for the shipped one.
_BTP_StartsOnWholeTexts(Folder) {
	Inventory := _BTP_Inventory(_BTP_OTHER)
	_BTP_Extract(Folder)
	Text := Folder . "\texts\b.json"
	AssertFalse(_Bundle_VerifyStaging(Folder, Inventory), "a text without its keys")
	AssertFalse(_Bundle_Admit(Folder, Inventory), "a text without its keys in the folder in use")
	for Half in ["", SubStr(_BTP_OTHER, 1, 9)] {
		FileDelete(Text), FileAppend(Half, Text, "UTF-8-RAW")
		AssertFalse(_Bundle_VerifyStaging(Folder, Inventory), "a text cut at " . StrLen(Half))
		AssertFalse(_Bundle_Admit(Folder, Inventory), "a text in use cut at " . StrLen(Half))
	}
	FileDelete(Text), FileAppend(_BTP_OTHER, Text, "UTF-8-RAW")
	AssertTrue(_Bundle_VerifyStaging(Folder, Inventory), "the whole text")
}
Test("bundle: a text cut short or without its keys is never taken for the shipped one (bundle-template)", CoreScratchFolder.Bind(_BTP_StartsOnWholeTexts))

; Only a compiled build names the files that lost their keys: a process of its own
; stands for one, fixtures/platform_child_bundle_template.ahk.
_BTP_CompiledBuild() {
	PlatformChildExpect("bundle_template.ahk", "restore", "write C:\staging\texts\b.json",
		StrReplace(_BTP_OTHER, "`n", "/"), "restored 1")
}
Test("bundle: a compiled build restores the files it names itself (bundle-template)", _BTP_CompiledBuild)
