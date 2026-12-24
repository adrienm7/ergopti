--- tests/unit/ai/engine/settings/test_settings_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Generation Settings Outcomes (Linux)
--- DESCRIPTION:
--- Drives the generation settings owner over recording preference, logger and
--- outdated-entry ports: bounds, cache, the min/max relation, which writer is
--- called with which arguments, and what a refused write leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keys = require("settings.engine.keys").KEY

local NAME = "ai.engine.settings.settings"
local TEMP, CONTEXT = Keys.LLM_GENERATION_TEMPERATURE, Keys.LLM_GENERATION_CONTEXT_LENGTH
local MIN, MAX = Keys.LLM_GENERATION_MIN_WORDS, Keys.LLM_GENERATION_MAX_WORDS
local NAV = Keys.LLM_GENERATION_RESET_ON_NAV

--- Recording preference port: every call is kept with its arguments.
local function preferences(stored)
	local port = { stored = stored or {}, calls = {}, source = { status = "ok", content = "a" }, accept = true }
	local function log(...) port.calls[#port.calls + 1] = { ... } end
	function port.get(path) log("get", path); return port.stored[path] end
	function port.set(path, value) log("set", path, value); return port.accept end
	function port.delete(path) log("delete", path); return port.accept end
	function port.set_with_notice(path, value, notice) log("set_with_notice", path, value, notice); return port.accept end
	function port.get_many(paths)
		log("get_many", paths[1])
		local values = {}
		for _, path in ipairs(paths) do values[path] = port.stored[path] end
		return values, port.source
	end
	function port.set_many(values, source, admission)
		log("set_many", values, source, admission)
		if port.during_write then port.during_write() end
		return port.accept
	end
	function port.set_many_with_notice(values, source, admission, notice)
		log("set_many_with_notice", values, source, admission, notice); return port.accept
	end
	function port.mark_config_read(document, path, mark, accepts)
		if document[path] ~= nil and accepts(document[path]) then mark(path) end
	end
	function port.writes()
		local out = {}
		for _, call in ipairs(port.calls) do
			if call[1] ~= "get" and call[1] ~= "get_many" then out[#out + 1] = call end
		end
		return out
	end
	return port
end

--- Loads a fresh owner over the doubles and restores every replaced module.
--- @param options table stored values, manifest double, or no_storage.
local function with(options, body)
	local outdated_name, logger_name = "settings.engine.migration.outdated", "core.logger.engine.shim"
	local names = { NAME, outdated_name, logger_name, "ai.engine.preferences", "menu.engine.manifest_reader" }
	local previous, preload = {}, package.preload["ai.engine.preferences"]
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local world = { reports = {}, errors = {} }
	world.port = preferences(options.stored)
	package.loaded[outdated_name] = { REFUSED = "refused",
		report = function(path, detail) world.reports[#world.reports + 1] = { path, detail } end }
	package.loaded[logger_name] = setmetatable({ error = function(_, message, ...)
		world.errors[#world.errors + 1] = message
		world.error_arguments = { ... }
	end },
		{ __index = function() return function() end end })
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

helpers.describe("generation settings: reads", function()
	it("returns a stored value once and then serves it from the cache", { stored = { [TEMP] = 0.5 } },
		function(settings, port)
			helpers.assert_eq(settings.get("temperature"), 0.5)
			port.stored[TEMP] = 0.8
			helpers.assert_eq(settings.get("temperature"), 0.5)
			helpers.assert_eq(#port.calls, 1)
		end)

	it("answers the shipped value for an absent entry without reporting it, and caches it", {},
		function(settings, port, world)
			helpers.assert_eq(settings.get("context_length"), 500)
			helpers.assert_eq(settings.get("context_length"), 500)
			helpers.assert_eq(#port.calls, 1)
			helpers.assert_eq(#world.reports, 0)
		end)

	it("reports a refused stored value under its own path", { stored = { [TEMP] = 12 } },
		function(settings, _, world)
			helpers.assert_eq(settings.get("temperature"), 0.1)
			helpers.assert_eq(world.reports, { { TEMP, "refused" } })
		end)

	it("accepts both ends of each range and refuses one step outside", {}, function(settings, port)
		for _, case in ipairs({
			{ "temperature", 0, 1.3, -0.1, 1.4 }, { "context_length", 80, 4000, 79, 4001 },
		}) do
			for index = 2, 3 do
				settings._reset()
				port.stored = { [case[1] == "temperature" and TEMP or CONTEXT] = case[index] }
				helpers.assert_eq(settings.get(case[1]), case[index])
			end
			for index = 4, 5 do
				helpers.assert_eq(settings.set(case[1], case[index]), false, case[1] .. " " .. case[index])
			end
		end
		helpers.assert_eq(#port.writes(), 0)
	end)

	it("refuses a fraction only for whole-number settings, and a wrong type", {}, function(settings, port)
		helpers.assert_eq(settings.set("temperature", 0.55), true)
		helpers.assert_eq(settings.set("context_length", 100.5), false)
		helpers.assert_eq(settings.set("temperature", "0.5"), false)
		helpers.assert_eq(settings.set("reset_on_nav", 1), false)
		helpers.assert_eq(settings.set("auto_raise_temp", "false"), false)
		helpers.assert_eq(settings.set("sequential_mode", 0), false)
		helpers.assert_eq(#port.writes(), 1)
	end)

	it("treats a setting with no usable shipped answer as unavailable", { manifest = {
		default_for = function(path) if path == TEMP then return "warm" end error("no default") end,
	} }, function(settings, port, world)
		helpers.assert_nil(settings.get("temperature"))
		helpers.assert_nil(settings.get("context_length"))
		local accepted, reason = settings.set_with_reason("temperature", 0.5)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(reason, "invalid")
		helpers.assert_eq(#port.writes(), 0)
		helpers.assert_true(#world.errors > 0)
		helpers.assert_eq(settings.reload_configuration(), false)
	end)

	it("falls back to the shipped answer without storage and refuses writes", { no_storage = true },
		function(settings)
			helpers.assert_eq(settings.get("temperature"), 0.1)
			local accepted, reason = settings.set_with_reason("temperature", 0.5)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(reason, "persistence")
		end)
end)

helpers.describe("generation settings: writes", function()
	it("stores a change, publishes it and returns true", {}, function(settings, port)
		helpers.assert_eq(settings.set("temperature", 0.5), true)
		helpers.assert_eq(port.writes(), { { "set", TEMP, 0.5 } })
		helpers.assert_eq(settings.get("temperature"), 0.5)
	end)

	it("removes the entry when the value is the shipped one", {}, function(settings, port)
		helpers.assert_eq(settings.set("temperature", 0.1), true)
		helpers.assert_eq(port.writes(), { { "delete", TEMP } })
	end)

	it("keeps the active value and names the reason when the write is refused", { stored = { [TEMP] = 0.3 } },
		function(settings, port)
			helpers.assert_eq(settings.get("temperature"), 0.3)
			port.accept = false
			local accepted, reason = settings.set_with_reason("temperature", 0.5)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(reason, "persistence")
			helpers.assert_eq(settings.get("temperature"), 0.3)
		end)

	it("passes the notice to the notifying writer", {}, function(settings, port)
		local notice = function() end
		helpers.assert_eq(settings.set_with_reason("temperature", 0.5, nil, nil, notice), true)
		helpers.assert_eq(port.writes(), { { "set_with_notice", TEMP, 0.5, notice } })
	end)

	it("passes a retained source and admission to the guarded writer", {}, function(settings, port)
		local source, admission = { status = "ok", content = "a" }, function() return true end
		helpers.assert_eq(settings.set("temperature", 0.5, source, admission), true)
		local call = port.writes()[1]
		helpers.assert_eq(call[1], "set_many")
		helpers.assert_eq(call[2], { [TEMP] = 0.5 })
		helpers.assert_true(call[3] == source)
		helpers.assert_true(call[4] == admission)
	end)

	it("passes source, admission and notice together", {}, function(settings, port)
		local source, admission, notice = { status = "ok", content = "a" }, function() end, {}
		helpers.assert_eq(settings.set_with_reason("temperature", 0.5, source, admission, notice), true)
		local call = port.writes()[1]
		helpers.assert_eq(call[1], "set_many_with_notice")
		helpers.assert_true(call[3] == source and call[4] == admission and call[5] == notice)
	end)

	it("refuses an incomplete guarded write", {}, function(settings, port)
		local source, admission = { status = "ok", content = "a" }, function() end
		for _, case in ipairs({ { source, nil }, { nil, admission }, { "a", admission }, { source, true } }) do
			local accepted, reason = settings.set_with_reason("temperature", 0.5, case[1], case[2])
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(reason, "invalid")
		end
		port.set_many = nil
		helpers.assert_eq(settings.set("temperature", 0.5, source, admission), false)
		helpers.assert_eq(#port.writes(), 0)
	end)

	it("publishes only the written value so that other settings are read again",
		{ stored = { [TEMP] = 0.3, [CONTEXT] = 1000 } }, function(settings, port)
			settings.get("context_length")
			port.stored[CONTEXT] = 2000
			helpers.assert_eq(settings.set("temperature", 0.5), true)
			helpers.assert_eq(settings.get("context_length"), 2000)
		end)

	it("drops the cached value instead of publishing when the guard says no", { stored = { [TEMP] = 0.3, [CONTEXT] = 1000 } },
		function(settings, port)
			settings.get("temperature"); settings.get("context_length")
			port.stored = { [TEMP] = 0.8, [CONTEXT] = 2000 }
			helpers.assert_eq(settings.set_with_reason("temperature", 0.5, nil, nil, nil, function() return false end), true)
			helpers.assert_eq(settings.get("temperature"), 0.8)
			helpers.assert_eq(settings.get("context_length"), 1000, "the other cached values stay")
		end)

	it("leaves a cache replaced during the write alone", {}, function(settings, port)
		local replacement = { temperature = 1.0 }
		port.during_write = function() settings.restore_configuration({ values = replacement }) end
		helpers.assert_eq(settings.set("temperature", 0.5, { status = "ok", content = "a" }, function() return true end), true)
		helpers.assert_eq(settings.get("temperature"), 1.0)
		helpers.assert_eq(replacement, { temperature = 1.0 })
	end)

	it("leaves a value changed during the write alone", {}, function(settings, port)
		local values = {}
		settings.restore_configuration({ values = values })
		port.during_write = function() values.temperature = 1.0 end
		helpers.assert_eq(settings.set("temperature", 0.5, { status = "ok", content = "a" }, function() return true end), true)
		helpers.assert_eq(settings.get("temperature"), 1.0)
	end)
end)

helpers.describe("generation settings: word bounds relation", function()
	it("reads the opposite bound and writes against that exact source", { stored = { [MAX] = 10 } },
		function(settings, port)
			helpers.assert_eq(settings.set("min_words", 10), true, "equal bounds are allowed")
			helpers.assert_eq(port.calls[1], { "get_many", MAX })
			local call = port.writes()[1]
			helpers.assert_eq(call[1], "set_many")
			helpers.assert_eq(call[2], { [MIN] = 10 })
			helpers.assert_true(call[3] == port.source)
			helpers.assert_nil(call[4])
		end)

	it("uses the notifying writer with the relation source", { stored = { [MIN] = 5 } }, function(settings, port)
		local notice = {}
		helpers.assert_eq(settings.set_with_reason("max_words", 5, nil, nil, notice), true)
		helpers.assert_eq(port.calls[1], { "get_many", MIN })
		local call = port.writes()[1]
		helpers.assert_eq(call[1], "set_many_with_notice")
		helpers.assert_true(call[3] == port.source)
		helpers.assert_nil(call[4])
		helpers.assert_true(call[5] == notice)
	end)

	it("refuses a minimum above the maximum and a maximum below the minimum", { stored = { [MAX] = 10, [MIN] = 5 } },
		function(settings, port)
			for _, case in ipairs({ { "min_words", 11 }, { "max_words", 4 } }) do
				local accepted, reason = settings.set_with_reason(case[1], case[2])
				helpers.assert_eq(accepted, false)
				helpers.assert_eq(reason, "invalid")
			end
			helpers.assert_eq(#port.writes(), 0)
		end)

	it("treats a zero maximum as unlimited on both sides", { stored = { [MAX] = 0, [MIN] = 5 } },
		function(settings)
			helpers.assert_eq(settings.set("min_words", 20), true)
			helpers.assert_eq(settings.set("max_words", 0), true)
		end)

	it("judges an unreadable opposite bound by the shipped one", { stored = { [MAX] = "many", [MIN] = 99 } },
		function(settings)
			helpers.assert_eq(settings.set("min_words", 16), false, "shipped maximum is 15")
			helpers.assert_eq(settings.set("min_words", 15), true)
			helpers.assert_eq(settings.set("max_words", 2), false, "shipped minimum is 3")
			helpers.assert_eq(settings.set("max_words", 3), true)
		end)

	it("refuses when the bounds cannot be read", {}, function(settings, port)
		for _, answer in ipairs({
			function() error("broken") end,
			function() return nil, { status = "ok" } end,
			function() return {}, nil end,
		}) do
			port.get_many = answer
			local accepted, reason = settings.set_with_reason("min_words", 2)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(reason, "persistence")
		end
		helpers.assert_eq(#port.writes(), 0)
	end)

	it("refuses an editor whose source moved on", {}, function(settings, port)
		local admission = function() return true end
		for _, source in ipairs({ { status = "ok", content = "b" }, { status = "absent", content = "a" }, "a" }) do
			local accepted, reason = settings.set_with_reason("min_words", 2, source, admission)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(reason, "persistence")
		end
		helpers.assert_eq(#port.writes(), 0)
		local same = { status = "ok", content = "a" }
		helpers.assert_eq(settings.set("min_words", 2, same, admission), true)
		helpers.assert_true(port.writes()[1][3] == same, "the editor's own source is written against")
	end)
end)

helpers.describe("generation settings: menu and configuration ports", function()
	it("offers the presets of each setting", {}, function(settings)
		helpers.assert_eq(settings.presets("temperature"), { 0.0, 0.1, 0.3, 0.5, 0.8, 1.0, 1.3 })
		helpers.assert_eq(settings.presets("context_length"), { 100, 250, 500, 1000, 2000, 4000 })
		helpers.assert_eq(settings.presets("min_words"), { 1, 2, 3, 5, 10, 15, 20 })
		helpers.assert_eq(settings.presets("max_words"), { 0, 5, 10, 15, 20, 50, 100 })
		helpers.assert_eq(settings.presets("reset_on_nav"), {})
	end)

	it("states the declared range and nothing for a switch", {}, function(settings)
		helpers.assert_eq(settings.bounds("context_length"), { min = 80, max = 4000 })
		helpers.assert_eq(settings.bounds("min_words"), { min = 1, max = 20 })
		helpers.assert_nil(settings.bounds("reset_on_nav"))
	end)

	it("marks only values it accepts", {}, function(settings)
		local marked = {}
		settings.mark_config_reads({ [TEMP] = 0.5, [CONTEXT] = 5, [NAV] = false }, function(path) marked[path] = true end)
		helpers.assert_eq(marked, { [TEMP] = true, [NAV] = true })
	end)

	it("restores the captured cache and shipped answers", { stored = { [TEMP] = 0.5 } }, function(settings, port)
		settings.get("temperature")
		local snapshot = settings.configuration_snapshot()
		port.stored = { [TEMP] = 0.8 }
		helpers.assert_eq(settings.reload_configuration(), true)
		helpers.assert_eq(settings.get("temperature"), 0.8)
		helpers.assert_eq(settings.restore_configuration(snapshot), true)
		helpers.assert_eq(settings.get("temperature"), 0.5)
		settings.restore_configuration({ values = {}, shipped = { temperature = 0.3 } })
		port.stored = {}
		helpers.assert_eq(settings.get("temperature"), 0.3)
	end)

	it("forgets cached values on reset", { stored = { [TEMP] = 0.5 } }, function(settings, port)
		settings.get("temperature")
		port.stored = { [TEMP] = 0.8 }
		settings._reset()
		helpers.assert_eq(settings.get("temperature"), 0.8)
	end)
end)

helpers.describe("generation settings: missing shipped answers and boundaries", function()
	it("does not serve a stored value for a setting without a shipped answer", {
		stored = { [TEMP] = 0.5 }, manifest = { default_for = function() error("no default") end },
	}, function(settings)
		helpers.assert_nil(settings.get("temperature"))
	end)

	it("refuses a word bound whose opposite has no shipped answer", {
		manifest = { default_for = function(path) if path == MIN then return 3 end error("no default") end },
	}, function(settings, port)
		local accepted, reason = settings.set_with_reason("min_words", 2)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(reason, "persistence")
		helpers.assert_eq(#port.writes(), 0)
	end)

	it("applies the relation from a bound of one word", { stored = { [MAX] = 1 } }, function(settings, port)
		helpers.assert_eq(settings.set("min_words", 2), false)
		port.stored = { [MIN] = 3 }
		helpers.assert_eq(settings.set("max_words", 1), false)
	end)

	it("names what was expected in the refusal", {}, function(settings, _, world)
		settings.set("context_length", 5)
		helpers.assert_eq(world.error_arguments, { "context_length", "5", "80..4000" })
		settings.set("reset_on_nav", 1)
		helpers.assert_eq(world.error_arguments, { "reset_on_nav", "1", "a boolean" })
	end)

	it("resolves the shipped answers again after a reset", { manifest = (function()
		local shipped = { value = 0.2 }
		shipped.default_for = function(path) if path == TEMP then return shipped.value end return true end
		return shipped
	end)() }, function(settings)
		helpers.assert_eq(settings.get("temperature"), 0.2)
		require("menu.engine.manifest_reader").value = 0.4
		settings._reset()
		helpers.assert_eq(settings.get("temperature"), 0.4)
	end)
end)
