--- tests/unit/hotstrings/engine/dynamic/test_dynamic_core_reports.lua

--- ==============================================================================
--- MODULE: Dynamic Hotstrings Orchestration Reports
--- DESCRIPTION:
--- What the core logs while it starts, rolls back, stops and refuses a
--- magic-key change, and what a stop issued from inside a start leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Loads the core over three engines that succeed unless told otherwise.
local function world()
	local w = { log = {}, answers = {}, starts = 0 }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success" }) do
		logger[level] = function(tag, format, ...)
			w.log[#w.log + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	local function answer(name, ...)
		local given = w.answers[name]
		if type(given) == "function" then return given(...) end
		return given == nil or given
	end
	local function engine(module, name, methods)
		local e = {}
		for _, method in ipairs(methods) do
			e[method] = function(...)
				if name .. "." .. method == "personal.start" then w.starts = w.starts + 1 end
				return answer(name .. "." .. method, ...)
			end
		end
		package.loaded["hotstrings.engine.dynamic." .. module] = e
		return e
	end
	w.personal = engine("personal_info", "personal",
		{ "start", "stop", "get_info", "get_trigger_char", "set_trigger_char" })
	w.rules = engine("rules_engine", "rules", { "start", "stop", "inject_data", "set_trigger_char" })
	engine("user_code", "user", { "start", "stop" })
	package.loaded["hotstrings.engine.dynamic.init"] = nil
	w.core = require("hotstrings.engine.dynamic.init")
	--- The messages of one level, in order, and the log emptied.
	function w.take(level)
		local texts = {}
		for _, line in ipairs(w.log) do
			helpers.assert_eq(line.tag, "dynamic_hotstrings")
			if line.level == level then texts[#texts + 1] = line.text end
		end
		return texts
	end
	--- The levels logged so far, in order.
	function w.levels()
		local levels = {}
		for index, line in ipairs(w.log) do levels[index] = line.level end
		w.log = {}
		return table.concat(levels, ",")
	end
	return w
end

helpers.describe("dynamic hotstrings core reports (dynamic-core-reports)", function()
	helpers.it("announces each step of a start and pairs a stop (dynamic-core-reports)", function()
		local w = world()
		helpers.assert_eq(w.core.start("/b/", {}), true)
		helpers.assert_eq(w.levels(), "debug,debug,debug,info")
		helpers.assert_eq(w.core.stop(), true)
		helpers.assert_eq(w.levels(), "start,success")
	end)

	helpers.it("names the step that failed (dynamic-core-reports)", function()
		local steps = {
			["personal.start"] = "personal-info start",
			["rules.inject_data"] = "personal-data injection",
			["rules.start"] = "rules-engine start",
			["user.start"] = "programmable-user start",
		}
		for call, label in pairs(steps) do
			local w = world()
			w.answers[call] = false
			helpers.assert_eq(w.core.start("/b/", {}), false, call)
			helpers.assert_eq(table.concat(w.take("error"), "|"),
				"Dynamic-hotstrings start step '" .. label .. "' failed (callback content withheld; "
				.. "terminal type: boolean).|Dynamic hotstrings core start rolled back after " .. label .. ".")
		end
	end)

	helpers.it("names each engine that would not stop (dynamic-core-reports)", function()
		for call, label in pairs({ ["user.stop"] = "user_code", ["rules.stop"] = "rules_engine" }) do
			local w = world()
			w.answers["user.start"], w.answers[call] = false, false
			w.core.start("/b/", {})
			helpers.assert_eq(w.take("error")[2], "Dynamic-hotstrings rollback could not stop " .. label
				.. " (callback content withheld; terminal type: boolean).")
			w.log = {}
			helpers.assert_eq(w.core.stop(), false)
			helpers.assert_eq(table.concat(w.take("error"), "|"),
				"Dynamic hotstrings core retains exact cleanup ownership.")
		end
	end)

	helpers.it("forgets a start that a stop and a nested start replaced (dynamic-core-reports)", function()
		local w = world()
		local nested
		local keymap = {}
		w.answers["personal.start"] = function()
			if w.starts > 1 then return true end
			helpers.assert_eq(w.core.stop(), true)
			nested = w.core.start("/b/", keymap)
			return false
		end
		helpers.assert_eq(w.core.start("/b/", keymap), false)
		helpers.assert_eq(nested, true, "a stop releases the start in progress")
		helpers.assert_eq(w.core.start("/b/", keymap), true)
		helpers.assert_eq(w.starts, 3, "the rollback stopped the engines, so they start again")
	end)

	helpers.it("says why a magic-key change was refused (dynamic-core-reports)", function()
		local cases = {
			{ setup = function() end, char = "",
				text = "set_trigger_char(): expected a non-empty string — both engines unchanged." },
			{ setup = function(w) w.personal.set_trigger_char = nil end,
				text = "Trigger-key propagation refused: paired engine API is incomplete." },
			{ setup = function(w) w.answers["rules.set_trigger_char"] = false end,
				text = "Trigger-key propagation refused: rules engine did not commit." },
		}
		for _, case in ipairs(cases) do
			local w = world()
			case.setup(w)
			helpers.assert_eq(w.core.set_trigger_char(case.char or "!"), false, case.text)
			helpers.assert_eq(table.concat(w.take("error"), "|"), case.text)
		end
	end)
end)
