--- tests/unit/apps/test_desktop_opener_mutation.lua

--- ==============================================================================
--- MODULE: Desktop Opener Boundary Tests (Linux)
--- DESCRIPTION:
--- Pins apps/adapters/desktop_opener.lua (refusal texts, admitted values,
--- delivered results, default native ports) with exact native call logs. The
--- detached worker is in test_desktop_opener_worker_mutation.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

local OPENER = "apps.adapters.desktop_opener"





-- ===================================
-- ===================================
-- ======= 1/ Adapter fixtures =======
-- ===================================
-- ===================================

--- A controllable helper operation.
local function operation()
	local op = { settled = false, listeners = {}, cancels = {} }
	function op.cancel(...) op.cancels[#op.cancels + 1] = { ... } end
	function op.is_settled() return op.settled end
	function op.on_settled(_, listener) op.listeners[#op.listeners + 1] = listener; return true end
	function op.ack()
		op.settled = true
		for _, listener in ipairs(op.listeners) do listener() end
	end
	return op
end

--- A fresh adapter over fake ports.
local function opener(overrides)
	local state = { ops = {} }
	local module = helpers.fresh_module(OPENER)
	local deps = {
		exepath = function() return "/lua" end,
		worker = function() return "/worker.lua" end,
		timeout = function() return 500 end,
		update_time = function() end,
		start = function(executable, argv, settings, complete)
			local op = operation()
			op.executable, op.argv, op.settings, op.complete = executable, argv, settings, complete
			state.ops[#state.ops + 1] = op
			return op
		end,
	}
	for key, value in pairs(overrides or {}) do deps[key] = value end
	module._set_deps_for_test(deps)
	return module, state
end

local function refusal(overrides, target, done, authorized)
	local module, state = opener(overrides)
	local request, reason = module.open(target or "/t", done or function() end, authorized)
	helpers.assert_nil(request)
	helpers.assert_eq(#state.ops, 0)
	helpers.assert_eq(module.shutdown(), true)
	return reason
end





-- ============================
-- ============================
-- ======= 2/ Admission =======
-- ============================
-- ============================

helpers.describe("desktop opener: admission", function()
	helpers.it("states why a target or a port is refused", function()
		local module = opener()
		for _, target in ipairs({ 3, "", "a\0b" }) do
			helpers.assert_eq({ module.open(target, function() end) }, { nil, "a literal desktop target is required" })
		end
		local ports = "desktop completion and authority ports are required"
		helpers.assert_eq({ module.open("/t", nil) }, { nil, ports })
		helpers.assert_eq({ module.open("/t", function() end, "yes") }, { nil, ports })
		module.shutdown()
		helpers.assert_eq({ module.open("/t", function() end) }, { nil, "desktop launch admission is closed" })
	end)

	helpers.it("refuses helper paths that are not absolute native paths", function()
		for _, overrides in ipairs({
			{ exepath = function() return "lua" end }, { exepath = function() return "/l\0a" end },
			{ exepath = function() return 4 end }, { exepath = function() return nil end },
			{ worker = function() return "w.lua" end }, { worker = function() return nil end },
		}) do
			helpers.assert_contains(refusal(overrides), "desktop helper paths must be absolute native paths")
		end
	end)

	helpers.it("admits only a positive whole deadline", function()
		for _, value in ipairs({ 0, -1, 1.5, math.huge }) do
			helpers.assert_contains(refusal({ timeout = function() return value end }),
				"desktop confirmation needs its canonical deadline within the timer ceiling")
		end
		local module, state = opener({ timeout = function() return 1 end })
		assert(module.open("/t", function() end))
		helpers.assert_eq(state.ops[1].argv, { "/worker.lua", "/t", "1" })
	end)

	helpers.it("refuses a clock that cannot be refreshed and a helper that was not acquired", function()
		helpers.assert_contains(refusal({ update_time = function() return false end }),
			"desktop helper clock refresh refused")
		helpers.assert_contains(refusal({ start = function() return nil end }),
			"desktop helper refused before acquisition")
	end)

	helpers.it("stops preparing as soon as the page authority is withdrawn", function()
		local order = { "exepath", "worker", "timeout", "update_time" }
		for admitted = 0, 4 do
			local called, answers = {}, 0
			local overrides = {}
			local values = { exepath = "/lua", worker = "/w", timeout = 5 }
			for _, name in ipairs(order) do
				overrides[name] = function() called[#called + 1] = name; return values[name] end
			end
			local module, state = opener(overrides)
			local request = module.open("/t", function() end, function()
				answers = answers + 1
				return answers <= admitted
			end)
			helpers.assert_not_nil(request)
			local expected = {}
			for index = 1, math.min(admitted, 4) do expected[index] = order[index] end
			helpers.assert_eq(called, expected, "admitted " .. admitted)
			helpers.assert_eq(#state.ops, 0)
			helpers.assert_eq(module.shutdown(), true)
		end
	end)

	helpers.it("admits only an authority that answers exactly true, even one that raises", function()
		for _, answer in ipairs({ function() return 1 end, function() error("page gone") end,
			function() return nil end }) do
			local module, state = opener()
			local request = module.open("/t", function() end, answer)
			helpers.assert_eq(request.is_settled(), true)
			helpers.assert_eq(#state.ops, 0)
		end
	end)

	helpers.it("admits nothing when the authority itself shuts the adapter down", function()
		local module, state = opener()
		local request = module.open("/t", function() end, function() module.shutdown(); return true end)
		helpers.assert_eq(request.is_settled(), true)
		helpers.assert_eq(#state.ops, 0)
	end)
end)





-- ===========================
-- ===========================
-- ======= 3/ Delivery =======
-- ===========================
-- ===========================

local function delivery_result_cases()
	helpers.it("hands the helper its owner, deadline and live authority", function()
		local module, state = opener()
		local request = assert(module.open("/t", function() end))
		local settings = state.ops[1].settings
		helpers.assert_eq(state.ops[1].executable, "/lua")
		helpers.assert_eq(settings.owner:match("^desktop_confirmation:table: ") ~= nil, true)
		helpers.assert_eq(settings.timeout_ms, 500)
		helpers.assert_eq(settings.authorized(), true)
		request.cancel()
		helpers.assert_eq(settings.authorized(), false)
		helpers.assert_true(state.ops[1].cancels[1][1] == state.ops[1], "the exact operation is cancelled")
		state.ops[1].ack()
	end)

	helpers.it("delivers the helper's exit as ok, code and error", function()
		for _, case in ipairs({
			{ { ok = true, exit_code = 0 }, { ok = true, code = 0 } },
			{ { ok = false, exit_code = 3, error = "boom" }, { ok = false, code = 3, error = "boom" } },
			{ { ok = "yes", exit_code = 1 }, { ok = false, code = 1 } },
		}) do
			local module, state = opener()
			local results = {}
			local request = assert(module.open("/t", function(result) results[#results + 1] = result end))
			state.ops[1].complete(case[1])
			helpers.assert_eq(results, {}, "no delivery before the helper retired")
			state.ops[1].ack()
			helpers.assert_eq(results, { case[2] })
			helpers.assert_eq(state.ops[1].settings.authorized(), false, "authority ends with delivery")
			helpers.assert_eq(request.is_settled(), true)
			helpers.assert_eq(request.cancel(), true)
			helpers.assert_eq(state.ops[1].cancels, {}, "a retired helper is never cancelled")
			helpers.assert_eq(module.shutdown(), true)
		end
	end)

	helpers.it("delivers nothing when the page is gone at retirement", function()
		local module, state = opener()
		local alive, results = true, 0
		assert(module.open("/t", function() results = results + 1 end, function() return alive end))
		state.ops[1].complete({ ok = true, exit_code = 0 })
		alive = false
		state.ops[1].ack()
		helpers.assert_eq(results, 0)
	end)

	helpers.it("runs every settlement listener after a raising completion or listener", function()
		local module, state = opener()
		local order = {}
		local request = assert(module.open("/t", function() order[#order + 1] = "done"; error("done failed") end))
		helpers.assert_eq(request.on_settled("no"), false)
		helpers.assert_eq(request.on_settled(function() order[#order + 1] = "a"; error("a failed") end), true)
		helpers.assert_eq(request.on_settled(function() order[#order + 1] = "b" end), true)
		state.ops[1].complete({ ok = true, exit_code = 0 })
		state.ops[1].ack()
		helpers.assert_eq(order, { "done", "a", "b" })
		helpers.assert_eq(request.on_settled(function() order[#order + 1] = "late"; error("late failed") end), true)
		helpers.assert_eq(order, { "done", "a", "b", "late" })
		helpers.assert_eq(request.on_settled(nil), false)
	end)
end

local function helper_ownership_cases()
	helpers.it("retires only on an exact true from the helper, asked once at a time", function()
		local answer, asked, request = function() return 1 end, 0, nil
		local module = opener({ start = function()
			local op = operation()
			op.is_settled = function() asked = asked + 1; return answer() end
			return op
		end })
		request = assert(module.open("/t", function() end))
		helpers.assert_eq(request.is_settled(), false)
		answer = function() error("receipt unavailable") end
		helpers.assert_eq(request.is_settled(), false)
		answer = function()
			helpers.assert_eq(request.is_settled(), false, "reentrant query")
			return true
		end
		asked = 0
		helpers.assert_eq(request.is_settled(), true)
		helpers.assert_eq(asked, 1)
		helpers.assert_eq(request.is_settled(), true)
		helpers.assert_eq(asked, 1, "a settled record is not asked again")
		helpers.assert_eq(request.cancel(), true)
	end)

	helpers.it("keeps the debt of a helper whose observer raises", function()
		local module = opener({ start = function()
			local op = operation()
			op.settled = true
			op.on_settled = function() error("observer failed") end
			return op
		end })
		local request = assert(module.open("/t", function() end))
		helpers.assert_eq(request.is_settled(), false)
		helpers.assert_eq(module.shutdown(), false)
	end)

	helpers.it("survives a cancel port that raises", function()
		local module = opener({ start = function()
			local op = operation()
			op.cancel = function() error("cancel refused") end
			return op
		end })
		request = assert(module.open("/t", function() end))
		helpers.assert_eq(request.cancel(), false)
	end)

	helpers.it("acknowledges a shutdown only from the outermost call", function()
		local module
		local inner
		module = opener({ start = function()
			local op = operation()
			op.cancel = function()
				inner = module.shutdown()
				op.settled = true
			end
			return op
		end })
		assert(module.open("/t", function() end))
		helpers.assert_eq(module.shutdown(), true)
		helpers.assert_eq(inner, false)
		helpers.assert_eq(module.shutdown(), true)
	end)

	helpers.it("refuses new ports while a confirmation is still owed", function()
		local module, state = opener()
		assert(module.open("/t", function() end))
		local ok, err = pcall(module._set_deps_for_test, {})
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "desktop launch confirmations still own cleanup debt")
		state.ops[1].ack()
		module._set_deps_for_test(nil)
	end)
end

helpers.describe("desktop opener: delivery", function()
	delivery_result_cases()
	helper_ownership_cases()
end)





-- ================================
-- ================================
-- ======= 4/ Default ports =======
-- ================================
-- ================================

helpers.describe("desktop opener: default native ports", function()
	helpers.it("uses the daemon's interpreter, its worker, the shared deadline and the owned process", function()
		local names = { "luv", "core.fs.engine.paths", "core.timing.engine.timings",
			"core.process.adapters.owned_process" }
		local previous, started, refreshed, asked = {}, nil, 0, nil
		for _, name in ipairs(names) do previous[name] = package.loaded[name] end
		package.loaded.luv = { exepath = function() return "/the/luajit" end,
			update_time = function() refreshed = refreshed + 1 end }
		package.loaded["core.fs.engine.paths"] = { driver_root = function() return "/the/driver" end }
		package.loaded["core.timing.engine.timings"] = { ms = function(section, key)
			asked = { section, key }
			return 1234
		end }
		package.loaded["core.process.adapters.owned_process"] = { start = function(...)
			started = { ... }
			return operation()
		end }
		local ok, err = pcall(function()
			local module = helpers.fresh_module(OPENER)
			assert(module.open("/t", function() end))
			helpers.assert_eq(refreshed, 1)
			helpers.assert_eq(asked, { "ui", "desktop_open_timeout_ms" })
			helpers.assert_eq(started[1], "/the/luajit")
			helpers.assert_eq(started[2], { "/the/driver/apps/adapters/desktop_opener_worker.lua", "/t", "1234" })
			helpers.assert_eq(started[3].timeout_ms, 1234)
			helpers.assert_type(started[4], "function")
		end)
		for _, name in ipairs(names) do package.loaded[name] = previous[name] end
		if not ok then error(err, 0) end
	end)
end)
