--- tests/meta/menu/test_hotstrings_layout_drift_gate.lua

--- ==============================================================================
--- MODULE: Menu Hotstrings/Layout Drift Gate (macOS) — F41b
--- DESCRIPTION:
--- UPDATED 2026-08-07: the hotstrings half of this gate's premise is gone.
--- menu/ui/builder/builder.lua renders hotstrings_menu through ManifestMenu.build now —
--- the two bulk commands, the params group, the four section headers and the
--- five category lists all come from the declaration — so that menu can no
--- longer drift from it by construction. The pinned signature below stays,
--- because it is what the OTHER two drivers render and a change to it is still
--- a change to three menus at once, and case 3 now asserts that this driver
--- keeps reading it.
---
--- layout_menu is the half that remains: menu_keyboard_layout.lua renders the
--- manifest's own rows but still hand-builds the install/update block and the
--- pause/resume pickers around them.
---
--- A full manifest-driven migration of hotstrings/layout is a larger, riskier
--- refactor deferred to a follow-up (AUDIT_AHK_2026-07-01.md, F41b — this
--- gate is the interim mitigation the audit calls out explicitly). Until that
--- migration lands, this test pins the manifest's current hs-filtered shape
--- for both keys. Any edit to hotstrings_menu/layout_menu in
--- menu_manifest.json now fails this test, forcing a human to consciously
--- check whether hotstrings/ui/menu/hotstrings.lua, menu/ui/builder/builder.lua, or
--- layouts/ui/menu/keyboard_layout.lua still need updating — turning a
--- previously silent desync into a loud one.
---
--- NOTE: layout_menu's pinned shape does NOT imply macOS renders those entries
--- FROM THE MANIFEST. It does not read layout_menu at all — menu_keyboard_layout
--- builds the whole submenu imperatively, and this gate pins the manifest's shape
--- so the two cannot drift further apart while that is true.
---
--- CORRECTED 2026-08-04: this note used to say the on/off toggle and
--- layout_features_base/altgr "have no macOS counterpart yet". A stale note in a
--- drift gate is worse than no note: it is the paragraph the next person scopes
--- the migration from. (The replace row it also named left on 2026-11-22: no key
--- is remapped into the magic key.)
---
--- The AHK half reads both keys generically via MenuRenderer_Build in
--- infra/manifest_menu.ahk (see hotstrings/ui/menu/hotstrings.ahk,
--- ui/menu/menu_layout.ahk) — no equivalent drift gate is needed there.
--- ==============================================================================

local helpers = require("tests.helpers")

-- Canonical hs-filtered signatures for hotstrings_menu, in manifest order.
-- Signature = "<type>:<id>" for entries with a stable id, "<type>:<category|i18n|path>"
-- for the few entries that key off a different field (toggle/section_header/feature),
-- or "---" for separators.
-- The five category blocks became `list` on 2026-08-06: their rows are
-- materialised by the renderer from provider data instead of each driver
-- appending them. macOS builds this menu by hand in menu/ui/builder/builder.lua and does
-- not read the manifest for it, so what this list pins here is the SHARED
-- description the other two drivers render — which is exactly what makes it
-- worth pinning from this side.
local CANONICAL_HOTSTRINGS_MENU = {
	-- The gate row gained an id on 2026-08-08, when the shared renderer learned
	-- to build `toggle` rows: the signature keys on the id when there is one, and
	-- an id is what lets a driver register the command that asks for the row.
	"toggle:hotstrings_toggle",
	-- The Hotstrings scope beside its switch since 2026-09-30, as under
	-- Metrics: every driver registers both on its scope owner.
	"command:scope_restore",
	"command:scope_clear",
	-- The switch is set apart from what it governs, on every driver: the
	-- Windows renderer used to insert this separator itself, beside the switch it
	-- also inserted by hand, and the Lua drivers drew none.
	"---",
	-- What waits for the macOS Accessibility permission (2026-12-23); empty once
	-- it is granted.
	"list:hotstrings_accessibility",
	-- Why nothing expands while a typing event tap stays disabled, right under
	-- the switch's head (maintainer, 2026-11-25); macOS only, empty while the
	-- taps run.
	"list:hotstrings_taps_down",
	-- Why hotstrings expand without the password-field check while macOS
	-- Accessibility does not read the focused field (maintainer, 2026-11-25).
	"list:hotstrings_focus_unchecked",
	-- The hotstring palette, the quick search over every hotstring (2026-12-22).
	"command:hotstring_palette_open",
	-- « Leave my text alone », kept in memory (2026-12-29).
	"check:leave_text_alone",
	-- The page of the learned words (2026-12-29).
	"command:learned_words_open",
	-- The search of GIFs and memes (2026-12-29).
	"command:gif_search_open",
	"group:hotstrings_params",
	-- « Je tape aussi en » and « Ne plus jamais corriger » (2026-12-04).
	"list:hotstring_typed_languages",
	"list:hotstring_disabled_entries",
	-- « Applications sans hotstrings » (hotstrings.disabled_apps, 2026-12-07).
	"list:hotstring_disabled_apps",
	-- The same picker on hotstrings.personal_only_apps (2026-12-22).
	"list:hotstring_personal_only_apps",
	-- The offline dictionary layer (2026-12-07): its two switches and its
	-- language list, in a group dictionary/menu_rows.lua renders.
	"group:hotstrings_dictionary",
	-- Typography while typing (2026-12-22): its switches and its language list, in
	-- a group hotstrings/ui/menu/typography_rows.lua renders.
	"group:hotstrings_typography",
	-- No whole-tree « all sections » row since 2026-10-17: it switched on the
	-- packs of every language at once. Each submenu owns its bulk rows.
	"---",
	"section_header:menu.hotstrings.header_common",
	"list:hotstring_categories_standard",
	"list:hotstring_categories_dynamic",
	-- One row per hotstring language pack (_index.toml [languages]), each a
	-- submenu labelled with the language's flag and native name, under a header
	-- of their own since 2026-09-22: a lone « Français » row among the neutral
	-- categories did not read as the entry point to the French hotstrings.
	"---",
	"section_header:menu.hotstrings.header_languages",
	"list:hotstring_languages",
	-- The « Disposition Ergopti » section left on 2026-09-29: SFB reduction and
	-- rolls moved into the Ergopti layout extension and render under its
	-- « Hotstrings Ergopti » submenu, among the extensions below.
	"---",
	"section_header:menu.hotstrings.personal_header",
	"list:hotstring_personal",
	"---",
	"section_header:menu.extensions.header",
	-- The extensions row. A first pass on 2026-08-04 removed it from this list on
	-- the manifest's word that it "scans a Windows extensions directory" and that
	-- neither Lua driver ships one. Both halves were false: the directory is
	-- apps/ergoptia/src/extensions, part of this repository and shipped to all
	-- three drivers, and macOS has scanned it all along — hotstring_counter.lua
	-- walks ext_root for manifest.toml + hotstrings/*.toml and builder.lua renders
	-- the section under this very header. The row was restricted out of a menu that
	-- was already drawing it. Linux gained the same scan through
	-- common/hotstrings/engine/extensions.lua; the manifest now says all three.
	"list:hotstring_extensions",
}

-- Canonical hs-filtered signatures for layout_menu, in manifest order.
-- ahk-only entries (accented_letters group, ahk.layout.ctrl_magic_save feature)
-- are dropped by the hs platform filter, same as the real manifest reader.
--
-- UPDATED 2026-08-04, 7 -> 5, and this gate is what caught it — which is the
-- behaviour it exists for. `layout_features_base` and `layout_features_altgr`
-- were restricted to platforms = ["ahk"], because every one of the five
-- features.layout.* entries they enumerate is itself ["ahk"]: on this driver the
-- two rows listed an empty set, and the manifest was promising a row macOS could
-- never draw. Nothing changed in the hand-built menu, because it never
-- implemented either id — they are two of the twenty rows the handler-bijection
-- ratchet counts for hs.
-- The two separators that framed them stay: this gate pins the MANIFEST's
-- signature, and the renderer is what collapses a separator with nothing between
-- it and the next one.
local CANONICAL_LAYOUT_MENU = {
	-- No `toggle:layout_toggle`: only Windows emulates the Ergopti layout, so
	-- the switch is declared for it alone. On this driver the row had no command
	-- and was skipped in silence, which the renderer now reports as an error.
	-- UPDATED 2026-09-21: two sections, so the rows that only matter with the
	-- Ergopti layout (its .bundle, the active variants, the menubar icon) are
	-- told apart from those that work on any layout (pause/resume switching, the
	-- key turned into a star key). Same rows as before, regrouped under headers.
	-- UPDATED 2026-09-30: the keyboard-layout scope's restore then clear open
	-- the menu (the first group of every settings menu); menu_keyboard_layout.lua
	-- registers both on apply_preference_scope, so the renderer draws them here.
	"command:scope_restore",
	"command:scope_clear",
	"---",
	-- UPDATED 2026-11-19 (maintainer): input sources, emulation, then the
	-- layout tuning that adjusts the OS layout or the emulated one, the rows
	-- that tune no layout last (docs/memory/maintainer-decisions.md, « The
	-- layout menu: input sources, emulation, tuning »). « Disposition
	-- personnalisée » and its `custom_layouts` list left: on this driver it
	-- listed the registry layouts the input sources list too, with the same
	-- switch. « Créer ou modifier une disposition… » (`open_layout_editor`)
	-- left too: Ergopti Studio, the tray root's row above this menu, opens the
	-- same window. The « Couches émulées » sub-header left: the tuning header
	-- covers the two layer rows.
	"section_header:menu.layout.active_layouts",
	-- `list`, not `dynamic`, since 2026-08-07. This driver has always supplied
	-- active_layout_rows() as a LIST PROVIDER, and the manifest said `dynamic`,
	-- so the renderer looked for a dynamic handler, found none, warned once and
	-- skipped the row — the layout list did not render at all.
	"list:active_layouts",
	-- The pause/resume layout pickers, declared 2026-08-07: their choices are
	-- macOS input sources. UPDATED 2026-12-19 (maintainer): set apart by their
	-- own separators, so the switch does not read as part of the layout list.
	"---",
	"list:layout_switching",
	"---",
	-- The layout manager's window. UPDATED 2026-12-20 (maintainer): it
	-- replaced the `layout_bundle` rows that installed the macOS .bundle, since
	-- the window installs a layout and adds it to the input sources per layout.
	"command:layout_manager",
	"---",
	-- The layout emulation runs on the three drivers (2026-11-06): its header
	-- and the layout picker (layouts/engine/emulation/menu.lua).
	"section_header:menu.layout.header_emulation",
	"list:layout_emulation",
	-- UPDATED 2026-12-19 (maintainer): the emulated layers belong to the
	-- emulation block; the tuning header now covers only the settings shared
	-- by every layout, system or emulated (maintainer decision
	-- « The layout menu regrouped: emulation keeps its layers »).
	"list:layout_features_base",
	"list:layout_features_altgr",
	-- 2026-12-24: whose shortcuts the emulated layout sends (keyboard_layout.lua registers its command).
	"choice:shortcut_layout",
	"group:layout_emulated_rows",
	"---",
	"section_header:menu.layout.header_tuning",
	"list:number_row_policy",
	"list:layout_game_keys",
	"---",
	-- UPDATED 2026-10-23: the Karabiner virtual keyboard type (Automatic, ISO,
	-- ANSI) that menu_keyboard_layout.lua registers as a choice command. It
	-- tunes no layout: it is the keyboard macOS sees for every remapped key.
	"choice:virtual_keyboard",
	-- The menubar icon is ONE choice row, the last of the menu.
	"choice:menubar_icon",
}

--- Reads and decodes the shared menu_manifest.json.
--- @return table Decoded manifest.
local function read_manifest()
	local fh = io.open(helpers.shared("menu/data/menu_manifest.json"), "r")
	helpers.assert_true(fh ~= nil, "Cannot open menu_manifest.json")
	local raw = fh:read("*a")
	fh:close()
	local data = hs.json.decode(raw)
	helpers.assert_true(type(data) == "table", "menu_manifest.json must decode to a table")
	return data
end

--- Builds a signature string identifying a manifest entry regardless of which
--- field it keys off (id, category, i18n, or path).
--- @param entry table A menu_manifest.json array entry.
--- @return string Signature, e.g. "dynamic:hotstring_bulk_actions" or "---".
local function entry_signature(entry)
	local t = entry.type
	if t == "---" then return "---" end
	if type(entry.id) == "string" then return t .. ":" .. entry.id end
	if t == "toggle" and type(entry.category) == "string" then return t .. ":" .. entry.category end
	if t == "section_header" and type(entry.i18n) == "string" then return t .. ":" .. entry.i18n end
	if t == "feature" and type(entry.path) == "string" then return t .. ":" .. entry.path end
	return tostring(t)
end

--- Filters a manifest menu array down to entries relevant to the "hs" platform.
--- Entries with no `platforms` field apply to every platform.
--- @param menu_array table Raw array from menu_manifest.json.
--- @return table signatures Ordered list of entry_signature() results.
local function hs_filtered_signatures(menu_array)
	local sigs = {}
	for _, entry in ipairs(menu_array) do
		if type(entry) == "table" then
			local include = true
			if type(entry.platforms) == "table" then
				include = false
				for _, p in ipairs(entry.platforms) do
					if p == "hs" then include = true; break end
				end
			end
			if include then table.insert(sigs, entry_signature(entry)) end
		end
	end
	return sigs
end

--- Asserts an ordered list of signatures matches a pinned canonical list.
--- @param actual table Signatures extracted from the manifest.
--- @param expected table Pinned CANONICAL_* list.
--- @param label string Menu key name, for error messages.
local function assert_signatures_match(actual, expected, label)
	helpers.assert_eq(#actual, #expected,
		label .. " has " .. #actual .. " hs-relevant entrie(s), expected " .. #expected ..
		" — menu_manifest.json's " .. label .. " drifted; update the CANONICAL list above " ..
		"AND check whether the macOS hand-built menu needs the same change (F41b)")
	for i, expected_sig in ipairs(expected) do
		helpers.assert_eq(actual[i], expected_sig,
			label .. "[" .. i .. "] = '" .. tostring(actual[i]) .. "', expected '" .. expected_sig ..
			"' — menu_manifest.json's " .. label .. " drifted; update the CANONICAL list above " ..
			"AND check whether the macOS hand-built menu needs the same change (F41b)")
	end
end

helpers.describe("menu drift gate (macOS): hotstrings_menu/layout_menu manifest shape is pinned (F41b)", function()

	helpers.it("hotstrings_menu hs-filtered signatures match the pinned canonical order", function()
		local data = read_manifest()
		helpers.assert_true(type(data.hotstrings_menu) == "table", "menu_manifest.json must have a hotstrings_menu array")
		local actual = hs_filtered_signatures(data.hotstrings_menu)
		assert_signatures_match(actual, CANONICAL_HOTSTRINGS_MENU, "hotstrings_menu")
	end)

	helpers.it("layout_menu hs-filtered signatures match the pinned canonical order", function()
		local data = read_manifest()
		helpers.assert_true(type(data.layout_menu) == "table", "menu_manifest.json must have a layout_menu array")
		local actual = hs_filtered_signatures(data.layout_menu)
		assert_signatures_match(actual, CANONICAL_LAYOUT_MENU, "layout_menu")
	end)

	helpers.it("the hotstrings submenu is built from the manifest, not assembled here", function()
		local src = helpers.read_driver_source("local function collect_groups")  -- menu/ui/builder/builder.lua
		helpers.assert_true(src:find('ManifestMenu%.build%("hotstrings_menu"') ~= nil,
			"builder.lua must render hotstrings_menu through the shared renderer — this gate " ..
			"existed because it did not, and a menu that stops reading its declaration can " ..
			"disagree with it in silence")
		for _, id in ipairs({
			"hotstring_typed_languages",
			"hotstring_disabled_entries",
			"hotstring_disabled_apps",
			"hotstring_personal_only_apps",
			"hotstring_dictionary_languages",
			"hotstring_dictionary_next_word",
			"hotstring_categories_standard",
			"hotstring_languages",
			"hotstring_personal",
			"hotstring_extensions",
		}) do
			helpers.assert_true(src:find('%["' .. id .. '"%]') ~= nil,
				"builder.lua must answer the declared row '" .. id .. "' with a provider")
		end
	end)
end)
