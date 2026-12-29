--- tests/unit/shortcuts/engine/physical/test_tap_keys_answers.lua

--- ==============================================================================
--- MODULE: Number-Row Tap Key Answers and Log (macOS)
--- DESCRIPTION:
--- decide() answers a pair (action, binding) whatever it decides, and the log
--- records when the assignments were loaded and what a key was assigned.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"core.fs.adapters.file_system", "core.fs.adapters.storage", "core.fs.engine.paths",
	"settings.engine.paths", "settings.engine.preferences.preferences",
	"settings.engine.migration.outdated", "core.logger.engine.logger", "core.logger.engine.shim",
	"platform.input.keycodes", "platform.input.keyboard_geometry", "menu.engine.manifest_reader",
	"gestures.engine.actions", "shortcuts.engine.ai_actions", "shortcuts.engine.tap_keys",
}

local function assignable(action) return action == "send_text" or action == "screen_capture" end

--- Runs a scenario over a fresh tap-key owner and an in-memory config.toml.
--- @param scenario function Receives (TapKeys, ctx).
local function with_tap_keys(scenario)
	local ctx = { info = {} }
	helpers.with_stub_scope(OWNED, function()
		for _, name in ipairs(OWNED) do package.loaded[name] = nil end
		local logger = helpers.make_logger_stub()
		logger.info = function(_, message, ...) ctx.info[#ctx.info + 1] = string.format(message, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.logger.engine.shim"] = logger
		package.loaded["settings.engine.paths"] = { get = function() return "tap-key-answers-config" end }
		package.loaded["core.fs.engine.paths"] = { shared = helpers.shared }
		package.loaded["core.fs.adapters.file_system"] = {
			read = function(path)
				local file = io.open(path, "rb")
				if not file then return nil end
				local body = file:read("*a")
				file:close()
				return body
			end,
			read_with_status = function() return ctx.content, ctx.content and "ok" or "absent" end,
			write_if_unchanged = function(_, candidate)
				ctx.content = candidate
				return true
			end,
		}
		package.loaded["platform.input.keycodes"] = { character_for = function() return nil end }
		require("tests.support.layouts.keyboard_geometry").initialize(require("platform.input.keyboard_geometry"))
		package.loaded["shortcuts.engine.ai_actions"] = {
			blocked = function(action) return action == ctx.blocked end,
		}
		scenario(require("shortcuts.engine.tap_keys"), ctx)
	end)
end

--- The keycode of the first tap key that has only one.
local function keycode_of(taps)
	for _, key in ipairs(taps.keys()) do
		if #key.hs == 1 then return key.hs[1], key.id end
	end
	error("the shared list has no key with a single keycode")
end

helpers.describe("macOS tap keys: decide answers a pair", function()
	local function count(...) return select("#", ...) end

	helpers.it("for a keycode that is no tap key, an unassigned key and an unarmed AI action", function()
		with_tap_keys(function(taps, ctx)
			local code, id = keycode_of(taps)
			helpers.assert_eq(count(taps.decide(code)), 2, "before the assignments are loaded")
			taps.load(assignable)
			helpers.assert_eq(count(taps.decide(nil)), 2)
			helpers.assert_eq(count(taps.decide(code)), 2, "an unassigned key")
			helpers.assert_eq(taps.set_action(id, "send_text", assignable), true)
			ctx.blocked = "send_text"
			helpers.assert_eq(count(taps.decide(code)), 2, "an unarmed action")
			local action, binding = taps.decide(code)
			helpers.assert_nil(action)
			helpers.assert_nil(binding)
		end)
	end)
end)

helpers.describe("macOS tap keys: what the log records", function()
	helpers.it("records the load and each stored assignment", function()
		with_tap_keys(function(taps, ctx)
			taps.load(assignable)
			helpers.assert_eq(ctx.info[#ctx.info], "Tap keys loaded.")
			local _, id = keycode_of(taps)
			helpers.assert_eq(taps.set_action(id, "send_text", assignable), true)
			helpers.assert_eq(ctx.info[#ctx.info], "Tap key '" .. id .. "' → 'send_text'.")
		end)
	end)
end)
