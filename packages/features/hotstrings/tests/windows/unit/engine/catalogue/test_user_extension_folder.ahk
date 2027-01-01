; tests/unit/hotstrings/engine/catalogue/test_user_extension_folder.ahk

; ==============================================================================
; MODULE: A User's Own Extension (Windows)
; DESCRIPTION:
; An extension in the `extensions` folder of the settings brings its hotstrings,
; as the documentation says: found by the driver's own roots, off until it is
; turned on, then matched by the real engine. It starts from the example the page
; shows. The menu of a user's extension is for macOS and Linux only.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Features, Packs) with the example copied under another name.
_UXF_WithExtension(Body) {
	global _HotstringBoundSources, HotstringGroupConfig, _HotstringsOverrides, _HSResolveCache
	global _HotstringExtensionPaths, ScriptInformation
	Saved := [_HotstringBoundSources, HotstringGroupConfig, _HotstringsOverrides, _HSResolveCache,
		_HotstringExtensionPaths, ScriptInformation["MagicKey"]]
	Registry := _HotstringRegistryScope()
	HotstringGroupConfig := Map(), _HotstringsOverrides := Map(), _HSResolveCache := Map()
	_HotstringExtensionPaths := Map()
	Settings := _LCT_TempDir()
	try {
		DirCreate(Settings . "extensions")
		DirCopy(A_ScriptDir . "\..\..\common\extensions\ergopti-demo", Settings . "extensions\my-words")
		ScriptInformation["MagicKey"] := "★"
		HSE_RegistryClear()
		Target := ManifestBuildFeaturesMap()
		Packs := HotstringExtensions_Prepare(Target, HotstringExtensions_Roots(Settings, Settings . "missing-bundled"))
		Body.Call(Target, Packs)
	} finally {
		_HotstringBoundSources := Saved[1], HotstringGroupConfig := Saved[2], _HotstringsOverrides := Saved[3]
		_HSResolveCache := Saved[4], _HotstringExtensionPaths := Saved[5]
		ScriptInformation["MagicKey"] := Saved[6]
		_HotstringRegistryScope(Registry)
		DirDelete(Settings, true)
	}
}

; What the engine writes for the last character of a text.
_UXF_Typed(Text) {
	HSE_HardReset()
	Match := ""
	loop parse, Text
		Match := HSE_FeedChar(A_LoopField)
	return IsObject(Match) ? Match.Repl : ""
}

_UXF_WritesItsHotstrings() {
	_UXF_WithExtension(Check)
	Check(Target, Packs) {
		AssertEqual(0, HotstringExtensions_Register(Target, Packs, true), "an extension starts turned off")
		AssertEqual("", _UXF_Typed("helo★"))
		for File in ["demo-phrases", "demo-symbols"] {
			Category := "ext:my-words:" . File
			Target["hotstrings"]["groups"][Category] := true
			for Section in Target["hotstrings"]["modules"][Category]
				Target["hotstrings"]["modules"][Category][Section] := true
		}
		Assert(HotstringExtensions_Register(Target, Packs, true) > 0)
		AssertEqual("Hello, world!", _UXF_Typed("helo★"))
		AssertEqual("→", _UXF_Typed("-->★"))
	}
}
Test("a user's own extension: its hotstrings are written once turned on (user-extension-folder)", _UXF_WritesItsHotstrings)
