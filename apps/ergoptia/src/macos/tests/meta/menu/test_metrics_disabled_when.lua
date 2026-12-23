--- tests/meta/menu/test_metrics_disabled_when.lua

--- ==============================================================================
--- MODULE: Metrics Menu disabled_when Contract Test (MG-1/MG-2, macOS half)
--- DESCRIPTION:
--- Pins the declarative disabled_when predicate the shared manifest now carries
--- for every metrics_menu item, behaviourally exercises the shared resolver
--- (ManifestMenu.resolve_disabled_when) against the REAL manifest data, and
--- asserts the macOS driver actually delegates to it instead of re-deriving
--- the dependency graph by hand (MG-1) — plus that the previously dead
--- depends_on on menubar_colors is now a load-bearing disabled_when, rendered
--- through a "dynamic" (not silently-skipped "feature") entry (MG-2).
---
--- The Windows half lives in windows/tests/meta/test_menu_metrics_disabled_when.ahk.
--- ==============================================================================

local helpers = require("tests.helpers")
local MetricsState = require("metrics.engine.state_keys")

-- id -> canonical disabled_when key array (order matches the manifest).
-- The two windows are `readable_when_off` instead: they read stored history only.
local CANON = {
	{ id = "wpm_menubar",       keys = { MetricsState.ENABLED } },
	{ id = "menubar_colors",     keys = { MetricsState.ENABLED, "wpm_menubar_visible" } },
	{ id = "wpm_widget",         keys = { MetricsState.ENABLED } },
	{ id = "widget_colors",      keys = { MetricsState.ENABLED, "wpm_widget_visible" } },
	{ id = "include_realtime",   keys = { MetricsState.ENABLED, "wpm_widget_visible" } },
	{ id = "edit_wpm_widget",    keys = { MetricsState.ENABLED, "wpm_widget_visible" } },
	{ id = "reset_wpm_position", keys = { MetricsState.ENABLED, "wpm_widget_visible" } },
	{ id = "filter_private",     keys = { MetricsState.ENABLED } },
	{ id = "filter_secure",      keys = { MetricsState.ENABLED } },
	{ id = "filter_sysauth",     keys = { MetricsState.ENABLED } },
	{ id = "exclude_apps",       keys = { MetricsState.ENABLED } },
	{ id = "encryption",         keys = { MetricsState.ENABLED, "metrics_vault_absent" } },
	{ id = "vault_show_code",    keys = { MetricsState.ENABLED } },
	{ id = "vault_transfer",     keys = { MetricsState.ENABLED } },
	{ id = "vault_import",       keys = { MetricsState.ENABLED } },
	{ id = "metrics_backup",     keys = { MetricsState.ENABLED } },
}

local ALL_KEYS = { MetricsState.ENABLED, "wpm_widget_visible", "wpm_menubar_visible", "metrics_vault_absent" }

local function all_true_getters()
	local g = {}
	for _, k in ipairs(ALL_KEYS) do
		g[k] = function() return true end
	end
	return g
end

-- Takes a selector unique to one production file rather than that file's
-- path, so moving or splitting a module cannot turn these invariants into
-- path errors.
local function read_source(selector)
	local src = helpers.read_driver_source(selector)
	return src
end

--- The shared menu manifest, parsed.
---
--- Read through the renderer's own loader rather than by opening the JSON here:
--- the path differs between a checkout and an installed bundle, and a second
--- resolver would be a second thing to get wrong.
--- @return table
local function load_manifest()
	local ManifestMenu = helpers.load_with_stubs("menu.engine.manifest_menu")
	local root = type(ManifestMenu.get_root) == "function" and ManifestMenu.get_root() or nil
	helpers.assert_true(type(root) == "table",
		"the shared manifest must load — a test that cannot read it would agree with any driver")
	return root
end



--- =========================================
--- ===== 1/ Manifest matches the canon =====
--- =========================================

helpers.describe("menu-metrics-disabled-when (macOS): manifest + resolver agree with the canonical graph", function()
	helpers.it("menu_manifest.json declares the canonical disabled_when for every item", function()
		local fh = io.open(helpers.shared("menu/data/menu_manifest.json"), "r")
		helpers.assert_true(fh ~= nil, "menu_manifest.json must be readable")
		local raw = fh:read("*a")
		fh:close()
		local data = hs.json.decode(raw)
		helpers.assert_true(type(data) == "table" and type(data.metrics_menu) == "table",
			"menu_manifest.json must have a metrics_menu array")

		local by_id = {}
		for _, entry in ipairs(data.metrics_menu) do
			if type(entry) == "table" and type(entry.id) == "string" then
				by_id[entry.id] = entry
			end
		end

		for _, c in ipairs(CANON) do
			local entry = by_id[c.id]
			helpers.assert_true(entry ~= nil, "metrics_menu must declare an item with id '" .. c.id .. "'")
			helpers.assert_true(type(entry.disabled_when) == "table",
				"metrics_menu item '" .. c.id .. "' must declare disabled_when")
			helpers.assert_eq(#entry.disabled_when, #c.keys,
				"metrics_menu item '" .. c.id .. "' disabled_when must have " .. #c.keys .. " key(s)")
			for i, key in ipairs(c.keys) do
				helpers.assert_eq(entry.disabled_when[i], key,
					"metrics_menu item '" .. c.id .. "' disabled_when[" .. i .. "] must be '" .. key .. "'")
			end
		end
	end)

	-- The Metrics menu sets no shortcut of its own (the maintainer's rule of
	-- 2026-10-01): a shortcut that opens a metrics window is assigned to its
	-- opening action in the Gestures or the Shortcuts menu. The two rows and
	-- their providers are gone, and the two rows that open a window follow
	-- each other with no separator between them.
	helpers.it("(metrics-no-shortcut-rows) the menu sets no shortcut and its two opening rows form one group", function()
		local fh = io.open(helpers.shared("menu/data/menu_manifest.json"), "r")
		helpers.assert_true(fh ~= nil, "menu_manifest.json must be readable")
		local data = hs.json.decode(fh:read("*a"))
		fh:close()
		local ids = {}
		for _, entry in ipairs(data.metrics_menu) do
			helpers.assert_true(entry.id ~= "shortcut_typing" and entry.id ~= "shortcut_apps",
				"the Metrics menu must declare no shortcut row, found " .. tostring(entry.id))
			helpers.assert_nil(entry.i18n_dynamic, "no Metrics row carries a shortcut label prefix any more")
			local hidden = false
			if type(entry.platforms) == "table" then
				hidden = true
				for _, platform in ipairs(entry.platforms) do hidden = hidden and platform ~= "hs" end
			end
			if not hidden then ids[#ids + 1] = entry.type == "---" and "---" or tostring(entry.id) end
		end
		local at
		for index, id in ipairs(ids) do
			if id == "show_typing" then at = index end
		end
		helpers.assert_true(at ~= nil, "the Metrics menu must still declare the row that opens the typing metrics")
		helpers.assert_eq(ids[at + 1], "show_apps", "the two rows that open a window form one group")
		helpers.assert_eq(ids[at + 2], "---", "a separator closes that group")
		local src = read_source("\"dialog.metrics.security_warning_title\"") -- metrics/ui/menu/metrics.lua
		helpers.assert_nil(src:find("rows_shortcut_", 1, true), "the menu builds no shortcut row")
		helpers.assert_nil(src:find("shortcut_prompt", 1, true), "the menu opens no shortcut prompt")
	end)

	helpers.it("menubar_colors depends_on is now load-bearing disabled_when (MG-2)", function()
		local fh = io.open(helpers.shared("menu/data/menu_manifest.json"), "r")
		local raw = fh:read("*a")
		fh:close()
		local data = hs.json.decode(raw)
		local entry = nil
		for _, e in ipairs(data.metrics_menu) do
			if type(e) == "table" and e.id == "menubar_colors" then entry = e end
		end
		helpers.assert_true(entry ~= nil, "metrics_menu must declare a menubar_colors item")
		-- The failure this guards is a type the renderer SKIPS: `feature` rows are
		-- left to the caller, so declaring one here made the row vanish with
		-- nothing to say so (MG-2). It was `dynamic` until 2026-08-07 and is
		-- `check` now — the renderer builds the checkbox from the declaration
		-- instead of the driver building one it already knows how to draw. Both
		-- are rendered; `feature` and `toggle` are not.
		local RENDERED_TYPES = { dynamic = true, check = true, command = true, list = true, action = true }
		helpers.assert_true(RENDERED_TYPES[entry.type] == true,
			"menubar_colors is type=" .. tostring(entry.type) .. ", which the renderer does not " ..
			"materialise — `feature` and `toggle` are left to the caller, so the row disappears " ..
			"with nothing reporting it (MG-2)")
		helpers.assert_true(entry.depends_on == nil,
			"menubar_colors must no longer carry the dead depends_on key — superseded by disabled_when")
	end)




	--- =================================================
	--- ===== 2/ Resolver behaves against real data =====
	--- =================================================

	helpers.it("ManifestMenu.resolve_disabled_when enforces AND semantics against the real manifest", function()
		local ManifestMenu = helpers.load_with_stubs("menu.engine.manifest_menu")
		for _, c in ipairs(CANON) do
			-- Every required key true -> enabled.
			helpers.assert_true(
				ManifestMenu.resolve_disabled_when("metrics_menu", c.id, all_true_getters()) == false,
				"'" .. c.id .. "' must be enabled when every disabled_when key is true")

			-- Flipping any single required key to false -> disabled.
			for _, flip_key in ipairs(c.keys) do
				local getters = all_true_getters()
				getters[flip_key] = function() return false end
				helpers.assert_true(
					ManifestMenu.resolve_disabled_when("metrics_menu", c.id, getters) == true,
					"'" .. c.id .. "' must be disabled when '" .. flip_key .. "' is false")
			end
		end
	end)




	--- ============================================
	--- ===== 3/ macOS driver delegates (MG-1) =====
	--- ============================================

	helpers.it("every canonical item's greying is resolved by the shared resolver", function()
		local src = read_source("\"dialog.metrics.security_warning_title\"") -- metrics/ui/menu/metrics.lua
		local manifest = load_manifest()
		for _, c in ipairs(CANON) do
			-- TWO ways to satisfy the invariant, and the invariant is what matters:
			-- the greying must come from the shared resolver reading the manifest,
			-- never from a condition re-derived in this driver.
			--
			--   1. the driver calls the resolver itself, for a row it still builds;
			--   2. the row is declared `type = "check"`, and the SHARED renderer
			--      calls the same resolver while materialising it.
			--
			-- The second is the direction this menu is moving in: the three privacy
			-- filters left this file entirely on 2026-08-06 and the row is now built
			-- once for all three drivers. Asserting only on (1) would have made that
			-- migration look like a regression while the resolver was in fact being
			-- called by more shared code than before.
			local needle = 'ManifestMenu.resolve_disabled_when("metrics_menu", "' .. c.id .. '", STATE_GETTERS)'
			local resolved_here = src:find(needle, 1, true) ~= nil

			-- `check` AND `command`: the shared renderer resolves disabled_when for
			-- both, so either declaration hands the greying to the resolver. The two
			-- window buttons became `command` on 2026-08-07 and this list had named
			-- only `check` — which would have read the migration as a regression.
			local declared_check = false
			for _, entry in ipairs(manifest.metrics_menu or {}) do
				if type(entry) == "table" and entry.id == c.id
					and (entry.type == "check" or entry.type == "command") then
					declared_check = true
				end
			end

			helpers.assert_true(resolved_here or declared_check,
				"'" .. c.id .. "' greying must come from the shared resolver: either this "
					.. "file calls ManifestMenu.resolve_disabled_when for it, or the manifest "
					.. "declares it type=check or type=command so the shared renderer does. A hardcoded "
					.. "condition here is what neither allows")

			-- And the two must not BOTH be true: a row the renderer builds and the
			-- driver also builds appears twice.
			helpers.assert_true(not (resolved_here and declared_check),
				"'" .. c.id .. "' is declared type=check AND still resolved in this file — "
					.. "the renderer builds that row now, so a handler here draws it a second time")
		end
	end)

	helpers.it("the shared STATE_GETTERS table reads the correct Lua state", function()
		local src = read_source("\"dialog.metrics.security_warning_title\"") -- metrics/ui/menu/metrics.lua
		helpers.assert_true(src:find("keystats_enabled%s*=%s*function%(%) return state%.keystats_enabled end") ~= nil,
			"STATE_GETTERS must map keystats_enabled to state.keystats_enabled")
		helpers.assert_true(src:find("wpm_widget_visible%s*=%s*function%(%) return state%.keystats_float_wpm end") ~= nil,
			"STATE_GETTERS must map wpm_widget_visible to state.keystats_float_wpm")
		helpers.assert_true(src:find("wpm_menubar_visible%s*=%s*function%(%) return state%.keystats_menubar_wpm end") ~= nil,
			"STATE_GETTERS must map wpm_menubar_visible to state.keystats_menubar_wpm")
	end)
	helpers.it("every flat metrics state name the manifest reads is declared once and owned by a preference", function()
		local declared = {}
		for _, value in pairs(MetricsState) do declared[value] = true end
		local file = assert(io.open(helpers.shared("menu/data/menu_manifest.json"), "rb"))
		local manifest_text = file:read("*a"); file:close()
		local used, named = {}, 0
		for name in manifest_text:gmatch('"(keystats_[%w_]+)"') do
			used[name] = true
			named = named + 1
		end
		helpers.assert_true(named > 0, "the manifest must still name its metrics state")
		for name in pairs(used) do
			helpers.assert_true(declared[name] == true,
				name .. " is read by the manifest but not declared in metrics/engine/state_keys.lua")
		end
		local Preferences = require("settings.engine.preferences.preferences")
		local owned = {}
		for _, path in pairs(require("settings.engine.keys").KEY) do
			if path:sub(1, 8) == "metrics." then
				local flat = Preferences.flat_key_for(path)
				if flat then owned[flat] = true end
			end
		end
		for name in pairs(declared) do
			helpers.assert_true(owned[name] == true,
				name .. " is declared but the preference map owns no metrics path under it")
		end
	end)
end)
