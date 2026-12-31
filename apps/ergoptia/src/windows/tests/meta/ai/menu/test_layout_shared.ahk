; tests/meta/ai/menu/test_layout_shared.ahk

; ==============================================================================
; MODULE: Shared LLM Menu Layout Contract Test
; DESCRIPTION:
; The IA submenu's row ORDER and disabled-when-off POLICY are a single shared
; source of truth — the menu manifest's ``llm_menu`` key — consumed by BOTH the
; Windows renderer (LLM_Menu_Build via _LLM_Menu_EmitRow) and the macOS renderer
; (init.lua build_item). This test pins that contract so the two menus can never
; drift again (a greying mismatch between them was the bug that motivated it):
;
;   1. The manifest declares exactly the canonical rows, in order, with the
;      correct disabled_when_off policy (backend + model usable while off; the
;      rest greyed).
;   2. The Windows built-in fallback (_LLM_MenuLayout_Fallback) mirrors the
;      manifest exactly — a second copy that exists only for resilience must not
;      drift.
;   3. LLM_Menu_Build is actually spec-DRIVEN (loops _LLM_MenuLayout_Rows() and
;      dispatches via _LLM_Menu_EmitRow) rather than hardcoding the row list.
;   4. _LLM_Menu_EmitRow answers every canonical id, so a renamed row cannot
;      silently fall through to the "unknown row id" branch and vanish.
;   5. The retired second description has not come back.
;
; MOVED 2026-08-07: this contract used to read common/ai/data/menu_layout.json,
; a spec file of its own. One menu therefore had TWO shared descriptions — that
; file and the manifest's ``llm_menu`` key, which described a two-row menu only
; Linux drew — and neither mentioned the other. The rows now live in the manifest
; with the rest of the menu tree, and assertion 5 below is what stops a second
; description from being reintroduced.
;
; The macOS conformance half lives in macos/tests/test_llm_menu_layout_shared.lua.
; ==============================================================================

#Requires AutoHotkey v2.0




; ==================================================
; ======= 1/ Canonical contract (the truth) ========
; ==================================================

; The canonical row order + greying policy. Index order IS the menu order.
; disabled_when_off: true = greyed while the feature is off, every row by the
; category-off rule of 2026-11-02. Mirrors macOS is_disabled vs paused.
_LMLS_Canonical() {
	return [
		Map("id", "llm_model",               "off", true),
		Map("id", "llm_profile",             "off", true),
		Map("id", "llm_trigger",             "off", true),
		Map("id", "llm_generation_settings", "off", true),
		Map("id", "llm_display",             "off", true),
		Map("id", "llm_navigation",          "off", true),
		Map("id", "llm_ollama_runtime",      "off", true)
	]
}

_LMLS_SharedDir() {
	SplitPath(A_ScriptDir, , &WindowsDir)
	return WindowsDir . "\..\common"
}

; The manifest rows this platform renders: the llm_menu rows visible on "ahk" that
; declare ``disabled_when_off`` (the model and profile ``list`` rows and the
; declared ``group`` rows). Separators, commands and boundary lists are not
; settings rows and are filtered out here exactly as _LLM_MenuLayout_Rows()
; filters them at runtime.
_LMLS_ManifestRows(Source := unset) {
	path := _LMLS_SharedDir() . "\menu\_generated\menu_manifest.json"
	content := IsSet(Source) ? Source : ""
	if !IsSet(Source)
		try content := FileRead(path, "UTF-8")
	Assert(content != "", "common/menu/_generated/menu_manifest.json must be readable")
	parsed := JsonParse(content)
	Assert(parsed is Map && parsed.Has("llm_menu"), "menu_manifest.json must have an 'llm_menu' array")
	Rows := []
	for _, Entry in parsed["llm_menu"] {
		if !(Entry is Map) or !Entry.Has("type") or !Entry.Has("disabled_when_off")
			continue
		Visible := true
		if Entry.Has("platforms") {
			Visible := false
			for _, P in Entry["platforms"] {
				if (P == "ahk") {
					Visible := true
					break
				}
			}
		}
		if Visible
			Rows.Push(Entry)
	}
	return Rows
}




; ==================================================
; ======= 2/ Contract assertions ===================
; ==================================================

; The manifest must declare exactly the canonical rows, in order, with the
; correct policy — this is the source of truth both platforms read.
_LMLS_ManifestMatchesCanonical() {
	rows := _LMLS_ManifestRows()
	canon := _LMLS_Canonical()
	Assert(rows.Length == canon.Length,
		"llm_menu must declare exactly " . canon.Length . " Windows row(s) — found " . rows.Length)
	for i, c in canon {
		Assert(rows[i]["id"] == c["id"],
			"llm_menu row " . i . " must be '" . c["id"] . "' (order is the menu order)")
		Assert((rows[i]["disabled_when_off"] = true) == (c["off"] = true),
			"llm_menu row '" . c["id"] . "' disabled_when_off must be " . (c["off"] ? "true" : "false")
			. " (backend/model stay usable while off; the rest grey out — macOS parity)")
		Assert(!rows[i].Has("health_dot"),
			"llm_menu row '" . c["id"] . "' must not carry a health dot — the AI title does")
	}
}
Test("llm-menu-layout-shared: the manifest matches the canonical row order + greying policy", _LMLS_ManifestMatchesCanonical)

; The Windows fallback array must mirror the manifest exactly — it exists only so
; a missing/corrupt manifest still renders a menu, and must never become a 2nd truth.
_LMLS_FallbackMirrorsManifest() {
	Seg := _DriverFuncBody("_LLM_MenuLayout_Fallback")
	Assert(Seg != "", "_LLM_MenuLayout_Fallback() must exist in menu_main.ahk")
	for _, c in _LMLS_Canonical() {
		; Tolerate variable inner spacing: assert the id and its bool co-occur in the body.
		idTok  := '"id", "' . c["id"] . '"'
		boolTok := '"disabled_when_off", ' . (c["off"] ? "true" : "false")
		Assert(InStr(Seg, idTok) > 0,
			"_LLM_MenuLayout_Fallback must contain row id '" . c["id"] . "'")
		Assert(InStr(Seg, idTok) > 0 and InStr(Seg, boolTok) > 0,
			"_LLM_MenuLayout_Fallback row '" . c["id"] . "' must carry disabled_when_off=" . (c["off"] ? "true" : "false") . " (mirror the manifest)")
	}
}
Test("llm-menu-layout-shared: Windows fallback mirrors the manifest", _LMLS_FallbackMirrorsManifest)

; Row construction must be spec-DRIVEN: it loops the shared rows and dispatches
; each via _LLM_Menu_EmitRow, rather than hardcoding the settings-row list
; inline. Rows live in LLM_Menu_BuildSubmenu (LLM_Menu_Build only publishes).
_LMLS_BuildIsSpecDriven() {
	Seg := _DriverFuncBody("LLM_Menu_BuildSubmenu")
	Assert(Seg != "", "LLM_Menu_BuildSubmenu() must exist in menu_main.ahk")
	Assert(InStr(Seg, "_LLM_MenuLayout_Rows()") > 0,
		"LLM_Menu_BuildSubmenu must read the row list from _LLM_MenuLayout_Rows() (the shared spec) — not hardcode it")
	Captured := _DriverFuncBody("_LLM_Menu_EmitCapturedRow")
	Assert(Captured != "", "the bound native row owner must exist")
	Assert(_LMLS_ExecutableCall(Seg, "MenuRenderer_Build"), "actual canonical orchestration must execute")
	Assert(_LMLS_ExecutableCall(Seg, "_LLM_Menu_EmitCapturedRow.Bind"), "row binding must be executable source")
	Assert(_LMLS_ExecutableCall(Captured, "_LLM_Menu_EmitRow"), "the captured callback reaches the actual native dispatch")
	Assert(InStr(Seg, "_LLM_Menu_EmitCapturedRow.Bind(") > 0 && InStr(_DriverFuncBody("_LLM_Menu_EmitCapturedRow"), "_LLM_Menu_EmitRow(") > 0,
		"LLM_Menu_BuildSubmenu must dispatch each row via _LLM_Menu_EmitRow so order + greying come from the shared spec")
}
Test("llm-menu-layout-shared: LLM_Menu_Build is driven by the shared layout spec", _LMLS_BuildIsSpecDriven)

; Every declared row must have a case in the dispatch. Without this, renaming a
; row in the manifest leaves the driver answering nothing for it: the row falls
; through to the "unknown row id" warning and simply disappears from the menu,
; which is silent to a user who never reads the log.
_LMLS_DispatchAnswersEveryRow() {
	Seg := _DriverFuncBody("_LLM_Menu_EmitRow")
	Groups := _DriverFuncBody("_LLM_Menu_GroupBuilders")
	Assert(Seg != "", "_LLM_Menu_EmitRow() must exist in menu_main.ahk")
	Assert(Groups != "", "_LLM_Menu_GroupBuilders() must exist in menu_main.ahk")
	for _, Row in _LMLS_ManifestRows() {
		CaseLine := 'case "' . Row["id"] . '":'
		if Row["type"] == "group" {
			; A declared group is drawn by the renderer from its builder: a second
			; native case would be a dead row site the manifest no longer reaches.
			Assert(InStr(Groups, '"' . Row["id"] . '", LLM_Menu_Build') > 0,
				"_LLM_Menu_GroupBuilders must build the declared group '" . Row["id"]
				. "' — an unbuilt group renders with nothing under it")
			Assert(InStr(Seg, CaseLine) == 0,
				"_LLM_Menu_EmitRow must not draw the declared group '" . Row["id"] . "' natively")
		} else {
			Assert(InStr(Seg, CaseLine) > 0,
				"_LLM_Menu_EmitRow must answer the declared row '" . Row["id"]
				. "' — an unanswered id is dropped with only a log line to show for it")
		}
	}
}
Test("llm-menu-layout-shared: the dispatch answers every declared row", _LMLS_DispatchAnswersEveryRow)

; The health dot sits on the AI title (maintainer, 2026-10-29), from the glyphs
; the manifest's top-level ``llm`` entry declares for every driver: no settings
; row draws one, and the tray title reads the declaration instead of a literal.
_LMLS_HealthDotOnTitle() {
	Emit := _DriverFuncBody("_LLM_Menu_EmitRow")
	for _, Glyph in ["🟢", "🟡", "🔴"]
		Assert(InStr(Emit, Glyph) == 0, "_LLM_Menu_EmitRow must not draw the health dot " . Glyph)
	Title := _DriverFuncBody("LLM_Menu_TrayTitle")
	Assert(Title != "", "LLM_Menu_TrayTitle() must exist")
	Assert(InStr(Title, "MenuManifest_LoadTopLevel()") > 0 && InStr(Title, '"health_dot"') > 0,
		"LLM_Menu_TrayTitle must read the dot from the manifest's top-level llm entry")
	for _, Glyph in ["🟢", "🟡", "🔴"]
		Assert(InStr(Title, Glyph) == 0, "LLM_Menu_TrayTitle must not hardcode " . Glyph)
	Dots := 0
	for _, Entry in MenuManifest_LoadTopLevel()
		if (Entry is Map) && Entry.Get("id", "") == "llm"
			Dots := Entry.Get("health_dot", 0)
	Assert(Dots is Map, "the top-level llm entry must declare its health_dot glyphs")
	AssertEqual("🟢", Dots["ready"], "ready glyph")
	AssertEqual("🟡", Dots["warming"], "warming glyph")
	AssertEqual("🔴", Dots["unreachable"], "unreachable glyph")
}
Test("llm-menu-layout-shared: the health dot sits on the AI title", _LMLS_HealthDotOnTitle)

; The retired spec file must stay retired. Two shared descriptions of one menu is
; the state this migration ended; a reintroduced menu_layout.json would drift from
; the manifest with nothing comparing them.
_LMLS_NoSecondDescription() {
	path := _LMLS_SharedDir() . "\ai\data\menu_layout.json"
	Assert(!FileExist(path),
		"common/ai/data/menu_layout.json must not exist — the IA menu is described in the "
		. "menu manifest's llm_menu key, and a second shared description would drift from it")
}
Test("llm-menu-layout-shared: the retired second description has not come back", _LMLS_NoSecondDescription)

; AHK identifiers accept all non-ASCII code units; quoted data is not authority.
_LMLS_ExecutableCall(Source, Name) {
	Code := _DriverMaskNonCode(&Source)
	Identifier := "A-Za-z0-9_\x{80}-\x{10FFFF}"
	return RegExMatch(Code, "(?<![" . Identifier . ".])\Q" . Name . "\E(?![" . Identifier . "])[ \t]*\(") > 0
}
_LMLS_CurrentGroupSourceAndDataControls() {
	Build := _DriverFuncBody("LLM_Menu_BuildSubmenu")
	Capture := _DriverFuncBody("_LLM_Menu_EmitCapturedRow")
	Assert(_LMLS_ExecutableCall(Build, "MenuRenderer_Build"))
	Assert(_LMLS_ExecutableCall(Capture, "_LLM_Menu_EmitRow"))
	for Name in ["MenuRenderer_Build", "_LLM_Menu_EmitRow"] {
		AssertFalse(_LMLS_ExecutableCall('; ' . Name . '()`nreturn false', Name), "commented source cannot credit a native owner")
		AssertFalse(_LMLS_ExecutableCall('Value := "' . Name . '()"`nreturn false', Name), "quoted source cannot credit a native owner")
		AssertFalse(_LMLS_ExecutableCall('Unrelated' . Name . '()', Name), "a longer native callable cannot borrow identity")
		AssertTrue(_LMLS_ExecutableCall(Name . '()', Name), "the same canonical callable remains admitted")
	}
	_LMLS_CurrentRowTypesPolicy(_LMLS_ManifestRows())
}

; The five fixed parents are declared groups (the app's Ollama joined them for
; OLL-11); the model and profile rows are declared lists whose native providers
; supply row DATA.
_LMLS_CurrentRowTypesPolicy(Rows) {
	Groups := 0
	for Row in Rows {
		if Row["id"] == "llm_trigger" || Row["id"] == "llm_display" || Row["id"] == "llm_navigation"
			|| Row["id"] == "llm_generation_settings" || Row["id"] == "llm_ollama_runtime" {
			AssertEqual("group", Row["type"], "fixed LLM parents require shared group ownership")
			Groups += 1
		} else AssertEqual("list", Row["type"], "the model and profile rows are list rows whose providers supply DATA")
	}
	AssertEqual(5, Groups, "exactly the selected genuine fixed parents have shared group ownership")
}
Test("llm-menu-layout-shared: true canonical groups require executable native source owners", _LMLS_CurrentGroupSourceAndDataControls)


; Withdraw each current row's declared route without deriving expected types.
_LMLS_CurrentRowTypeWithdrawalControls() {
	_LMLS_ManifestMatchesCanonical()
	Rows := _LMLS_ManifestRows()
	_LMLS_CurrentInventoryPolicy(Rows)
	AssertEqual(_LMLS_Canonical().Length, Rows.Length, "all current Windows settings rows enter the route controls")
	_LMLS_CurrentRowTypesPolicy(Rows)
	for Index, Original in Rows {
		Mutant := []
		for Row in Rows
			Mutant.Push(Row.Clone())
		Mutant[Index]["type"] := Original["type"] == "group" ? "list" : "group"
		ExpectedMessage := Original["type"] == "group"
			? "fixed LLM parents require shared group ownership - expected: <group>, actual: <list>"
			: "the model and profile rows are list rows whose providers supply DATA - expected: <list>, actual: <group>"
		Refused := false
		try _LMLS_CurrentRowTypesPolicy(Mutant)
		catch as PolicyFailure {
			if Type(PolicyFailure) != "Error" || PolicyFailure.Message != ExpectedMessage
				throw PolicyFailure
			Refused := true
		}
		AssertTrue(Refused, "changing one current row's declared route must be refused: " . Original["id"])
	}
}
Test("llm-menu-layout-shared: every current declared native route rejects its type withdrawal", _LMLS_CurrentRowTypeWithdrawalControls)

; The model selector page (2026-10-27) left six handwritten canonical rows:
; the Backend row joined the page. The app's Ollama (OLL-11) made it seven.
; Pin their complete inventory before withdrawing any genuine current route.
_LMLS_CurrentInventoryPolicy(Rows) {
	Canonical := _LMLS_Canonical()
	Types := ["list", "list", "group", "group", "group", "group", "group"]
	AssertEqual(Canonical.Length, Types.Length, "one handwritten route type per canonical row")
	AssertEqual(Canonical.Length, Rows.Length, "current LLM inventory row count")
	for Index, Expected in Canonical {
		AssertEqual(Expected["id"], Rows[Index]["id"], "current LLM inventory IDs and order")
		AssertEqual(Types[Index], Rows[Index]["type"], "current LLM inventory exact route type")
		AssertEqual(Expected["off"], Rows[Index]["disabled_when_off"], "current LLM inventory exact off policy")
		AssertFalse(Rows[Index].Has("health_dot"), "current LLM inventory carries no row health dot")
	}
}

; Locate mutation targets in real captured JSON; expected IDs never come from it.
_LMLS_SourceRowIndex(Parts, Id) {
	for Index, Part in Parts {
		Entry := JsonParse(Part["text"])
		if Entry is Map && Entry.Has("id") && Entry["id"] == Id
			return Index
	}
	throw Error("The genuine source lacks the independently selected fixture target: " . Id)
}

_LMLS_InventorySourceControl(Kind) {
	Path := _LMLS_SharedDir() . "\menu\_generated\menu_manifest.json"
	Source := FileRead(Path, "UTF-8")
	_LMLS_CurrentInventoryPolicy(_LMLS_ManifestRows(Source))
	if Kind == "current"
		return
	Member := JsonObjectMemberSpans(Source)["llm_menu"]
	Parts := JsonArrayElementSpans(Member["text"])
	Profile := _LMLS_SourceRowIndex(Parts, "llm_profile")
	Model := _LMLS_SourceRowIndex(Parts, "llm_model")
	Trigger := _LMLS_SourceRowIndex(Parts, "llm_trigger")
	Values := []
	for Part in Parts
		Values.Push(Part["text"])
	; The shipped Windows row count, which the policy above has just matched.
	Shipped := _LMLS_ManifestRows(Source).Length
	switch Kind {
		case "revived":
			; Independently retained row removed by published dd8bd7554.
			Retired := '{"type":"group","id":"llm_live_mode","i18n":"menu.llm.live_mode_title",'
				. '"disabled_when_off":true,"platforms":["ahk","hs","linux"]}'
			Values.InsertAt(Trigger + 1, Retired)
			ExpectedMessage := "current LLM inventory row count - expected: <" . Shipped . ">, actual: <" . (Shipped + 1) . ">"
		case "missing":
			Values.RemoveAt(Profile)
			ExpectedMessage := "current LLM inventory row count - expected: <" . Shipped . ">, actual: <" . (Shipped - 1) . ">"
		case "duplicate":
			; Retain seven rows and five groups: cardinality alone must not admit this.
			Values[Model] := Values[Profile]
			ExpectedMessage := "current LLM inventory IDs and order - expected: <llm_model>, actual: <llm_profile>"
		case "reordered":
			OldProfile := Values[Profile]
			Values[Profile] := Values[Trigger], Values[Trigger] := OldProfile
			ExpectedMessage := "current LLM inventory IDs and order - expected: <llm_profile>, actual: <llm_trigger>"
		default:
			throw ValueError("Unknown inventory source control")
	}
	ArraySource := "["
	for Index, Value in Values
		ArraySource .= (Index == 1 ? "" : ",") . Value
	ArraySource .= "]"
	MutantSource := SubStr(Source, 1, Member["start"] - 1) . ArraySource
		. SubStr(Source, Member["start"] + Member["length"])
	Rows := _LMLS_ManifestRows(MutantSource)
	Refused := false
	try _LMLS_CurrentInventoryPolicy(Rows)
	catch as InventoryFailure {
		if Type(InventoryFailure) != "Error" || InventoryFailure.Message != ExpectedMessage
			throw InventoryFailure
		Refused := true
	}
	AssertTrue(Refused, "a real-source inventory mutation must refuse for its independent contract reason: " . Kind)
	AssertEqual(Source, FileRead(Path, "UTF-8"), "source controls never modify the canonical manifest")
}

Test("llm-menu-layout-shared: genuine current source retains the complete seven-row inventory",
	_LMLS_InventorySourceControl.Bind("current"))
Test("llm-menu-layout-shared: revived retired live row cannot join the current source inventory",
	_LMLS_InventorySourceControl.Bind("revived"))
Test("llm-menu-layout-shared: missing real-source row refuses before route withdrawal",
	_LMLS_InventorySourceControl.Bind("missing"))
Test("llm-menu-layout-shared: duplicate real-source ID cannot borrow seven-row cardinality",
	_LMLS_InventorySourceControl.Bind("duplicate"))
Test("llm-menu-layout-shared: reordered real-source IDs cannot borrow current route types",
	_LMLS_InventorySourceControl.Bind("reordered"))
