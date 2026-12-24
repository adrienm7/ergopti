--- tests/unit/ai/engine/settings/test_display_settings_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Display Settings Outcomes (Linux)
--- DESCRIPTION:
--- Drives the display settings owner over recording preference and
--- outdated-entry ports: accepted values, cache, which writer receives what,
--- and what a refused or superseded write leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keys = require("settings.engine.keys").KEY

local NAME = "ai.engine.settings.display_settings"
local INDENT = "llm.display.pred_indent"
local BAR = "llm.display.show_info_bar"
local STREAMING = "llm.display.streaming"

local function preferences(stored)
	local port = { stored = stored or {}, calls = {}, accept = true }
	local function log(...) port.calls[#port.calls + 1] = { ... } end
	function port.get(path) log("get", path); return port.stored[path] end
	function port.set(path, value)
		log("set", path, value)
		if port.during_write then port.during_write() end
		return port.accept
	end
	function port.set_many(values, source, admission) log("set_many", values, source, admission); return port.accept end
	function port.set_many_with_notice(values, source, admission, notice)
		log("set_many_with_notice", values, source, admission, notice)
		if port.notify then notice.acknowledge() end
		return port.accept
	end
	function port.mark_config_read(document, path, mark, accepts)
		if document[path] ~= nil and accepts(document[path]) then mark(path) end
	end
	function port.writes()
		local out = {}
		for _, call in ipairs(port.calls) do if call[1] ~= "get" then out[#out + 1] = call end end
		return out
	end
	return port
end

local function with(options, body)
	local outdated = "settings.engine.migration.outdated"
	local logger = "core.logger.engine.shim"
	local names = { NAME, outdated, logger, "ai.engine.preferences", "menu.engine.manifest_reader" }
	local previous, preload = {}, package.preload["ai.engine.preferences"]
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local world = { reports = {}, errors = {} }
	package.loaded[logger] = setmetatable({ error = function(_, message) world.errors[#world.errors + 1] = message end },
		{ __index = function() return function() end end })
	world.port = preferences(options.stored)
	package.loaded[outdated] = { REFUSED = "refused",
		report = function(path, detail) world.reports[#world.reports + 1] = { path, detail } end }
	if options.manifest then package.loaded["menu.engine.manifest_reader"] = options.manifest end
	if options.no_storage then
		package.loaded["ai.engine.preferences"] = nil
		package.preload["ai.engine.preferences"] = function() error("no storage") end
	else
		package.loaded["ai.engine.preferences"] = world.port
	end
	package.loaded[NAME] = nil
	local ok, err = xpcall(function() body(require(NAME), world.port, world) end, debug.traceback)
	package.preload["ai.engine.preferences"] = preload
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

local function it(name, options, body)
	helpers.it(name, function() with(options, body) end)
end

helpers.describe("display settings: reads", function()
	it("serves a stored value from the cache after one read", { stored = { [BAR] = false } }, function(display, port)
		helpers.assert_eq(display.get("show_info_bar"), false)
		port.stored[BAR] = true
		helpers.assert_eq(display.get("show_info_bar"), false)
		helpers.assert_eq(port.calls, { { "get", BAR } })
	end)

	it("answers and caches the shipped value for an absent entry", {}, function(display, port, world)
		helpers.assert_eq(display.get("pred_indent"), -3)
		helpers.assert_eq(display.get("pred_indent"), -3)
		helpers.assert_eq(#port.calls, 1)
		helpers.assert_eq(#world.reports, 0)
	end)

	it("reports a refused stored value and uses the shipped one", { stored = { [INDENT] = 8 } },
		function(display, _, world)
			helpers.assert_eq(display.get("pred_indent"), -3)
			helpers.assert_eq(world.reports, { { INDENT, "refused" } })
		end)

	it("accepts exactly the indentation catalogue", {}, function(display, port)
		for _, value in ipairs({ -7, 0, 7 }) do
			display._reset()
			port.stored[INDENT] = value
			helpers.assert_eq(display.get("pred_indent"), value)
		end
		for _, value in ipairs({ -8, 8, 0.5, "1" }) do
			helpers.assert_eq(display.set("pred_indent", value), false, tostring(value))
		end
		helpers.assert_eq(display.indent_values()[1], -7)
		helpers.assert_eq(#display.indent_values(), 15)
	end)

	it("answers nil for an unknown setting", {}, function(display, port)
		helpers.assert_nil(display.get("nope"))
		local accepted, reason = display.set_with_reason_notice("nope", true)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(reason, "invalid")
		helpers.assert_eq(display.toggle("nope"), false)
		helpers.assert_eq(#port.calls, 0)
	end)

	it("offers nothing when the manifest default is missing or mistyped", { manifest = {
		default_for = function(path) if path == BAR then return "yes" end error("no default") end,
		find_entry_by_path = function() error("unused") end,
	} }, function(display, port)
		helpers.assert_nil(display.get("show_info_bar"))
		helpers.assert_nil(display.get("streaming"))
		helpers.assert_eq(display.set("show_info_bar", true), false)
		helpers.assert_eq(display.set("streaming", true), false)
		helpers.assert_eq(#port.writes(), 0)
		helpers.assert_eq(display.reload_configuration(), false)
	end)

	it("serves the shipped value without storage and refuses writes", { no_storage = true }, function(display)
		helpers.assert_eq(display.get("streaming"), true)
		local accepted, reason = display.set_with_reason_notice("streaming", false)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(reason, "unconfirmed")
	end)
end)

helpers.describe("display settings: writes", function()
	it("persists then publishes", {}, function(display, port)
		helpers.assert_eq(display.set("pred_indent", 2), true)
		helpers.assert_eq(port.writes(), { { "set", INDENT, 2 } })
		helpers.assert_eq(display.get("pred_indent"), 2)
	end)

	it("writes against a retained source", {}, function(display, port)
		local source = {}
		helpers.assert_eq(display.set("streaming", false, source), true)
		local call = port.writes()[1]
		helpers.assert_eq(call[1], "set_many")
		helpers.assert_eq(call[2], { [STREAMING] = false })
		helpers.assert_true(call[3] == source)
	end)

	it("keeps the live value when the write is refused", {}, function(display, port)
		port.accept = nil
		helpers.assert_eq(display.set("streaming", false), false)
		helpers.assert_eq(display.get("streaming"), true)
	end)

	it("toggles a switch and refuses to toggle a number", {}, function(display, port)
		helpers.assert_eq(display.toggle("streaming"), true)
		helpers.assert_eq(display.get("streaming"), false)
		helpers.assert_eq(display.toggle("streaming"), true)
		helpers.assert_eq(display.get("streaming"), true)
		helpers.assert_eq(display.toggle("pred_indent"), false)
		helpers.assert_eq(#port.writes(), 2)
	end)

	it("carries source, admission and its own notice receipt", {}, function(display, port)
		local source, admission = {}, function() return true end
		local accepted, reason, noticed = display.set_with_reason_notice("streaming", false, source, admission)
		helpers.assert_eq(accepted, true)
		helpers.assert_nil(reason)
		helpers.assert_eq(noticed, false)
		local call = port.writes()[1]
		helpers.assert_eq(call[1], "set_many_with_notice")
		helpers.assert_eq(call[2], { [STREAMING] = false })
		helpers.assert_true(call[3] == source and call[4] == admission)
		helpers.assert_true(call[5].admit == admission)
		port.notify = true
		local _, _, again = display.set_with_reason_notice("streaming", true, source, admission)
		helpers.assert_eq(again, true)
	end)

	it("names an unconfirmed guarded write", {}, function(display, port)
		port.accept = false
		local accepted, reason = display.set_with_reason_notice("streaming", false)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(reason, "unconfirmed")
	end)

	it("drops the cache instead of publishing when the guard says no", { stored = { [STREAMING] = true } },
		function(display, port)
			display.get("streaming")
			helpers.assert_eq(display.set_with_reason_notice("streaming", false, nil, nil, function() return false end), true)
			port.stored[STREAMING] = false
			helpers.assert_eq(display.get("streaming"), false)
			helpers.assert_eq(#port.calls, 3, "the value is read again")
		end)

	it("leaves a cache replaced during the write alone", {}, function(display, port)
		local values = { streaming = true }
		port.during_write = function() display.restore_configuration({ values = values, defaults = {} }) end
		helpers.assert_eq(display.set("streaming", false), true)
		helpers.assert_eq(values, { streaming = true })
	end)

	it("leaves a value changed during the write alone", {}, function(display, port)
		local values = {}
		display.restore_configuration({ values = values, defaults = {} })
		port.during_write = function() values.streaming = true end
		helpers.assert_eq(display.set("streaming", false), true)
		helpers.assert_eq(values.streaming, true)
	end)
end)

helpers.describe("display settings: configuration ports", function()
	it("marks only accepted display leaves", {}, function(display)
		local marked = {}
		display.mark_config_reads({ [Keys.LLM_DISPLAY_PRED_INDENT] = 99, [Keys.LLM_DISPLAY_STREAMING] = false },
			function(path) marked[path] = true end)
		helpers.assert_eq(marked, { [Keys.LLM_DISPLAY_STREAMING] = true })
	end)

	it("reloads, then restores the captured cache and defaults", { stored = { [INDENT] = 1 } }, function(display, port)
		display.get("pred_indent")
		local snapshot = display.configuration_snapshot()
		port.stored = { [INDENT] = 2 }
		helpers.assert_eq(display.reload_configuration(), true)
		helpers.assert_eq(display.get("pred_indent"), 2)
		helpers.assert_eq(display.restore_configuration(snapshot), true)
		helpers.assert_eq(display.get("pred_indent"), 1)
		display.restore_configuration({ values = {}, defaults = { pred_indent = 4 } })
		port.stored = {}
		helpers.assert_eq(display.get("pred_indent"), 4)
	end)
end)

helpers.describe("display settings: diagnostics and cost", function()
	it("logs an unknown setting name and nothing for a known one", {}, function(display, _, world)
		display.get("streaming")
		helpers.assert_eq(#world.errors, 0)
		display.get("nope")
		helpers.assert_true(world.errors[1]:find("Unknown display setting", 1, true) ~= nil)
	end)

	it("asks the manifest for a default only once", { manifest = (function()
		local manifest = { calls = 0 }
		manifest.default_for = function() manifest.calls = manifest.calls + 1; return true end
		return manifest
	end)() }, function(display)
		local manifest = require("menu.engine.manifest_reader")
		manifest.calls = 0
		display.set("streaming", false)
		display.set("streaming", true)
		helpers.assert_eq(manifest.calls, 1)
	end)
end)
