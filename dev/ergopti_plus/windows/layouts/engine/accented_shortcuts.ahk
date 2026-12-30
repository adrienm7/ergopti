; layouts/engine/accented_shortcuts.ahk

; ==============================================================================
; MODULE: Accented-letter shortcuts on any keyboard layout
; DESCRIPTION:
; Lets every modifier combination but the typing layers (base, Shift, AltGr,
; Shift+AltGr) on a key that types an accented letter directly act as the same
; chord on the Latin letter the user picked: Ctrl+é → Ctrl+C on an AZERTY,
; BÉPO or OS-installed Ergopti layout, whose accented keys would otherwise send
; shortcuts no application binds. The key that types ★ directly joins them
; (maintainer's decision of 2026-11-21): with « s », Ctrl+★ saves.
;
; FEATURES & RATIONALE:
; 1. Layout-driven, not position-driven: the Ergopti emulation remaps fixed
;    scancodes, which are wrong for every other layout. Here each installed
;    layout is asked which key types the letter WITHOUT Shift or AltGr; a letter
;    that needs either (every accent on QWERTY, ê on AZERTY) gets no shortcut.
; 2. Checked against the live layout on every press: the hotkeys cover the
;    union of the installed layouts' keys, and the HotIf predicate re-resolves
;    the key in the foreground window's current layout. Switching AZERTY →
;    QWERTY therefore gives Ctrl+2 back instead of turning it into Ctrl+C.
; 3. AltGr is left alone: Ctrl+Alt is AltGr on these layouts, so it is not in
;    the prefix list and dead keys such as AltGr+é keep working.
; 4. Only used when the Ergopti base layer is not emulated — the emulation
;    already remaps its own accented keys (layout.ahk). The chords are
;    registered whatever its switch and stand down while its hotkeys are on
;    (LayoutEmulationIsOn), so the switch applies live.
; 5. No letter by default (maintainer decision of 2026-12-14): an unset
;    [shortcuts.<id>] letter leaves the chord to the layout. The emulated
;    Ergopti layout defines its own letters (AccentedShortcutLayoutLetter, from
;    _shared/layouts/data/ergopti_shortcut_letters.json); an OS layout defines
;    none, so its chord stays the accented key's. A picked letter overrides
;    both.
; ==============================================================================

#Requires AutoHotkey v2.0

; Feature id → the letter its key types directly. The feature ids are
; Features["shortcuts"][Id]; "star" is the real ★, never the configured magic key.
global ACCENTED_SHORTCUT_LETTERS := Map(
	"e_grave", "è",
	"e_circ", "ê",
	"e_acute", "é",
	"a_grave", "à",
	"star", "★"
)

; Every modifier chord remapped: each non-empty set of Ctrl, Alt and Win, with
; or without Shift (maintainer decision of 2026-12-14). AltGr (^!) is
; deliberately excluded: Ctrl with Alt is the left pair (<^<!, never AltGr's
; LCtrl+RAlt), so dead keys such as AltGr+é keep working, and sends Ctrl+Alt
; and the logical key as every chord of two modifiers does on Linux (SCD-2,
; decided by the maintainer on 2026-11-11): Ctrl+Alt+é sends Ctrl+Alt+C.
global ACCENTED_SHORTCUT_PREFIXES := AccentedShortcutChordPrefixes()

/**
 * Every AHK hotkey prefix of a non-typing modifier combination, derived from the
 * modifier sets rather than listed: the four typing layers (none, Shift, AltGr,
 * Shift+AltGr) are the only combinations left out.
 * @returns {Array} 14 prefixes, "^" to "<^<!#+".
 */
AccentedShortcutChordPrefixes() {
	Prefixes := []
	for Ctrl in [false, true]
		for Alt in [false, true]
			for Win in [false, true] {
				if !(Ctrl || Alt || Win)
					continue
				Prefix := (Ctrl && Alt) ? "<^<!" : (Ctrl ? "^" : "") . (Alt ? "!" : "")
				Prefix .= Win ? "#" : ""
				Prefixes.Push(Prefix, Prefix . "+")
			}
	return Prefixes
}

; Layout handle and effective digit-access policy → Map(scancode → feature id).
global _AccentedShortcutLayoutCache := Map()
global _AccentedShortcutRegistered := false





; =======================================
; =======================================
; ======= 1/ Layout introspection =======
; =======================================
; =======================================

; Returns the scancode of the key that types Char with no Shift, Ctrl or Alt in
; the given layout, or 0 when the letter is not directly accessible there.
; @param Char {String} One character.
; @param Hkl {Integer} Keyboard layout handle.
; @returns {Integer} Scancode, or 0.
AccentedShortcutDirectScanCode(Char, Hkl) {
	return KS_DirectScanCodeForChar(Hkl, Char)
}

; Maps each directly-typed accented letter of one layout to its scancode.
; @param Hkl {Integer} Keyboard layout handle.
; @param ScanCodeFn {Func} (Char, Hkl) → scancode; injectable for tests.
; @param DigitAccess {Boolean|unset} Effective digit override; live by default.
; @returns {Map} Scancode → feature id.
AccentedShortcutKeysForLayout(Hkl, ScanCodeFn := AccentedShortcutDirectScanCode, DigitAccess := unset) {
	global ACCENTED_SHORTCUT_LETTERS
	; « Chiffres en accès direct » swaps the top row of a layout whose digits sit
	; behind Shift (AZERTY, BÉPO): its accents then need Shift, so they are no
	; longer direct and Ctrl+that key must stay Ctrl+digit.
	if !IsSet(DigitAccess)
		DigitAccess := _AccentedShortcutDigitAccessEnabled(Hkl)
	DigitRowSwapped := DigitAccess
		&& ScanCodeFn.Call("1", Hkl) == 0
	Keys := Map()
	for Id, Char in ACCENTED_SHORTCUT_LETTERS {
		Sc := ScanCodeFn.Call(Char, Hkl)
		if !(Sc is Integer) || Sc <= 0 || Keys.Has(Sc)
			continue
		if DigitRowSwapped && Sc >= 0x02 && Sc <= 0x0B
			continue
		Keys[Sc] := Id
	}
	return Keys
}

; Whether « digits first » is in effect on layout Hkl (it is inert where it
; cannot reorder that layout's row).
_AccentedShortcutDigitAccessEnabled(Hkl) {
	global Features
	return IsSet(Features) && Features.Has("layout")
		&& NumberRowEffectiveMode(Hkl) == "digits"
}

_AccentedShortcutKeysCached(Hkl, ScanCodeFn := AccentedShortcutDirectScanCode, DigitAccess := unset) {
	global _AccentedShortcutLayoutCache
	if !IsSet(DigitAccess)
		DigitAccess := _AccentedShortcutDigitAccessEnabled(Hkl)
	; The policy changes live, including when the Layout master switches off.
	; One HKL can therefore own two different effective shortcut maps.
	CacheKey := Hkl . "|" . (DigitAccess ? "digits" : "native")
	if !_AccentedShortcutLayoutCache.Has(CacheKey)
		_AccentedShortcutLayoutCache[CacheKey] := AccentedShortcutKeysForLayout(Hkl, ScanCodeFn, DigitAccess)
	return _AccentedShortcutLayoutCache[CacheKey]
}

; Registration covers native accents even when digits currently hide them.
; The live criterion decides each press, so switching back needs no reload.
_AccentedShortcutRegistrationKeys(Hkl) {
	return _AccentedShortcutKeysCached(Hkl, AccentedShortcutDirectScanCode, false)
}

_AccentedShortcutForegroundLayout() {
	; 0 without a foreground window; the layout probes then fall back to the
	; calling thread's own layout.
	return GetForegroundKeyboardLayout()
}





; =============================================
; =============================================
; ======= 2/ Configuration and dispatch =======
; =============================================
; =============================================

/**
 * The letter the user picked for an accented key, or "" while it is unset and
 * the layout decides. Anything but one letter a-z reads as unset.
 * @param Id {String} Feature id, e.g. "e_acute".
 * @returns {String}
 */
AccentedShortcutTargetLetter(Id) {
	global Features
	if !IsSet(Features) || !Features.Has("shortcuts")
			|| !Features["shortcuts"].Has(Id)
		return ""
	Entry := Features["shortcuts"][Id]
	Letter := (Entry is Map) ? Entry.Get("letter", "") : ""
	return (Letter is String) && RegExMatch(Letter, "D)^[a-z]$") ? Letter : ""
}

/**
 * The letter the emulated Ergopti layout gives an accented key's chords, the
 * one source of the Windows and Linux emulations.
 * @param Id {String} Feature id.
 * @returns {String} One letter a-z.
 * @throws {Error} When the shared table lacks the id.
 */
AccentedShortcutLayoutLetter(Id) {
	Letters := _AccentedShortcutLayoutLetters()
	if !Letters.Has(Id)
		throw Error("The Ergopti shortcut letters lack " . Id . ".")
	return Letters[Id]
}

/**
 * The letter an emulated Ergopti layout gives an accented key right now, for
 * the menu's default row: "" on an OS layout, which defines none, and for a
 * key the emulated variant lacks (★ outside Ergopti+).
 * @param Id {String} Feature id.
 * @returns {String}
 */
AccentedShortcutEmulatedLayoutLetter(Id) {
	global KLE_Ergopti
	if LayoutEmulationIsOn() && ErgoptiShortcutKeyIsEmulated(Id)
		return ErgoptiShortcutDefaultLetter(Id)
	if !IsSet(KLE_Ergopti) || !KeylayoutEmulation_IsActive()
		return ""
	; Another layout's shortcuts replace the letter the emulated layout defines.
	Cells := ShortcutLayout_Cells()
	Sc := Cells ? KeylayoutEmulation_AccentedScan(Id) : ""
	if Sc != "" && Cells.Has(Sc)
		return Cells[Sc]
	return KLE_Ergopti ? AccentedShortcutLayoutLetter(Id) : ""
}

_AccentedShortcutLayoutLetters() {
	global _SharedDir, ACCENTED_SHORTCUT_LETTERS
	static Letters := 0
	if IsObject(Letters)
		return Letters
	Path := _SharedDir . "\layouts\data\ergopti_shortcut_letters.json"
	Root := JsonParse(FSReadStrict(Path))
	if !(Root is Map) || !Root.Has("letters") || !(Root["letters"] is Map)
		throw Error("The Ergopti shortcut letters are malformed: " . Path)
	Read := Map()
	for Id in ACCENTED_SHORTCUT_LETTERS {
		Letter := Root["letters"].Get(Id, "")
		if !(Letter is String) || !RegExMatch(Letter, "D)^[a-z]$")
			throw Error("The Ergopti shortcut letter of " . Id . " is not one letter a-z: " . Path)
		Read[Id] := Letter
	}
	Letters := Read
	return Letters
}

; Resolves a fired hotkey name ("^+SC003") against a layout's direct keys.
; @param HotkeyName {String} ThisHotkey as AHK reports it.
; @param Keys {Map} Scancode → feature id for the live layout.
; @returns {String} The target letter, or "" when this press is not ours.
AccentedShortcutResolve(HotkeyName, Keys) {
	if !RegExMatch(HotkeyName, "i)SC([0-9A-F]{3})$", &Match)
		return ""
	Sc := Integer("0x" . Match[1])
	if !Keys.Has(Sc)
		return ""
	if _AccentedShortcutYieldsToStarSlot(HotkeyName, Keys[Sc])
		return ""
	return AccentedShortcutTargetLetter(Keys[Sc])
}

; Win+★ belongs to the ★ key's slot (keyboard/engine/star_slot.ahk) while it holds an
; action: an assigned shortcut keeps its chord, as for every other key.
_AccentedShortcutYieldsToStarSlot(HotkeyName, Id) {
	global KeyboardShortcutAssignments
	if Id != "star" || !InStr(SubStr(HotkeyName, 1, StrLen(HotkeyName) - 5), "#")
		return false
	return IsSet(KeyboardShortcutAssignments) && (KeyboardShortcutAssignments is Map)
		&& KeyboardShortcutAssignments.Get(StarSlot()["id"], "none") != "none"
}

_AccentedShortcutIsActive(HotkeyName) {
	; Criterion variants outrank the emulation's global chords: stand down first.
	if LayoutEmulationIsOn()
		return false
	return AccentedShortcutResolve(HotkeyName,
		_AccentedShortcutKeysCached(_AccentedShortcutForegroundLayout())) != ""
}

_AccentedShortcutEmit(HotkeyName) {
	Letter := AccentedShortcutResolve(HotkeyName,
		_AccentedShortcutKeysCached(_AccentedShortcutForegroundLayout()))
	if (Letter == "")
		return
	Critical("On")
	; {Blind} keeps the held Ctrl/Alt/Win/Shift, so the chord moves to Letter.
	SendEvent("{Blind}" . Letter)
}

; Registers the chords on every key that types an accented letter directly in
; at least one installed layout, whether its shortcut is on or not. Called once
; at load, whatever the Ergopti base layer: the criterion stands down while it
; is emulated.
; @param Layouts {Array} Installed layouts; injectable for tests.
; @param HotkeyFn {Func} Hotkey registrar; injectable for tests.
; @param HotIfFn {Func} HotIf selector; injectable for tests.
; @param KeysFn {Func} Hkl → Map(scancode → feature id); injectable for tests.
; @returns {Integer} Number of hotkeys registered.
AccentedShortcuts_Register(Layouts := unset, HotkeyFn := Hotkey, HotIfFn := HotIf,
		KeysFn := _AccentedShortcutRegistrationKeys) {
	global ACCENTED_SHORTCUT_PREFIXES, ACCENTED_SHORTCUT_LETTERS, _AccentedShortcutRegistered
	if _AccentedShortcutRegistered
		throw Error("Accented-letter shortcuts are already registered.")
	if !IsSet(Layouts)
		Layouts := KS_InstalledKeyboardLayouts()
	ScanCodes := Map()
	; Every accented key, its shortcut on or off: the criterion reads the
	; switch and the letter at each press, so a letter picker or the switch
	; applies live instead of reloading (menu-live-apply-2026-12-09).
	for Hkl in Layouts
		for Sc, Id in KeysFn.Call(Hkl)
			if ACCENTED_SHORTCUT_LETTERS.Has(Id)
				ScanCodes[Sc] := true
	Count := 0
	HotIfFn.Call(_AccentedShortcutIsActive)
	try {
		for Sc in ScanCodes {
			for Prefix in ACCENTED_SHORTCUT_PREFIXES {
				HotkeyFn.Call(Prefix . Format("SC{:03X}", Sc),
					_AccentedShortcutEmit, "I2")
				Count += 1
			}
		}
	} finally HotIfFn.Call()
	_AccentedShortcutRegistered := true
	try LoggerInfo("AccentedShortcuts",
		"{1} accented-letter chord(s) registered on {2} key(s) across {3} layout(s).",
		Count, ScanCodes.Count, Layouts.Length)
	return Count
}
