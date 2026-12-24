--- tests/unit/platform/input/keyboard/test_source_probe_edges.lua

--- ==============================================================================
--- MODULE: Keyboard Source Proof, Bounds And Refusals
--- DESCRIPTION:
--- The exact bounds of a request and of a native receipt, the reason each
--- refused or raising collaborator ends with, and the order in which a proof
--- delivers its result and its settlement, for
--- layouts/adapters/keyboard_source_probe.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local NAME = "layouts.adapters.keyboard_source_probe"
local SCOPE = { NAME, "core.process.adapters.shell_runner", "core.events.timer_scheduler",
	"core.fs.adapters.json_codec", "keyboard.adapters.karabiner.lease_helper", "core.logger.engine.logger" }
local ID = "com.example.layout"

--- A receipt answering the given codes.
--- @param codes table
--- @param keyboard_type any
--- @return table
local function receipt_for(codes, keyboard_type)
	local levels = {}
	for index, code in ipairs(codes) do levels[index] = { code = code, text = "a", dead = false, direct = true } end
	return { version = 1, source_id = ID, keyboard_type = keyboard_type or 40, levels = levels }
end

--- Calls every observer registered so far.
--- @param list table
local function notify(list)
	for _, observer in ipairs({ (table.unpack or unpack)(list) }) do observer() end
end

--- Builds the task double and the controls that complete and settle it.
--- @param world table
--- @return table task
local function task_double(world)
	local knobs, observers, settled = world.knobs, {}, false
	function world.complete(stdout, code) world.completion(code or 0, stdout) end
	function world.task_settles()
		settled = true
		notify(observers)
	end
	function world.finish(stdout, code)
		settled = true
		world.complete(stdout, code)
		notify(observers)
	end
	return {
		isSettled = function()
			if knobs.settled_raises then error("state unknown") end
			return settled
		end,
		onSettled = function(observer)
			if knobs.observe_raises then error("no observer") end
			observers[#observers + 1] = observer
			if knobs.settled_on_observe then settled = true end
			if settled then observer() end
			return true
		end,
		start = function()
			world.starts = world.starts + 1
			return true
		end,
		terminate = function()
			world.stops = world.stops + 1
			if knobs.stops_at_once then
				settled = true
				return true, "settled"
			end
			return true, "pending"
		end,
	}
end

--- Builds the deadline scheduler double and its autonomous settlement.
--- @param world table
--- @return table scheduler
local function timer_double(world)
	local knobs, observers = world.knobs, {}
	world.timer = { timer = {} }
	function world.deadline_settles()
		world.timer.timer = nil
		notify(observers)
	end
	return {
		after = function(delay, callback)
			world.delay, world.expire = delay, callback
			if knobs.after_raises then error("no timer") end
			if knobs.after_nothing then return nil, true end
			return world.timer, true
		end,
		onSettled = function(_, observer)
			if knobs.timer_observe_raises then error("no observer") end
			observers[#observers + 1] = observer
			return true
		end,
		cancel = function(handle)
			world.order[#world.order + 1] = "timer cancelled"
			if knobs.cancel_refused then return false end
			handle.timer = nil
			notify(observers)
			return true
		end,
	}
end

--- Installs every collaborator double for one probe instance.
--- @param world table
local function install_doubles(world)
	local knobs = world.knobs
	local task = task_double(world)
	local logger = helpers.make_logger_stub()
	logger.error = function() world.errors = world.errors + 1 end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.fs.adapters.json_codec"] = { decode = function(text)
		if knobs.decode_raises then error("decoder broke") end
		return Json.decode(text)
	end }
	package.loaded["keyboard.adapters.karabiner.lease_helper"] = { resolve = function()
		if knobs.resolve_raises then error("no bundle") end
		return knobs.executable == nil and "/signed/launcher" or knobs.executable, nil, {}
	end }
	package.loaded["core.process.adapters.shell_runner"] = { spawn = function(_, args, completion)
		world.spawns, world.args, world.completion = world.spawns + 1, args, completion
		if knobs.spawn_raises then error("spawn refused") end
		if knobs.spawn_nothing then return false end
		return task
	end }
	package.loaded["core.events.timer_scheduler"] = timer_double(world)
end

--- Builds the probe over doubles whose behaviour the knobs select, then runs.
--- @param knobs table Fields read by the doubles at call time.
--- @param body function Receives the probe and the recording world.
local function scoped(knobs, body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { knobs = knobs, results = {}, errors = 0, spawns = 0, starts = 0, stops = 0, order = {},
			source = ID }
		install_doubles(world)
		local probe = helpers.load_with_stubs(NAME, { keycodes = {
			currentSourceID = function() return world.source end,
			layouts = function(identities)
				if knobs.layouts_raises then error("no layouts") end
				if identities then return knobs.ids end
				return knobs.names
			end,
		} })
		function world.request(request)
			return probe.request(request or { source_id = ID, codes = { 41 } }, function(receipt, reason)
				world.results[#world.results + 1] = { receipt = receipt, reason = reason }
				world.order[#world.order + 1] = "result"
			end)
		end
		body(probe, world)
	end)
end

--- Runs one request to its native answer and returns the single result.
--- @param request table
--- @param stdout string
--- @param knobs table|nil
--- @return table result
local function answered(request, stdout, knobs)
	local result
	scoped(knobs or {}, function(_, world)
		world.request(request)
		if world.completion then world.finish(stdout) end
		helpers.assert_eq(#world.results, 1)
		result = world.results[1]
	end)
	return result
end





-- ======================================
-- ======================================
-- ======= 1/ Sources And Layouts =======
-- ======================================
-- ======================================

helpers.describe("keyboard source proof: the selected source and the enabled list", function()
	helpers.it("accepts a selected source identity up to its byte limit and no other value", function()
		local longest = string.rep("a", 1024)
		for _, case in ipairs({ { "x", "x" }, { longest, longest }, { longest .. "a" }, { "" }, { "a\0b" }, { 7 } }) do
			scoped({}, function(probe, world)
				world.source = case[1]
				helpers.assert_eq(probe.current_source_id(), case[2])
				helpers.assert_eq(world.errors, case[2] and 0 or 1)
			end)
		end
	end)

	helpers.it("lists the enabled layouts by name and by identity, or says why not", function()
		local names, ids = { "French" }, { "com.example.french" }
		scoped({ names = names, ids = ids }, function(probe)
			local list, failure = probe.enabled_layouts()
			helpers.assert_eq(list, { names = names, ids = ids })
			helpers.assert_nil(failure)
		end)
		for _, knobs in ipairs({ { ids = ids }, { names = names }, { layouts_raises = true } }) do
			scoped(knobs, function(probe)
				local list, failure = probe.enabled_layouts()
				helpers.assert_nil(list)
				helpers.assert_type(failure, "string")
				if knobs.layouts_raises then helpers.assert_contains(failure, "no layouts") end
			end)
		end
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Requests =======
-- ===========================
-- ===========================

helpers.describe("keyboard source proof: request bounds", function()
	helpers.it("accepts every native code from 0 to 127 in request order", function()
		local codes, args = {}, { "--keyboard-source-probe", ID }
		for index = 1, 128 do
			codes[index] = 128 - index
			args[#args + 1] = tostring(128 - index)
		end
		scoped({}, function(_, world)
			world.request({ source_id = ID, codes = codes, identity = "this_process" })
			helpers.assert_eq(world.args, args)
			helpers.assert_eq(world.delay, 10)
			world.finish(Json.encode(receipt_for(codes)))
			helpers.assert_eq(#world.results[1].receipt.levels, 128)
		end)
	end)

	helpers.it("bounds the source identity and refuses each malformed field", function()
		local longest = string.rep("s", 1024)
		scoped({}, function(_, world)
			world.source = longest
			world.request({ source_id = longest, codes = { 0 } })
			helpers.assert_eq(world.spawns, 1)
		end)
		for index, request in ipairs({
			"text", { codes = { 1 } }, { source_id = 5, codes = { 1 } }, { source_id = "", codes = { 1 } },
			{ source_id = longest .. "s", codes = { 1 } }, { source_id = "a\0", codes = { 1 } },
			{ source_id = ID, codes = 1 }, { source_id = ID, codes = { "1" } }, { source_id = ID, codes = { x = 1 } },
			{ source_id = ID, codes = { [0] = 2, 1 } }, { source_id = ID, codes = { 1, [1.5] = 2 } },
		}) do
			scoped({}, function(_, world)
				world.source = type(request) == "table" and request.source_id or ID
				local operation = world.request(request)
				helpers.assert_eq(operation.is_settled(), true, "case " .. index)
				helpers.assert_eq(world.results[1].reason, "invalid_request", "case " .. index)
				helpers.assert_eq(world.spawns, 0)
			end)
		end
	end)

	helpers.it("requires a result callback", function()
		scoped({}, function(probe)
			local ok = pcall(probe.request, { source_id = ID, codes = { 1 } }, nil)
			helpers.assert_eq(ok, false)
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 3/ Receipts =======
-- ===========================
-- ===========================

helpers.describe("keyboard source proof: receipt bounds", function()
	local request = { source_id = ID, codes = { 3, 4 } }

	helpers.it("accepts a keyboard type from 0 to the unsigned 32-bit maximum", function()
		for _, case in ipairs({ { 0, true }, { 4294967295, true }, { 4294967296, false }, { 1.5, false },
			{ "40", false } }) do
			local result = answered(request, Json.encode(receipt_for(request.codes, case[1])))
			helpers.assert_eq(result.receipt ~= nil, case[2], tostring(case[1]))
		end
	end)

	helpers.it("accepts a receipt of exactly the process output limit and no longer", function()
		local body = Json.encode(receipt_for(request.codes))
		local full = body .. string.rep(" ", 65536 - #body)
		helpers.assert_not_nil(answered(request, full).receipt)
		helpers.assert_eq(answered(request, full .. " ").reason, "invalid_receipt")
	end)

	helpers.it("rejects a level list that does not answer each code, in order, with text", function()
		local corruptions = {
			function(r) r.levels[2] = nil end,
			function(r) r.levels = receipt_for({ 4, 3 }).levels end,
			function(r) r.levels = "none" end,
			function(r) r.levels[2].text = 4 end,
			function(r) r.levels[2].extra = true end,
			function(r) r.levels[2] = "a" end,
		}
		for index, corrupt in ipairs(corruptions) do
			local receipt = receipt_for(request.codes)
			corrupt(receipt)
			helpers.assert_eq(answered(request, Json.encode(receipt)).reason, "invalid_receipt", "case " .. index)
		end
	end)

	helpers.it("treats a missing output and a raising decoder as an invalid receipt", function()
		helpers.assert_eq(answered(request, nil).reason, "invalid_receipt")
		local result = answered(request, Json.encode(receipt_for(request.codes)), { decode_raises = true })
		helpers.assert_eq(result.reason, "invalid_receipt")
	end)
end)





-- ============================
-- ============================
-- ======= 4/ Refusals ========
-- ============================
-- ============================

helpers.describe("keyboard source proof: refused acquisitions", function()
	helpers.it("ends with the reason of the step that refused, and never starts the task", function()
		local cases = {
			{ { resolve_raises = true }, "helper_unavailable" },
			{ { executable = "" }, "helper_unavailable" },
			{ { executable = 12 }, "helper_unavailable" },
			{ { spawn_raises = true }, "construction_failed" },
			{ { spawn_nothing = true }, "construction_failed" },
			{ { observe_raises = true, stops_at_once = true }, "task_observer_failed" },
			{ { settled_on_observe = true }, "construction_failed" },
			{ { after_raises = true, stops_at_once = true }, "deadline_failed" },
			{ { after_nothing = true, stops_at_once = true }, "deadline_failed" },
			{ { timer_observe_raises = true, stops_at_once = true }, "timer_observer_failed" },
		}
		for index, case in ipairs(cases) do
			scoped(case[1], function(_, world)
				local operation = world.request()
				helpers.assert_eq(operation.is_settled(), true, "case " .. index)
				helpers.assert_eq(#world.results, 1, "case " .. index)
				helpers.assert_eq(world.results[1].reason, case[2], "case " .. index)
				helpers.assert_eq(world.starts, 0, "case " .. index)
			end)
		end
	end)

	helpers.it("refuses an answer delivered before the task could start", function()
		scoped({}, function(_, world)
			local spawn = package.loaded["core.process.adapters.shell_runner"].spawn
			package.loaded["core.process.adapters.shell_runner"].spawn = function(executable, args, completion)
				local task = spawn(executable, args, completion)
				completion(0, Json.encode(receipt_for({ 41 })))
				return task
			end
			world.request()
			world.task_settles()
			helpers.assert_eq(world.results, { { reason = "completion_during_construction" } })
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 5/ Settlement ==========
-- ================================
-- ================================

helpers.describe("keyboard source proof: settlement", function()
	helpers.it("releases the deadline, delivers the result, then notifies observers once", function()
		scoped({}, function(_, world)
			local operation = world.request()
			helpers.assert_eq(operation.on_settled("x"), false)
			helpers.assert_eq(operation.on_settled(function() world.order[#world.order + 1] = "observer" end), true)
			world.finish(Json.encode(receipt_for({ 41 })))
			helpers.assert_eq(world.order, { "timer cancelled", "result", "observer" })
			helpers.assert_eq(world.stops, 0, "a natural completion terminates nothing")
			helpers.assert_eq(operation.on_settled(function() world.order[#world.order + 1] = "late" end), true)
			world.expire()
			world.complete(Json.encode(receipt_for({ 41 })))
			world.task_settles()
			helpers.assert_eq(world.order, { "timer cancelled", "result", "observer", "late" })
			helpers.assert_eq(operation.cancel(), true)
			helpers.assert_eq(world.errors, 0)
		end)
	end)

	helpers.it("logs a raising observer and still runs the next", function()
		scoped({}, function(_, world)
			local operation, seen = world.request(), 0
			operation.on_settled(function() error("observer") end)
			operation.on_settled(function() seen = seen + 1 end)
			world.finish(Json.encode(receipt_for({ 41 })))
			helpers.assert_eq({ seen, world.errors }, { 1, 1 })
		end)
	end)

	helpers.it("does not terminate a task that already settled, and keeps the first reason", function()
		scoped({}, function(_, world)
			local operation = world.request()
			world.task_settles()
			helpers.assert_eq(operation.cancel(), true)
			helpers.assert_eq(world.stops, 0)
		end)
		scoped({}, function(_, world)
			local operation = world.request()
			world.expire()
			helpers.assert_eq(operation.cancel(), false)
			world.task_settles()
			helpers.assert_eq(world.results, { { reason = "timeout" } })
		end)
	end)

	helpers.it("keeps a task whose state cannot be read, and asks it to terminate", function()
		scoped({ settled_raises = true }, function(_, world)
			local operation = world.request()
			helpers.assert_eq(operation.cancel(), false)
			helpers.assert_eq(world.stops, 1)
			helpers.assert_eq(#world.results, 0)
			helpers.assert_eq(world.errors, 0, "an accepted termination is not a refusal")
		end)
	end)

	helpers.it("rechecks the source before delivering a success held for the deadline", function()
		scoped({ cancel_refused = true }, function(_, world)
			local operation = world.request()
			world.finish(Json.encode(receipt_for({ 41 })))
			helpers.assert_eq(operation.is_settled(), false)
			world.source = "com.example.other"
			world.deadline_settles()
			helpers.assert_eq(world.results, { { reason = "source_changed" } })
		end)
	end)
end)
