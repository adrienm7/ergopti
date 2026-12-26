--- tests/unit/keyboard/engine/settings_edit/test_scope_request.lua

--- ==============================================================================
--- MODULE: What A Remap Scope Changes
--- DESCRIPTION:
--- The Tap-Hold submenu and the key combinations are restored and cleared
--- apart: each scope changes its own settings and leaves every other one as the
--- user set it. A request the manifest does not declare is refused untouched.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Fixture = require("tests.support.keyboard.settings_edit_fixture")
local Manifest = require("menu.engine.manifest_reader")

local BACKUP = "/remap/tap_hold.backup"

--- Runs a body with one manifest reader function replaced.
local function with_manifest(name, replacement, body)
	local original = Manifest[name]
	Manifest[name] = replacement
	local called, detail = pcall(body)
	Manifest[name] = original
	if not called then error(detail, 0) end
end

--- Applies one scope and answers its deploy at once.
--- @return any accepted, table received
local function apply(desk, request)
	desk.regenerate_answers = { function(on_done) on_done(true, "ready"); return true end }
	local on_done, received = desk.outcomes()
	return desk.remap.apply_scope(request, on_done), received
end

--- The user's settings with some fields taken from another set.
local function user_with(source, fields, changes)
	local settings = Fixture.user_settings(changes)
	for _, field in ipairs(fields) do settings[field] = source[field] end
	return settings
end

local COMBINATION_FIELDS = { "mod_combos_config", "simultaneous_threshold_ms", "combo_symmetric" }





helpers.describe("a remap scope", function()
	helpers.it("replaces only its own settings", function()
		local neutral, recommended = Fixture.neutral_settings(), Fixture.recommended_settings()
		local combinations = { "mod_combos_config", "simultaneous_threshold_ms", "combo_symmetric",
			"key_combinations_enabled", "mod_combos_enabled" }
		local windows = { lone_modifier_tap_max_ms = Manifest.default_for("tap_holds.lone_modifier_tap_max_ms"),
			sticky_timeout_ms = Manifest.default_for("tap_holds.sticky_timeout_ms") }
		local keys = { "tap_hold_config", "tap_hold_timeout_ms" }
		local restored = Fixture.clone(windows)
		restored.tap_holds_enabled = Manifest.recommended_for("tap_holds.enabled")
		helpers.assert_eq(restored.tap_holds_enabled, true, "the restore switches the Tap-Holds on")
		local cleared = Fixture.clone(windows)
		cleared.tap_holds_enabled = false
		local cases = {
			{ "tap_holds", "recommended", 2, user_with(recommended, keys, restored) },
			{ "tap_holds", "clear", 2, user_with(neutral, keys, cleared) },
			{ "shortcuts", "recommended", 1, user_with(recommended, combinations, { tap_holds_enabled = false }) },
			{ "shortcuts", "clear", 1, user_with(neutral, COMBINATION_FIELDS, { tap_holds_enabled = false }) },
			{ "key_combinations", "recommended", 1, user_with(recommended, combinations, { tap_holds_enabled = false }) },
			{ "key_combinations", "clear", 1, user_with(neutral, COMBINATION_FIELDS, { tap_holds_enabled = false }) },
		}
		for _, case in ipairs(cases) do
			local name = case[1] .. " " .. case[2]
			Fixture.with_desk(function(desk)
				desk.seed({ tap_holds_enabled = false })
				local accepted, received = apply(desk, { scope = case[1], mode = case[2], backup_path = BACKUP })
				helpers.assert_eq(accepted, true, name)
				helpers.assert_eq({ received[1][1], received[1][2], received[1][3] }, { true, "ready", case[3] }, name)
				helpers.assert_eq(desk.remap.snapshot_settings(), case[4], name)
				helpers.assert_eq(desk.saves[1].settings, case[4], name)
				helpers.assert_eq(desk.files[BACKUP], Fixture.SOURCE, name)
			end)
		end
	end)

	helpers.it("is refused when the request or the manifest does not name it", function()
		local function request(changes)
			local whole = { scope = "tap_holds", mode = "clear", backup_path = BACKUP }
			for field, value in pairs(changes) do whole[field] = value end
			return whole
		end
		local undeclared = {
			none = {},
			without_prefixes = { tap_holds = {} },
			not_a_scope = { tap_holds = "tap_holds" },
			elsewhere = { tap_holds = { prefixes = { "shortcuts", "category_enabled.tap_holds" } } },
		}
		Fixture.with_desk(function(desk)
			local count = 0
			local function assert_refused(asked, name)
				local on_done, received = desk.outcomes()
				helpers.assert_eq(desk.remap.apply_scope(asked, on_done), false, name)
				Fixture.assert_outcome(received, { false, "invalid-scope-request", 0 }, name)
				count = count + 1
				helpers.assert_eq(desk.logged("error", "Remap scope refused an invalid request"), count, name)
			end
			assert_refused("tap_holds", "a word")
			for name, changes in pairs({ scope = { scope = "gestures" }, mode = { mode = "factory" },
				path = { backup_path = 7 }, empty_path = { backup_path = "" } }) do
				assert_refused(request(changes), name)
			end
			for name, scopes in pairs(undeclared) do
				with_manifest("scopes", function() return scopes end, function() assert_refused(request({}), name) end)
			end
			with_manifest("scopes", function() return { tap_holds = { prefixes = { "tap_holds", "elsewhere" } } } end,
				function() helpers.assert_eq(apply(desk, request({})), true, "one declared prefix is enough") end)
			helpers.assert_eq(#desk.saves, 1)
		end)
	end)
end)

helpers.describe("a remap scope that cannot be applied", function()
	helpers.it("names itself when its caller fails", function()
		Fixture.with_desk(function(desk)
			desk.remap.apply_scope({}, function() error("the window closed") end)
			helpers.assert_eq(desk.logged("error", "Remap scope callback failed", "the window closed"), 1)
		end)
	end)

	helpers.it("is refused when the manifest gives it a setting the remap does not hold", function()
		Fixture.with_desk(function(desk)
			local plan = Manifest.scope_plan
			with_manifest("scope_plan", function(...)
				local changed = Fixture.clone(plan(...))
				table.insert(changed.operations, { section = "tap_holds", key = "from_the_future", value = 1 })
				return changed
			end, function()
				local accepted, received = apply(desk, { scope = "tap_holds", mode = "clear", backup_path = BACKUP })
				helpers.assert_eq(accepted, false)
				Fixture.assert_outcome(received, { false, "candidate-construction-failed", 0 })
			end)
			helpers.assert_eq(desk.logged("error", "Remap scope candidate construction failed",
				"has no remap owner: tap_holds.from_the_future"), 1)
			helpers.assert_eq(#desk.saves, 0)
			helpers.assert_nil(desk.files[BACKUP])
			helpers.assert_eq(desk.remap.settings_pending(), false)
			helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings())
		end)
	end)
end)
