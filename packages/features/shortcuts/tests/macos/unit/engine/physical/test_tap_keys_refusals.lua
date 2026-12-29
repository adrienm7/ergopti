--- tests/unit/shortcuts/engine/physical/test_tap_keys_refusals.lua

--- ==============================================================================
--- MODULE: Number-Row Tap Key Refusals (macOS)
--- DESCRIPTION:
--- What the tap-key owner answers to everything it cannot use: a key list or a
--- configuration it cannot read, a candidate of the wrong shape, an action no
--- catalogue knows, a question asked before the assignments are loaded and a
--- dispatch whose assignment changed since it was admitted.
---
--- FEATURES & RATIONALE:
--- 1. Real Owner: the real module over an in-memory config.toml, with the real
---    shared key list unless a case supplies its own.
--- 2. Named Refusals: every entry the owner ignores is read back from the log,
---    which is the only place the user learns why a key types as usual.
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

--- Runs a scenario over a fresh tap-key owner.
--- @param ctx table Inputs (content, unreadable, list_path, catalogue, default, blocked, characters).
--- @param scenario function Receives (TapKeys, ctx).
local function with_tap_keys(ctx, scenario)
	ctx.lines = {}
	helpers.with_stub_scope(OWNED, function()
		for _, name in ipairs(OWNED) do package.loaded[name] = nil end
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "warn", "error" }) do
			logger[level] = function(tag, message, ...)
				ctx.lines[#ctx.lines + 1] = level .. " " .. tag .. ": " .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.logger.engine.shim"] = logger
		package.loaded["settings.engine.paths"] = { get = function() return "tap-key-refusal-config" end }
		package.loaded["core.fs.engine.paths"] = {
			shared = function(rel) return ctx.list_path or helpers.shared(rel) end,
		}
		package.loaded["core.fs.adapters.file_system"] = {
			read = function(path)
				local file = io.open(path, "rb")
				if not file then return nil end
				local body = file:read("*a")
				file:close()
				return body
			end,
			read_with_status = function()
				if ctx.unreadable then return nil, "error", "PERMISSION_DENIED" end
				return ctx.content, ctx.content and "ok" or "absent"
			end,
			write = function() error("conditional publication required") end,
			write_if_unchanged = function(_, candidate, expected)
				if ctx.refuse_write or expected.content ~= ctx.content then return false end
				ctx.content = candidate
				return true
			end,
		}
		package.loaded["platform.input.keycodes"] = {
			character_for = function(code) return (ctx.characters or {})[code] end,
		}
		require("tests.support.layouts.keyboard_geometry").initialize(require("platform.input.keyboard_geometry"))
		if ctx.catalogue then
			package.loaded["gestures.engine.actions"] = { is_assignable = assignable }
		end
		if ctx.default then
			package.loaded["menu.engine.manifest_reader"] = {
				default_for = function() return ctx.default end,
				sparse_operation = function() return {} end,
			}
		end
		package.loaded["shortcuts.engine.ai_actions"] = {
			blocked = function(action) return action == ctx.blocked end,
		}
		scenario(require("shortcuts.engine.tap_keys"), ctx)
	end)
end

--- Whether one logged line holds every part.
--- @return boolean
local function logged(ctx, ...)
	for _, line in ipairs(ctx.lines) do
		local all = true
		for _, part in ipairs({ ... }) do
			if not line:find(part, 1, true) then all = false end
		end
		if all then return true end
	end
	return false
end

--- Asserts a call raises an error naming the text.
local function assert_raises(callback, text)
	local ok, detail = pcall(callback)
	helpers.assert_eq(ok, false, "expected a refusal naming " .. text)
	helpers.assert_true(tostring(detail):find(text, 1, true) ~= nil,
		"the refusal must say '" .. text .. "': " .. tostring(detail))
end

--- Runs a scenario over a key list written to a temporary file.
local function with_list(json, scenario)
	local path = helpers.temp_dir() .. "/tap_keys.json"
	local file = assert(io.open(path, "wb"))
	file:write(json)
	file:close()
	local ok, detail = pcall(with_tap_keys, { list_path = path }, scenario)
	os.remove(path)
	if not ok then error(detail, 0) end
end

helpers.describe("macOS tap keys: the shared key list", function()
	helpers.it("names a list it cannot read", function()
		with_tap_keys({ list_path = "/nonexistent/tap_keys.json" }, function(taps)
			assert_raises(taps.keys, "tap_keys: cannot complete read of /nonexistent/tap_keys.json")
		end)
	end)

	local INVALID = {
		["no id"] = '{"keys":[{"hs":[27]}]}',
		["no keycode table"] = '{"keys":[{"id":"number_row_left"}]}',
		["an empty keycode table"] = '{"keys":[{"id":"number_row_left","hs":[]}]}',
	}
	for label, json in pairs(INVALID) do
		helpers.it("refuses a key with " .. label, function()
			with_list(json, function(taps)
				assert_raises(taps.keys, "lacks its id or keycodes")
			end)
		end)
	end

	helpers.it("publishes the identity of the list it read, and only once read", function()
		with_tap_keys({}, function(taps)
			helpers.assert_nil(taps.published_binding_catalogue())
			taps.keys()
			local published = taps.published_binding_catalogue()
			helpers.assert_eq(published.prefix, "tap_key__")
			helpers.assert_eq(published.slots.number_row_right_1, true)
		end)
	end)

	helpers.it("reads nothing for a keycode that is not a number", function()
		with_tap_keys({}, function(taps)
			helpers.assert_nil(taps.key_for_keycode(nil))
			helpers.assert_nil(taps.key_for_keycode("50"))
			helpers.assert_nil(taps.published_binding_catalogue(), "no list was read for an unusable event")
		end)
	end)
end)

helpers.describe("macOS tap keys: an unusable configuration", function()
	helpers.it("names a configuration it cannot read", function()
		with_tap_keys({ unreadable = true }, function(taps)
			assert_raises(function() taps.load(assignable) end, "tap-key configuration unavailable: PERMISSION_DENIED")
		end)
	end)

	helpers.it("names a configuration that is not TOML", function()
		with_tap_keys({ content = "[[[" }, function(taps)
			assert_raises(function() taps.load(assignable) end, "tap-key configuration is malformed")
		end)
	end)

	helpers.it("refuses to load without the action catalogue", function()
		with_tap_keys({}, function(taps)
			assert_raises(function() taps.load(nil) end, "tap_keys.load() needs the catalogue check")
		end)
	end)

	local SHAPES = {
		{ toml = 'shortcuts = "off"\n', path = "'shortcuts'" },
		{ toml = '[shortcuts]\ntap_keys = "off"\n', path = "'shortcuts.tap_keys'" },
		{ toml = '[shortcuts]\ntap_keys = ["send_text"]\n', path = "'shortcuts.tap_keys'" },
	}
	for _, case in ipairs(SHAPES) do
		helpers.it("loads past an outdated value and names it: " .. case.toml, function()
			with_tap_keys({ content = case.toml }, function(taps, ctx)
				taps.load(assignable)
				helpers.assert_eq(taps.has_assignments(), false)
				helpers.assert_true(logged(ctx, "warn", "Outdated configuration entry " .. case.path),
					table.concat(ctx.lines, "\n"))
			end)
		end)
	end

	helpers.it("loads a shortcuts section that holds no tap key", function()
		with_tap_keys({ content = "[shortcuts]\nenabled = true\n" }, function(taps, ctx)
			taps.load(assignable)
			helpers.assert_eq(taps.has_assignments(), false)
			helpers.assert_eq(#ctx.lines, 0)
		end)
	end)

	for _, catalogue in ipairs({ true, false }) do
		helpers.it("names a stored action that no longer exists, catalogue loaded: " .. tostring(catalogue), function()
			local content = '[shortcuts.tap_keys]\nnumber_row_right_1 = "gone_' .. tostring(catalogue) .. '"\n'
			with_tap_keys({ content = content, catalogue = catalogue }, function(taps, ctx)
				taps.load(assignable)
				helpers.assert_eq(taps.get_action("number_row_right_1"), "none")
				helpers.assert_true(logged(ctx, "warn", "'shortcuts.tap_keys.number_row_right_1'",
					"action 'gone_" .. tostring(catalogue) .. "' no longer exists"), table.concat(ctx.lines, "\n"))
			end)
		end)
	end

	helpers.it("leaves the key alone and says so when the shipped default cannot run", function()
		with_tap_keys({ default = "unshipped_action" }, function(taps, ctx)
			taps.load(assignable)
			helpers.assert_eq(taps.get_action("number_row_left"), "none")
			helpers.assert_true(logged(ctx, "warn", "shortcuts.tap_keys: ",
				"Tap key 'number_row_left' holds unknown action 'unshipped_action'"))
			helpers.assert_eq(logged(ctx, "Outdated configuration entry"), false,
				"nothing of the user's file is outdated")
		end)
	end)

	helpers.it("offers a retired assignment for cleanup and keeps a live one", function()
		with_tap_keys({ catalogue = true }, function(taps, ctx)
			local marks = {}
			taps.mark_config_reads({ shortcuts = { tap_keys = {
				number_row_left = "retired_capture", number_row_right_1 = "send_text",
			} } }, function(...) marks[#marks + 1] = table.concat({ ... }, ".") end)
			helpers.assert_eq(table.concat(marks, ","), "shortcuts.tap_keys.number_row_right_1")
			helpers.assert_true(logged(ctx, "warn", "'shortcuts.tap_keys.number_row_left'",
				"action 'retired_capture' no longer exists"), table.concat(ctx.lines, "\n"))
			helpers.assert_eq(logged(ctx, "number_row_right_2"), false, "an absent key is not outdated")
		end)
	end)
end)

helpers.describe("macOS tap keys: a candidate configuration", function()
	helpers.it("accepts a candidate that assigns nothing, without reading the file", function()
		with_tap_keys({ unreadable = true }, function(taps, ctx)
			helpers.assert_eq(taps.apply_configuration({}, assignable), true)
			helpers.assert_eq(taps.apply_configuration({ shortcuts = {} }, assignable), true)
			helpers.assert_eq(taps.apply_configuration({ shortcuts = { tap_keys = {} } }, assignable), true)
			helpers.assert_eq(taps.has_assignments(), false)
			helpers.assert_eq(#ctx.lines, 0)
		end)
	end)

	helpers.it("refuses a candidate that is not a table, without reading the file", function()
		with_tap_keys({ content = '[shortcuts.tap_keys]\nnumber_row_left = "send_text"\n' }, function(taps)
			helpers.assert_eq(taps.apply_configuration(nil, assignable), false)
			helpers.assert_eq(taps.apply_configuration(false, assignable), false)
			assert_raises(taps.has_assignments, "before load()")
		end)
	end)

	local REFUSED = {
		{ candidate = { shortcuts = "off" }, reason = "shortcuts must be a table" },
		{ candidate = { shortcuts = { tap_keys = "off" } }, reason = "tap-key assignments must be a table" },
		{ candidate = { shortcuts = { tap_keys = { number_row_left = "gone" } } },
			reason = "tap-key candidate contains an invalid action" },
	}
	for _, case in ipairs(REFUSED) do
		helpers.it("refuses and names why: " .. case.reason, function()
			with_tap_keys({}, function(taps, ctx)
				helpers.assert_eq(taps.apply_configuration(case.candidate, assignable), false)
				helpers.assert_true(logged(ctx, "error", "Tap-key candidate was refused", case.reason),
					table.concat(ctx.lines, "\n"))
				assert_raises(taps.has_assignments, "before load()")
			end)
		end)
	end
end)

helpers.describe("macOS tap keys: questions and edits", function()
	helpers.it("refuses to answer before the assignments are loaded", function()
		with_tap_keys({}, function(taps)
			assert_raises(function() taps.get_action("number_row_left") end, "tap_keys.get_action() before load()")
			assert_raises(taps.has_assignments, "tap_keys.has_assignments() before load()")
			helpers.assert_nil(taps.decide(50, 40), "a press before the load types as usual")
			helpers.assert_nil(taps.capture_action_delivery_guard("tap_key__number_row_left", "none"))
		end)
	end)

	helpers.it("forgets everything on reset", function()
		with_tap_keys({}, function(taps)
			taps.load(assignable)
			helpers.assert_eq(taps.get_action("no_such_key"), "none")
			taps._reset()
			helpers.assert_nil(taps.published_binding_catalogue())
			assert_raises(taps.has_assignments, "before load()")
		end)
	end)

	helpers.it("names a key that does not exist and an action nothing runs", function()
		with_tap_keys({}, function(taps, ctx)
			helpers.assert_eq(taps.set_action("number_row_up", "send_text", assignable), false)
			helpers.assert_true(logged(ctx, "error", "'number_row_up' is not a tap key"))
			helpers.assert_eq(taps.set_action("number_row_left", "gone", assignable), false)
			helpers.assert_true(logged(ctx, "warn", "refusing unknown action 'gone' for tap key 'number_row_left'"))
			helpers.assert_nil(ctx.content, "a refused edit writes nothing")
		end)
	end)

	helpers.it("names an edit the file refuses and keeps the previous action", function()
		with_tap_keys({ refuse_write = true }, function(taps, ctx)
			helpers.assert_eq(taps.set_action("number_row_left", "send_text", assignable), false)
			helpers.assert_true(logged(ctx, "error", "tap key 'number_row_left' could not be persisted"))
			helpers.assert_eq(taps.get_action("number_row_left"), "none")
		end)
	end)

	helpers.it("leaves a key whose action is an AI action switched off typing as usual", function()
		with_tap_keys({ blocked = "send_text" }, function(taps)
			helpers.assert_eq(taps.apply_configuration({ shortcuts = { tap_keys = {
				number_row_right_1 = "send_text", number_row_right_2 = "screen_capture",
			} } }, assignable), true)
			helpers.assert_nil(taps.decide(27, 40))
			local action, binding = taps.decide(24, 40)
			helpers.assert_eq(action, "screen_capture")
			helpers.assert_eq(binding, "tap_key__number_row_right_2")
		end)
	end)

	for label, character in pairs({ ["nothing"] = "", ["only spaces"] = "  " }) do
		helpers.it("names the physical position when the key produces " .. label, function()
			with_tap_keys({ characters = { [27] = character } }, function(taps)
				local i18n = { get = function(key) return "<" .. key .. ">" end }
				helpers.assert_eq(taps.display_name("number_row_right_1", i18n),
					"<menu.shortcuts.tap_keys.number_row_right_1>")
			end)
		end)
	end
end)

helpers.describe("macOS tap keys: the delivery seal", function()
	helpers.it("holds only for the exact assignment it was taken on", function()
		with_tap_keys({ content = '[shortcuts.tap_keys]\nnumber_row_left = "send_text"\n' }, function(taps)
			taps.load(assignable)
			local guard = taps.capture_action_delivery_guard("tap_key__number_row_left", "send_text")
			helpers.assert_eq(guard(), true)
			helpers.assert_nil(taps.capture_action_delivery_guard("tap_key__number_row_left", "screen_capture"))
			helpers.assert_nil(taps.capture_action_delivery_guard("tap_row__number_row_left", "send_text"))
			helpers.assert_nil(taps.capture_action_delivery_guard("number_row_left", "send_text"))
			helpers.assert_nil(taps.capture_action_delivery_guard(nil, "send_text"))
			helpers.assert_eq(taps.set_action("number_row_left", "screen_capture", assignable), true)
			helpers.assert_eq(guard(), false, "an edited key no longer delivers the old action")
		end)
	end)

	helpers.it("is void once the assignments are read again", function()
		with_tap_keys({ content = '[shortcuts.tap_keys]\nnumber_row_left = "send_text"\n' }, function(taps)
			taps.load(assignable)
			local guard = taps.capture_action_delivery_guard("tap_key__number_row_left", "send_text")
			taps.load(assignable)
			helpers.assert_eq(guard(), false)
		end)
	end)
end)

return true
