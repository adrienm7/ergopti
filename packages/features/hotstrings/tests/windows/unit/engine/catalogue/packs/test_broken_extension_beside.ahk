; tests/unit/hotstrings/engine/catalogue/packs/test_broken_extension_beside.ahk

; ==============================================================================
; MODULE: Switches Beside a Broken Extension
; DESCRIPTION:
; An extension nobody can read is left out at the start. The others still switch
; on and off and still reset beside it, over the real files and the real journal;
; the broken one keeps its stored choices and its files, and its own switch is
; refused by its name.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../hotstrings/engine/catalogue/extension_packs.ahk
#Include %A_ScriptDir%/../hotstrings/engine/catalogue/scope.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

global _BXB_WORDS := '[[near]]`n"a" = "b"`n'
; The choices the user made while every extension could be read.
global _BXB_CHOICES := '[hotstrings.groups]`n"ext:named:words" = true`n"ext:partial:worse" = true`n"ext:other:words" = true`n'
	. '[hotstrings.modules."ext:named:words"]`nnear = true`n[hotstrings.modules."ext:partial:worse"]`nnear = true`n'
	. '[hotstrings.modules."ext:other:words"]`nnear = true`n'

; Extensions « good », « other » and « partial » beside a manifest that is no
; manifest (« named »), a lost bound file (« lost ») and a file that does not read.
_BXB_Files() {
	global _BXB_WORDS
	Lost := '[extension.hotstring_bindings.rolls]`ncategory = "rolls"`nfeature_section = "hotstrings.rolls"`nsource = "common"`n'
	return Map("packs\good\manifest.toml", "", "packs\good\hotstrings\words.toml", _BXB_WORDS,
		"packs\lost\manifest.toml", Lost, "packs\lost\hotstrings\words.toml", _BXB_WORDS,
		"packs\named\manifest.toml", "[extension]`nname = 5`n", "packs\named\hotstrings\words.toml", _BXB_WORDS,
		"packs\other\manifest.toml", "", "packs\other\hotstrings\words.toml", _BXB_WORDS,
		"packs\partial\manifest.toml", "", "packs\partial\hotstrings\words.toml", _BXB_WORDS,
		"packs\partial\hotstrings\worse.toml", _BXB_WORDS)
}

; Runs Body(World) over these files and a real config.toml. World.Do(Action)
; clicks once: it gives the status and the file the click leaves for the next start.
_BXB_World(Body, Files := _BXB_Files()) {
	_EXP_WithFiles(Files, Run)
	Run(Folder) {
		global _BXB_CHOICES
		Fixture := _ScopeOwnerFixture(_BXB_CHOICES), Told := [], Clicks := 0
		Fixture.options["roots"] := (*) => [Folder . "packs"]
		Do(Action) {
			Undo := 0
			Told.Length := 0, Clicks += 1, Fixture.options["stamp"] := "click-" . Clicks
			Fixture.options["reload"] := (_Success, _Bundle, Refused) => (Undo := Refused, true)
			Say(Module, Words, Values*) => Told.Push(StrReplace(Format(Words, Values*), Folder))
			Unread(_This, Path) => InStr(Path, "worse.toml") > 0
			try {
				Receipt := _HUI_With([[LoggerError, Say]], () => _EXP_WithPorts(Map(TOML_UnreadableFile, Unread), Action))
				return { status: Receipt["status"], text: FSReadUtf8Exact(Fixture.path), kept: FSReadUtf8Exact(Fixture.path) == Fixture.source }
			} finally {
				; The next click starts from the first choices again.
				if Undo
					_HUI_With([[LoggerError, (*) => 0]], () => Undo.Call("the scenario goes back"))
			}
		}
		try {
			Body.Call({ Do: (_This, Action) => Do(Action), options: Fixture.options, told: Told, folder: Folder, fixture: Fixture })
			for Path, Text in Files
				AssertExact(Text, FSReadUtf8Exact(Folder . Path), Path . " is never rewritten")
		} finally _ScopeOwnerCleanup(Fixture)
	}
}

; What the next start reads for one group and its section « near ».
_BXB_Choice(Text, Category) {
	Hotstrings := TOML_ParseDocument(Text).Get("hotstrings", Map())
	Groups := Hotstrings.Get("groups", Map()), Modules := Hotstrings.Get("modules", Map())
	Spell(Value) => Value is TOML_Bool ? Value.Value : Value
	return Spell(Groups.Get(Category, "-")) . " " . Spell(Modules.Get(Category, Map()).Get("near", "-"))
}

_BXB_BrokenKept(Text) {
	for Category in ["ext:named:words", "ext:partial:worse"]
		AssertExact("1 1", _BXB_Choice(Text, Category), Category . " keeps its stored choices")
}





; =================================
; =================================
; ======= 2/ The other ones =======
; =================================
; =================================

_BXB_OthersSwitch() {
	_BXB_World(Body)
	Body(World) {
		On := World.Do(() => HotstringExtensions_SetCategoryEnabled("ext:good:words", 1, World.options))
		AssertExact("pending 1 1", On.status . " " . _BXB_Choice(On.text, "ext:good:words"), "a file is switched on")
		_BXB_BrokenKept(On.text)
		Says := _HUI_Join(World.told, "`n")
		for Place in ["packs\lost'", "packs\named'", "packs\partial\hotstrings\worse.toml'"]
			AssertContains(Says, "'" . Place . " cannot be read and is skipped", "the log names what is broken")
		Off := World.Do(() => HotstringExtensions_SetCategoryEnabled("ext:other:words", 0, World.options))
		AssertExact("pending - -", Off.status . " " . _BXB_Choice(Off.text, "ext:other:words"), "and off")
		_BXB_BrokenKept(Off.text)
		One := World.Do(() => HotstringExtensions_SetEnabled("hotstrings.modules.ext:good:words.near", 1, World.options))
		AssertExact("pending - 1", One.status . " " . _BXB_Choice(One.text, "ext:good:words"), "one section")
		_BXB_BrokenKept(One.text)
		Whole := World.Do(() => HotstringsExtensionScopeApply("other", 0, World.options))
		AssertExact("pending - -", Whole.status . " " . _BXB_Choice(Whole.text, "ext:other:words"), "a whole extension")
		_BXB_BrokenKept(Whole.text)
	}
}
Test("broken beside: the other extensions switch on and off (broken-beside)", _BXB_OthersSwitch)

; A file that does not read costs that file: its extension still switches, whole.
_BXB_PartialExtension() {
	_BXB_World(Body)
	Body(World) {
		On := World.Do(() => HotstringsExtensionScopeApply("partial", 1, World.options))
		AssertExact("pending 1 1", On.status . " " . _BXB_Choice(On.text, "ext:partial:words"))
		Off := World.Do(() => HotstringsExtensionScopeApply("partial", 0, World.options))
		AssertExact("pending", Off.status)
		_BXB_BrokenKept(Off.text)
	}
}
Test("broken beside: an extension with one unreadable file switches the others (broken-beside)", _BXB_PartialExtension)





; ==================================
; ==================================
; ======= 3/ The broken ones =======
; ==================================
; ==================================

; A menu drawn before the extension broke still offers its switches.
_BXB_BrokenTold() {
	_BXB_World(Body)
	Body(World) {
		Options := World.options
		Rows := [["packs\named", () => HotstringExtensions_SetEnabled("hotstrings.groups.ext:named:words", 0, Options)],
			["packs\named", () => HotstringExtensions_SetEnabled("hotstrings.modules.ext:named:words.near", 0, Options)],
			["packs\named", () => HotstringExtensions_SetCategoryEnabled("ext:named:words", 0, Options)],
			["packs\named", () => HotstringsExtensionScopeApply("named", 0, Options)],
			["packs\lost", () => HotstringsExtensionScopeApply("lost", 1, Options)],
			["packs\partial\hotstrings\worse.toml", () => HotstringExtensions_SetEnabled("hotstrings.modules.ext:partial:worse.near", 0, Options)],
			["packs\partial\hotstrings\worse.toml", () => HotstringExtensions_SetCategoryEnabled("ext:partial:worse", 0, Options)]]
		for Row in Rows {
			Seen := World.Do(Row[2])
			AssertExact("refused 1", Seen.status . " " . Seen.kept, "click " . A_Index . " writes nothing")
			AssertContains(_HUI_Join(World.told, "`n"), "'" . Row[1] . "' cannot be read, its stored choices stay as they are: ", "click " . A_Index)
		}
		; Healthy names that only look like a broken one, and one that is gone.
		for Path in ["hotstrings.groups.ext:nam:words", "hotstrings.groups.ext:partial:wors", "hotstrings.groups.ext:gone:words"] {
			AssertExact("refused", World.Do(HotstringExtensions_SetEnabled.Bind(Path, 1, Options)).status)
			Says := _HUI_Join(World.told, "`n")
			AssertContains(Says, "The extension no longer owns this preference.", Path)
			AssertFalse(InStr(Says, "its stored choices stay"), Path . " is not called broken")
		}
	}
}
Test("broken beside: the broken extension is refused by its name (broken-beside)", _BXB_BrokenTold)

; A folder of extensions that does not list may hold any extension not found.
_BXB_UnlistedRoot() {
	_BXB_World(Body)
	Body(World) {
		FileAppend("", World.folder . "file")
		World.options["roots"] := (*) => [World.folder . "file", World.folder . "packs"]
		Good := World.Do(() => HotstringExtensions_SetCategoryEnabled("ext:good:words", 1, World.options))
		AssertExact("pending 1 1", Good.status . " " . _BXB_Choice(Good.text, "ext:good:words"))
		AssertExact("refused", World.Do(() => HotstringExtensions_SetCategoryEnabled("ext:gone:words", 1, World.options)).status)
		AssertContains(_HUI_Join(World.told, "`n"), "'file' cannot be read, its stored choices stay as they are: ")
	}
}
Test("broken beside: a folder that does not list stops no other switch (broken-beside)", _BXB_UnlistedRoot)





; =============================
; =============================
; ======= 4/ The resets =======
; =============================
; =============================

; Clears or restores every hotstring setting over the extensions of the world.
_BXB_Reset(World, Mode) {
	Options := World.options
	Options["override_path"] := World.fixture.directory . "\overrides.toml"
	Options["personal_path"] := World.fixture.directory . "\personal.toml"
	Options["category_gate_paths"] := (*) => [], Options["live"] := 0
	Ports := Map(_HCW_BuildCategoryList, (*) => [], _HotstringExtensions_CurrentRoots, (*) => [World.folder . "packs"])
	return World.Do(() => _SFI_WithPorts(Ports, () => HotstringsScopeApply(Mode, Options)))
}

_BXB_ResetsGoOn() {
	_BXB_World(Body)
	Body(World) {
		Cleared := _BXB_Reset(World, "clear")
		AssertExact("pending - -", Cleared.status . " " . _BXB_Choice(Cleared.text, "ext:other:words"), "a clear switches the others off")
		_BXB_BrokenKept(Cleared.text)
		Restored := _BXB_Reset(World, "recommended")
		AssertExact("pending 1 1", Restored.status . " " . _BXB_Choice(Restored.text, "ext:good:words"), "a restore switches the others on")
		_BXB_BrokenKept(Restored.text)
	}
}
Test("broken beside: a reset spares the broken extension and resets the others (broken-beside)", _BXB_ResetsGoOn)

; The later of two extensions that supply one built-in section runs nowhere: the
; reset follows the running hotstrings, which hold no switch for it.
_BXB_SecondOwner() {
	global _BXB_WORDS
	Bound := '[extension.hotstring_bindings.mine]`ncategory = "magic_key"`nfeature_section = "hotstrings.magic_key"`nsource = "common"`nsections = ["near"]`n'
	Files := Map()
	for Id in ["named", "other"]
		Files["packs\" . Id . "\manifest.toml"] := Bound, Files["packs\" . Id . "\hotstrings\mine.toml"] := _BXB_WORDS,
			Files["packs\" . Id . "\hotstrings\words.toml"] := _BXB_WORDS
	_BXB_World(Body, Files)
	Body(World) {
		Seen := _BXB_Reset(World, "clear")
		AssertExact("pending - -", Seen.status . " " . _BXB_Choice(Seen.text, "ext:named:words"), "the first one runs and is reset")
		AssertExact("1 1", _BXB_Choice(Seen.text, "ext:other:words"), "the one left out keeps its choices")
	}
}
Test("broken beside: a reset leaves out the second owner of a section (broken-beside)", _BXB_SecondOwner)
