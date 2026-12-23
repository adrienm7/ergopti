; hotstrings/engine/catalogue/extension_live.ahk

; ==============================================================================
; MODULE: Live Extension Pack Change
; DESCRIPTION:
; Makes the running driver use the extension packs found on disk now, as its next
; boot would, so installing or removing a layout keeps its window open.
;
; FEATURES & RATIONALE:
; 1. The switches are the boot's: every pack is seeded with its manifest default and
;    the stored configuration applies over it, on a separate map. Only the packs' own
;    leaves are then published, so no other setting of the session moves.
; 2. A pack that supplies a bundled category is left to a boot: those files are
;    routed once, and only Ergopti's own pack, which ships with the app, has any.
; 3. A refusal changes nothing. After it, or an error, the caller reloads the driver.
; ==============================================================================

#Requires AutoHotkey v2.0

; The feature maps that hold one entry per pack file.
global HOTSTRING_EXTENSION_NODES := ["groups", "modules"]
global HOTSTRING_EXTENSION_PREFIX := "ext:"

/**
 * Replaces the packs of this session and registers their hotstrings again.
 * @param {Array} Packs What HotstringExtensions_Scan finds now.
 * @param {Func} RebuildFn Registers every hotstring again; 1 when it did.
 * @param {Map} Options Test seams: "features" (the running map), "desired" (the stored
 *   choices), "master" () -> Boolean, "stored" (Packs) -> the map a boot would build.
 * @returns {Boolean} False when only a boot can apply these packs.
 */
HotstringExtensions_ApplyLive(Packs, RebuildFn, Options := Map()) {
	global Features, _HotstringExtensionPacks, _HotstringExtensionPaths, _HotstringBoundSources
	if !_HotstringExtensions_SameRoutes(HotstringExtensions_RouteBound(Packs), _HotstringBoundSources)
		return false
	Running := Options.Has("features") ? Options["features"] : Features
	Desired := Options.Has("desired") ? Options["desired"] : MasterGateDesiredFeatures(Running)
	MasterOn := Options.Get("master", () => IsCategoryGated("Hotstrings")).Call()
	Stored := Options.Get("stored", _HotstringExtensions_StoredFeatures).Call(Packs)
	PreviousCritical := Critical("On")
	try {
		_HotstringExtensions_PublishLeaves(Desired, Stored, Packs, true)
		if Running["hotstrings"] !== Desired["hotstrings"]
			_HotstringExtensions_PublishLeaves(Running, Stored, Packs, MasterOn)
		_HotstringExtensionPacks := Packs
		; The registration names the files of the packs it loads.
		_HotstringExtensionPaths := Map()
		; An updated layout keeps its categories: their delays and colours are read again.
		HotstringsResolveBumpGen()
	} finally Critical(PreviousCritical)
	return RebuildFn.Call() == 1
}

; The features a boot would build for these packs: defaults, then the stored choices.
_HotstringExtensions_StoredFeatures(Packs) {
	global ConfigurationFile
	Stored := ManifestBuildFeaturesMap()
	HotstringExtensions_Seed(Stored, Packs, ManifestDefaultFor)
	if ApplyConfigToml(Stored, ConfigurationFile) < 0
		throw Error("The configuration could not be read for the extension packs.")
	return Stored
}

; Replaces the pack leaves of one feature map; every other leaf stays the same object.
_HotstringExtensions_PublishLeaves(Target, Stored, Packs, MasterOn) {
	global HOTSTRING_EXTENSION_NODES, HOTSTRING_EXTENSION_PREFIX
	HotstringExtensions_Seed(Target, [], ManifestDefaultFor)
	for Name in HOTSTRING_EXTENSION_NODES {
		Node := Target["hotstrings"][Name], Gone := []
		for Category in Node {
			if InStr(Category, HOTSTRING_EXTENSION_PREFIX, true) == 1
				Gone.Push(Category)
		}
		for Category in Gone
			Node.Delete(Category)
	}
	for Pack in Packs {
		for PackFile in Pack.toml_files {
			Category := PackFile.category
			Target["hotstrings"]["groups"][Category] := MasterOn ? Stored["hotstrings"]["groups"][Category] : 0
			Sections := Map()
			for Section, Enabled in Stored["hotstrings"]["modules"][Category]
				Sections[Section] := MasterOn ? Enabled : 0
			Target["hotstrings"]["modules"][Category] := Sections
		}
	}
}

; Whether the packs supply the bundled categories exactly as this boot routed them.
_HotstringExtensions_SameRoutes(Found, Routed) {
	return _HotstringExtensions_RouteText(Found) == _HotstringExtensions_RouteText(Routed)
}

_HotstringExtensions_RouteText(Routes) {
	Text := ""
	for Category, Route in Routes {
		Text .= Category . "`t" . Route["path"] . "`t" . Route["extension"]
		for Section, Path in Route["sections"]
			Text .= "`t" . Section . "=" . Path
		Text .= "`n"
	}
	return Text
}
