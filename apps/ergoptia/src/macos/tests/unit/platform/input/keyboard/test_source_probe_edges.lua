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

local Fixture = require("tests.support.layouts.source_probe_fixture")
local ID, receipt_for, scoped = Fixture.ID, Fixture.receipt_for, Fixture.scoped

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
				helpers.assert_contains(failure, knobs.layouts_raises and "no layouts" or "hs.keycodes.layouts returned no list")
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
			local ok, failure = pcall(probe.request, { source_id = ID, codes = { 1 } }, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "requires a result callback")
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

helpers.describe("keyboard source proof: sparse lists and late signals", function()
	helpers.it("refuses a request that is no table or hides a key behind a hole", function()
		for index, request in ipairs({ 5, true, { source_id = "\0lead", codes = { 1 } },
			{ source_id = ID, codes = { 1, nil, 2 } }, { source_id = ID, codes = { 1, nil, 2, [1.5] = 3 } },
			{ source_id = ID, codes = { 1, nil, 2, [0] = 3 } }, { source_id = ID, codes = { 1, nil, 2, x = 3 } } }) do
			scoped({}, function(_, world)
				if type(request) == "table" then world.source = request.source_id end
				world.request(request)
				helpers.assert_eq(world.results[1].reason, "invalid_request", "case " .. index)
				helpers.assert_eq(world.spawns, 0, "case " .. index)
			end)
		end
	end)

	helpers.it("refuses a decoded level list with a hole or a flag that is no boolean", function()
		local request = { source_id = ID, codes = { 3, 4, 5 } }
		local full = receipt_for(request.codes).levels
		for index, levels in ipairs({ { full[1], nil, full[3] }, { full[1], nil, full[3], [0] = full[2] },
			{ full[1], full[2], [7] = { text = "a", dead = false, direct = true } },
			{ full[1], nil, full[3], [1.5] = full[2] }, { full[1], nil, full[3], x = full[2] },
			{ full[1], full[2], { code = 5, text = "a", dead = "no", direct = false } },
			{ full[1], full[2], { code = 5, text = "", dead = false, direct = 1 } } }) do
			local decoded = receipt_for(request.codes)
			decoded.levels = levels
			helpers.assert_eq(answered(request, "{}", { decoded = decoded }).reason, "invalid_receipt", "case " .. index)
		end
	end)

	helpers.it("does not terminate a task that settled without saying so", function()
		scoped({}, function(_, world)
			local operation = world.request()
			world.settle_silently()
			helpers.assert_eq(operation.cancel(), true)
			helpers.assert_eq(world.stops, 0)
		end)
	end)

	helpers.it("keeps a task whose observer fires before it settled", function()
		scoped({}, function(_, world)
			local operation = world.request()
			world.observers_fire()
			helpers.assert_eq(operation.cancel(), false)
			helpers.assert_eq(world.stops, 1)
		end)
	end)

	helpers.it("logs a refused termination and keeps the task", function()
		scoped({ stop_refused = true }, function(_, world)
			helpers.assert_eq(world.request().cancel(), false)
			helpers.assert_eq(world.errors, 1)
		end)
	end)

	helpers.it("arms no deadline once the task observer was refused", function()
		scoped({ observe_raises = true, stops_at_once = true }, function(_, world)
			world.request()
			helpers.assert_nil(world.delay)
		end)
	end)

	helpers.it("delivers an early answer from a task that already settled", function()
		scoped({ settled_on_observe = true }, function(_, world)
			local spawn = package.loaded["core.process.adapters.shell_runner"].spawn
			package.loaded["core.process.adapters.shell_runner"].spawn = function(executable, args, completion)
				local task = spawn(executable, args, completion)
				completion(0, Json.encode(receipt_for({ 41 })))
				return task
			end
			helpers.assert_eq(world.request().is_settled(), true)
			helpers.assert_eq(world.results[1].receipt.levels[1].code, 41)
		end)
	end)
end)

helpers.describe("keyboard source proof: one outcome", function()
	local answer = Json.encode(receipt_for({ 41 }))

	helpers.it("ends with the launch when the task does not start", function()
		for _, knobs in ipairs({ { start_refused = true, stops_at_once = true }, { start_raises = true, stops_at_once = true } }) do
			scoped(knobs, function(_, world)
				helpers.assert_eq(world.request().is_settled(), true)
				helpers.assert_eq(world.results, { { reason = "launch_failed" } })
			end)
		end
	end)

	helpers.it("waits for an answered task to end by itself", function()
		scoped({}, function(_, world)
			world.request()
			world.complete(answer)
			helpers.assert_eq({ world.stops, #world.results }, { 0, 0 })
			world.task_settles()
			helpers.assert_eq(world.results[1].receipt.levels[1].code, 41)
			helpers.assert_eq(world.stops, 0)
		end)
	end)

	helpers.it("keeps the first receipt of a task that answers twice", function()
		scoped({}, function(_, world)
			world.request()
			local second = receipt_for({ 41 })
			second.keyboard_type = 41
			world.complete(answer)
			world.complete(Json.encode(second))
			world.task_settles()
			helpers.assert_eq({ #world.results, world.results[1].receipt.keyboard_type }, { 1, 40 })
		end)
	end)

	helpers.it("logs how each proof ended, and a deadline it could not cancel", function()
		scoped({}, function(_, world)
			world.request()
			world.finish(answer)
			helpers.assert_eq({ world.logged, world.errors }, { { start = 1, success = 1 }, 0 })
		end)
		scoped({ stops_at_once = true }, function(_, world)
			world.request().cancel()
			helpers.assert_eq({ world.logged, world.errors }, { { start = 1, warn = 1 }, 0 })
		end)
		scoped({ cancel_refused = true }, function(_, world)
			world.request()
			world.finish(answer)
			helpers.assert_eq(world.errors, 2, "the deadline stayed armed at the answer and at the end of the task")
		end)
	end)
end)
