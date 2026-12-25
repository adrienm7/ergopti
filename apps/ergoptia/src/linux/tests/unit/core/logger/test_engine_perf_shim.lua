--- tests/unit/core/logger/test_engine_perf_shim.lua

--- ==============================================================================
--- MODULE: Performance Budget, Logger Shim and Followed Directory (Linux)
--- DESCRIPTION:
--- Pins the shared over-budget warning, the order in which the logger shim picks
--- a backend and its print fallback, and the followed configuration directory.
--- ==============================================================================

local helpers = require("tests.helpers")

local engine = helpers.driver_root() .. "/../_shared/core/logger/engine/"
local Budget = dofile(engine .. "perf_budget.lua")
local Followed = dofile(engine .. "followed_config_dir.lua")

--- Asserts that fn raises with `text`, blamed on this file.
local function raises_at_caller(fn, text)
	local ok, err = pcall(fn)
	helpers.assert_true(not ok, "must raise")
	helpers.assert_true(tostring(err):find("test_engine_perf_shim.lua", 1, true) ~= nil,
		"blamed on the caller: " .. tostring(err))
	helpers.assert_true(tostring(err):find(text, 1, true) ~= nil, "message: " .. tostring(err))
end





-- =====================================
-- =====================================
-- ======= 1/ Performance Budget =======
-- =====================================
-- =====================================

--- A warn function recording its calls.
local function recorder()
	local calls = {}
	return function(...) calls[#calls + 1] = { ... } end, calls
end

helpers.describe("perf budget: report", function()
	helpers.it("warns only strictly over budget, rounding the measure and flooring the budget", function()
		local warn, calls = recorder()
		helpers.assert_eq(Budget.report(warn, "m", "boot", 0, 5), false)
		helpers.assert_eq(Budget.report(warn, "m", "boot", 100, 100), false)
		helpers.assert_eq(#calls, 0)
		helpers.assert_eq(Budget.report(warn, "m", "llm.remote:open_ai-2", 101.5, 100.9), true)
		helpers.assert_eq(Budget.report(warn, "m", "boot", 101.4, 100), true)
		helpers.assert_eq(calls, {
			{ "m", "Over budget: %s took %d ms (budget %d ms).", "llm.remote:open_ai-2", 102, 100 },
			{ "m", "Over budget: %s took %d ms (budget %d ms).", "boot", 101, 100 },
		})
		helpers.assert_eq(Budget.report(warn, "m", "boot", 1, 0.5), true)
	end)

	helpers.it("refuses bad arguments at the caller", function()
		local warn = recorder()
		raises_at_caller(function() Budget.report(nil, "m", "boot", 1, 1) end, "warn must be a function")
		for _, log in ipairs({ "", 3 }) do
			raises_at_caller(function() Budget.report(warn, log, "boot", 1, 1) end, "log must be a module tag")
		end
		for _, what in ipairs({ "", "two words", "a/b", " boot", "boot ", 7 }) do
			raises_at_caller(function() Budget.report(warn, "m", what, 1, 1) end,
				"the measure must be a closed code, got " .. tostring(what))
		end
		for _, elapsed in ipairs({ -1, 0 / 0, "1" }) do
			raises_at_caller(function() Budget.report(warn, "m", "boot", elapsed, 1) end,
				"elapsed_ms must be a nonnegative number")
		end
		for _, budget in ipairs({ 0, -1, "1" }) do
			raises_at_caller(function() Budget.report(warn, "m", "boot", 1, budget) end,
				"budget_ms must be positive")
		end
	end)
end)

helpers.describe("perf budget: judge", function()
	local function logger()
		local warn, warns = recorder()
		local err, errors = recorder()
		return { warn = warn, error = err }, warns, errors
	end

	helpers.it("reads the budget and reports through the logger's warn", function()
		local log, warns, errors = logger()
		helpers.assert_eq(Budget.judge(log, "m", "boot", 20, function() return 10 end), true)
		helpers.assert_eq(Budget.judge(log, "m", "boot", 5, function() return 10 end), false)
		helpers.assert_eq({ #warns, #errors }, { 1, 0 })
		helpers.assert_eq(warns[1][5], 10)
	end)

	helpers.it("logs a budget it cannot read and goes on", function()
		local log, warns, errors = logger()
		helpers.assert_eq(Budget.judge(log, "m", "boot", 20, function() error("no key", 0) end), false)
		helpers.assert_eq(#warns, 0)
		helpers.assert_eq(errors, { { "m", "The %s budget could not be read: %s", "boot", "no key" } })
	end)

	helpers.it("refuses a logger or reader it cannot use", function()
		for _, bad in ipairs({ "x", { warn = print } }) do
			raises_at_caller(function() Budget.judge(bad, "m", "boot", 1, print) end,
				"logger must carry warn and error")
		end
		raises_at_caller(function() Budget.judge(nil, "m", "boot", 1, print) end,
			"logger must carry warn and error")
		raises_at_caller(function() Budget.judge(logger(), "m", "boot", 1, 10) end,
			"read_budget must be a function")
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Followed Directory =======
-- =====================================
-- =====================================

helpers.describe("followed configuration directory", function()
	helpers.it("follows a path and nothing while none is resolved", function()
		helpers.assert_eq(Followed.admit("/home/x/cfg", "owner"), "/home/x/cfg")
		helpers.assert_eq(Followed.admit("", "owner"), nil)
		helpers.assert_eq(Followed.admit(nil, "owner"), nil)
	end)

	helpers.it("raises at the caller of the driver's follow function, naming the driver", function()
		for _, bad in ipairs({ 1, false, {} }) do
			-- The driver's own wrapper stands between the caller and admit().
			local follow = assert(loadstring or load)("local admit = ... return function(d) admit(d, 'sink') end",
				"=driver_wrapper")(Followed.admit)
			raises_at_caller(function() follow(bad) end,
				"sink: the followed configuration directory must be a path")
		end
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ Logger Shim =======
-- ==============================
-- ==============================

local NAMES = { "core.logger.engine", "core.logger.engine.logger" }

--- Loads the shim with the two backends answered by `loaders`, capturing print,
--- and restores the package tables and print afterwards.
local function with_shim(loaders, body)
	local saved, real_print, printed = {}, print, {}
	for _, name in ipairs(NAMES) do
		saved[name] = { loaded = package.loaded[name], preload = package.preload[name] }
		package.loaded[name] = nil
		package.preload[name] = loaders[name] or function() error("absent " .. name) end
	end
	local ok, err = pcall(function()
		local shim = dofile(engine .. "shim.lua")
		print = function(text) printed[#printed + 1] = text end
		body(shim, printed)
	end)
	print = real_print
	for _, name in ipairs(NAMES) do
		package.loaded[name] = saved[name].loaded
		package.preload[name] = saved[name].preload
	end
	if not ok then error(err, 0) end
end

helpers.describe("logger shim", function()
	local core, driver = { which = "core" }, { which = "driver" }
	local function give(value) return function() return value end end

	helpers.it("prefers the shared core, then the driver logger", function()
		with_shim({ [NAMES[1]] = give(core), [NAMES[2]] = give(driver) }, function(shim)
			helpers.assert_true(shim == core)
		end)
		with_shim({ [NAMES[2]] = give(driver) }, function(shim) helpers.assert_true(shim == driver) end)
		with_shim({ [NAMES[1]] = give(false), [NAMES[2]] = give(driver) }, function(shim)
			helpers.assert_true(shim == driver)
		end)
	end)

	helpers.it("prints every variant in the shared format when neither loads", function()
		for _, loaders in ipairs({ {}, { [NAMES[1]] = give(false), [NAMES[2]] = give(false) } }) do
			with_shim(loaders, function(shim, printed)
				local rows = { { "debug", "DEBUG" }, { "trace", "TRACE" }, { "done", "DONE" },
					{ "info", "INFO" }, { "start", "START" }, { "success", "SUCCESS" },
					{ "evidence", "INFO" }, { "warn", "WARNING" }, { "error", "ERROR" } }
				for index, row in ipairs(rows) do
					shim[row[1]]("tag", "n=%d", index)
					local stamp, rest = tostring(printed[index]):match(
						"^(%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d):000 (.*)$")
					helpers.assert_true(stamp ~= nil, "stamp: " .. tostring(printed[index]))
					helpers.assert_eq(rest, "[" .. row[2] .. "] [tag] n=" .. index, row[1])
				end
			end)
		end
	end)

	helpers.it("keeps a lone template literal and survives a format error", function()
		with_shim({}, function(shim, printed)
			shim.info(nil, "50% %d")
			shim.info("t", "a=%d", "z", 2)
			local _, why = pcall(string.format, "a=%d", "z", 2)
			helpers.assert_eq(printed[1]:sub(25), "[INFO] [nil] 50% %d")
			helpers.assert_eq(printed[2]:sub(25), "[INFO] [t] a=%d  [!! log format failed: " .. why
				.. " \u{2014} 2 arg(s) not substituted]")
		end)
	end)
end)
