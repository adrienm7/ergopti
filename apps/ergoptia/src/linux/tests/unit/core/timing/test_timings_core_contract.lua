--- tests/unit/core/timing/test_timings_core_contract.lua

--- ==============================================================================
--- MODULE: Shared Timings Reader Refusals
--- DESCRIPTION:
--- Pins what a driver sees when it binds the shared timings reader: every port
--- is required on its own, each refusal carries its whole message, and the load
--- is reported once, at the level and in the namespace the driver chose, with
--- the number of sections.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings_core")

--- The error text of a refused call, without the position Lua adds.
--- @param fn function
--- @return string
local function refusal(fn)
	return (tostring(helpers.assert_throws(fn)):gsub("^[^\n]-%.lua:%d+: ", ""))
end

--- Complete ports over a two-section registry, and the lines they log.
--- @param level string
--- @return table ports
--- @return table lines
local function complete(level)
	local lines = {}
	local function sink(name)
		return function(log, template, ...) lines[#lines + 1] = { name, log, string.format(template, ...) } end
	end
	return {
		logger = { done = sink("done"), info = sink("info") },
		log = "tests.timings",
		loaded_level = level,
		shared_path = function(rel) return "/shared/" .. rel end,
		parse = function(path)
			helpers.assert_eq(path, "/shared/core/timing/data/constants.toml")
			return { sections = { ui = { delay_ms = 250 }, ai = { days = 7 } } }
		end,
	}, lines
end





-- ========================
-- ========================
-- ======= 1/ Ports =======
-- ========================
-- ========================

helpers.describe("the ports of the shared timings reader", function()
	local NEEDS = "a timings reader needs a logger, a log namespace, a loaded_level, a shared_path and a parse port"

	helpers.it("are each required on their own", function()
		helpers.assert_eq(refusal(function() Timings.new(nil) end), NEEDS)
		for _, name in ipairs({ "logger", "log", "loaded_level", "shared_path", "parse" }) do
			local ports = complete("done")
			ports[name] = nil
			helpers.assert_eq(refusal(function() Timings.new(ports) end), NEEDS, "without " .. name)
			ports[name] = 1
			helpers.assert_eq(refusal(function() Timings.new(ports) end), NEEDS, "with a number as " .. name)
		end
		local ports = complete("warn")
		helpers.assert_eq(refusal(function() Timings.new(ports) end), NEEDS, "with another level")
	end)

	helpers.it("report the load once, at the chosen level and namespace", function()
		for _, level in ipairs({ "done", "info" }) do
			local ports, lines = complete(level)
			Timings.new(ports)
			helpers.assert_eq(lines, { { level, "tests.timings", "Shared timings registry loaded (2 section(s))." } })
		end
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Refusals =======
-- ===========================
-- ===========================

helpers.describe("the refusals of the shared timings reader", function()
	helpers.it("name the registry they could not reach or read", function()
		local ports = complete("done")
		ports.shared_path = function() return nil end
		helpers.assert_eq(refusal(function() Timings.new(ports) end),
			"[timings] the _shared/ tree is unreachable — cannot locate core/timing/data/constants.toml")
		for _, parsed in ipairs({ false, {}, { sections = {} } }) do
			ports = complete("done")
			ports.parse = function() return parsed end
			helpers.assert_eq(refusal(function() Timings.new(ports) end),
				"[timings] constants.toml is missing or empty: /shared/core/timing/data/constants.toml")
		end
	end)

	helpers.it("name the section and the key asked for", function()
		local ports = complete("done")
		ports.parse = function() return { sections = { ui = { half_ms = 0.5, label = "x" }, scalar = 3 } } end
		local timings = Timings.new(ports)
		for _, read in ipairs({ "ms", "sec", "count" }) do
			helpers.assert_eq(refusal(function() timings[read]("absent", "k") end),
				"[timings] missing section [absent] in constants.toml")
			helpers.assert_eq(refusal(function() timings[read]("scalar", "k") end),
				"[timings] missing section [scalar] in constants.toml")
			helpers.assert_eq(refusal(function() timings[read]("ui", "label") end),
				"[timings] missing or non-numeric key [ui].label in constants.toml")
			helpers.assert_eq(refusal(function() timings[read](nil, "k") end),
				"[timings] missing section [nil] in constants.toml")
			helpers.assert_eq(refusal(function() timings[read]("ui", false) end),
				"[timings] missing or non-numeric key [ui].false in constants.toml")
		end
		for _, read in ipairs({ "ms", "sec" }) do
			helpers.assert_eq(refusal(function() timings[read]("ui", "half_ms") end),
				"[timings] [ui].half_ms is not an integer number of milliseconds in constants.toml")
		end
		helpers.assert_eq(timings.count("ui", "half_ms"), 0.5)
	end)
end)
