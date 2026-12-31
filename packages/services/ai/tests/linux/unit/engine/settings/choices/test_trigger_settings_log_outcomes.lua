--- tests/unit/ai/engine/settings/choices/test_trigger_settings_log_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Trigger Settings, What A Choice Says (Linux)
--- DESCRIPTION:
--- Every kept and every refused trigger setting is named in the log with its
--- cause, and each way the exclusions can be unreadable says so in its own words.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.settings_outcome_world")
local Tagged = require("tests.support.ai.local_server_tagged_log")
local Keys = require("settings._generated.keys").KEY

local NAME = "ai.engine.settings.trigger_settings"
local APPS, TOOLTIP = Keys.LLM_TRIGGER_DISABLED_APPS, Keys.LLM_TRIGGER_WHILE_HOTSTRING_TOOLTIP

local it = World.cases(NAME, World.preferences)

--- Registers a call whose complete log is given as { level, text } pairs.
local function says(name, options, call, expected)
	it(name, options, function(_, port)
		local trigger, lines = Tagged.reload(NAME)
		call(trigger, port)
		local wanted = {}
		for index, line in ipairs(expected) do wanted[index] = { level = line[1], tag = NAME, text = line[2] } end
		helpers.assert_eq(lines, wanted)
	end)
end

helpers.describe("trigger settings log: writes", function()
	says("names a kept value", {}, function(trigger) trigger.set("debounce_ms", 300) end,
		{ { "info", "debounce_ms: 300." } })

	says("names an invalid value", {}, function(trigger) trigger.set("debounce_ms", 3) end,
		{ { "error", "Refused invalid trigger setting debounce_ms=3." } })

	says("names a value the storage did not keep", {}, function(trigger, port)
		port.accept = false
		trigger.set("debounce_ms", 300)
	end, { { "error", "Trigger setting 'debounce_ms' could not be persisted; live state is unchanged." } })

	says("names the value a missing storage could not keep", { no_storage = true },
		function(trigger) trigger.set("debounce_ms", 300) end,
		{ { "error", "No storage; trigger setting 'debounce_ms' was not changed." } })

	says("says an application identifier is unusable", {},
		function(trigger) trigger.set_disabled_apps({ "" }) end,
		{ { "error", "Refused an unusable application identifier for the trigger exclusions." } })

	says("names an unknown setting", {}, function(trigger) trigger.get("nope") end,
		{ { "error", "Unknown trigger setting 'nope'." } })
end)

helpers.describe("trigger settings log: an unusable manifest", function()
	says("names the setting without a default", { manifest = { default_for = function() return {} end } },
		function(trigger) trigger.get("debounce_ms") end, { { "error", "Manifest default for '"
			.. Keys.LLM_TRIGGER_DEBOUNCE_MS .. "' is unavailable or has the wrong type." } })

	says("names the setting without its choices", { manifest = {
		default_for = function() return "wait" end, find_entry_by_path = function() return nil end,
	} }, function(trigger) trigger.set("while_hotstring_tooltip", "wait") end, {
		{ "error", "Manifest values for '" .. TOOLTIP .. "' are unavailable." },
		{ "error", "Refused invalid trigger setting while_hotstring_tooltip=wait." },
	})
end)

helpers.describe("trigger settings log: exclusions that cannot be read", function()
	local function read(trigger) trigger.is_app_disabled("any", true) end

	says("without storage", { no_storage = true }, read,
		{ { "error", "Trigger exclusions are unavailable; automatic predictions are suppressed." } })

	says("without a classified reader", {}, function(trigger, port)
		port.get_with_status = nil
		read(trigger)
	end, { { "error", "Trigger exclusions could not be classified; automatic predictions are suppressed." } })

	says("when the read raises", {}, function(trigger, port)
		port.get_with_status = function() error("unreadable") end
		read(trigger)
	end, { { "error", "Trigger exclusions are unreadable; automatic predictions are suppressed." } })

	says("with a refused list", { stored = { [APPS] = { "one", "one" } } }, read,
		{ { "warn", "Trigger exclusions are invalid; automatic predictions are suppressed until corrected." } })
end)

--- The ways a stored exclusion list is refused, each prepared on the port.
local UNREADABLE = {
	["a storage that is not a table"] = function() package.loaded["ai.engine.preferences"] = true end,
	["no classified reader"] = function(port) port.get_with_status = nil end,
	["a read that raises"] = function(port) port.get_with_status = function() error("unreadable") end end,
	["a list with a repeated entry"] = function(port) port.stored[APPS] = { "one", "one" } end,
}

helpers.describe("trigger settings: a refused exclusion list", function()
	for name, damage in pairs(UNREADABLE) do
		it("shows the shipped list, now and later, after " .. name,
			{ manifest = { default_for = function() return { "kitty" } end } }, function(trigger, port)
				damage(port)
				helpers.assert_eq(trigger.get("disabled_apps"), { "kitty" })
				helpers.assert_eq(trigger.get("disabled_apps"), { "kitty" })
				helpers.assert_eq(trigger.is_app_disabled("any", true), true)
			end)
	end

	it("asks nothing more at each keystroke, and has no list to show without a default", {}, function(_, port)
		local trigger, lines = Tagged.reload(NAME)
		port.stored[APPS] = { "one", "one" }
		trigger.get("disabled_apps")
		trigger.restore_configuration({ values = trigger.configuration_snapshot().values, defaults = {} })
		local manifest = require("menu.engine.manifest_reader")
		local default_for, logged = manifest.default_for, #lines
		manifest.default_for = function() error("no default") end
		local ok, err = pcall(function()
			helpers.assert_eq(trigger.is_app_disabled("any", true), true)
			helpers.assert_eq(#lines, logged, "a keystroke reads no default")
			helpers.assert_nil(trigger.get("disabled_apps"))
			helpers.assert_eq(trigger.disabled_apps(), {})
		end)
		manifest.default_for = default_for
		if not ok then error(err, 0) end
	end)

	it("lets go of an exclusion list that was replaced", { stored = { [APPS] = { "one" } } }, function(trigger)
		local identity, held = require("ai.engine.policy.app_identity"), setmetatable({}, { __mode = "v" })
		local original = identity.exclusion_index
		identity.exclusion_index = function(apps) held[1] = apps; return original({ "one" }) end
		local ok, err = pcall(function()
			helpers.assert_eq(trigger.is_app_disabled("one"), true)
			helpers.assert_true(held[1] ~= nil, "fixture: the list is indexed")
			trigger._reset()
			collectgarbage(); collectgarbage()
			helpers.assert_nil(held[1])
		end)
		identity.exclusion_index = original
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("trigger settings: a refusal's reason", function()
	it("calls a guarded write without its source invalid", {}, function(trigger)
		local accepted, reason = trigger.set_with_reason_notice("debounce_ms", 300, nil, function() return true end)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(reason, "invalid")
	end)

	says("does not try to store the opposite of a number", {},
		function(trigger) helpers.assert_eq(trigger.toggle("debounce_ms"), false) end, {})
end)
