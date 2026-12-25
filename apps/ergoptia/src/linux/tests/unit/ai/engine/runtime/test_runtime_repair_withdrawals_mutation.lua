--- tests/unit/ai/engine/runtime/test_runtime_repair_withdrawals_mutation.lua

--- ==============================================================================
--- MODULE: Runtime Repair Withdrawals
--- DESCRIPTION:
--- Withdraws one authority answer at a time and pins how far the repair got,
--- then pins who is still asked once an application or request has ended, and
--- what each observer of the writer may still acknowledge.
--- ==============================================================================

local helpers = require("tests.helpers")

local World = require("tests.support.ai.engine.runtime.repair_world")

local world = World.world
local TIMEOUT = World.TIMEOUT
local refused = World.refused

local CODES = {
	runtime_source_changed = "changed",
	runtime_service_unavailable = "service_gone",
	runtime_installed_descriptor_unavailable = "no_descriptor",
	runtime_seal_refused = "seal",
	runtime_writer_unacknowledged_partial = "partial",
}

--- Runs a repair to its end, answering every operation that stays open.
--- @param w table
--- @param action string
--- @return string outcome The verdict and how far the repair got.
local function run(w, action)
	w:start(action)
	if w:last("install") and not w:last("install").closed then
		w.installed = true
		w:last("install"):answer({ ok = true })
	end
	if w:last("network") and not w:last("network").closed then
		w:last("network"):answer({ ok = true, environment = {} })
	end
	if w:last("probe") and not w:last("probe").closed then w:ready() end
	local result = w.request.result
	-- Acquisitions in order: verification, network lookup, service, probe
	return ("%s %d%d%d%d %s"):format(result and (result.ok and "ok" or CODES[result.error] or result.error)
		or "pending", w:count("verify"), w:count("network"), w:count("service"), w:count("probe"),
		w.seen.publish and "write" or "-")
end

--- @param field string "current" or "runtime".
--- @param position integer Which answer of that authority is refused.
--- @return string outcome
local function withdrawn(field, position, action, options)
	options = options or {}
	local w = world(options)
	local asked = 0
	local function answer()
		asked = asked + 1
		return asked ~= position
	end
	if field == "current" then
		w.on_current = function() w.current_answer = answer() end
	else
		w.runtime.current = answer
	end
	return run(w, action)
end

local function sweep(field, action, options)
	local outcomes = {}
	for position = 1, 40 do
		local setup = {}
		for key, value in pairs(options or {}) do setup[key] = value end
		local outcome = withdrawn(field, position, action, setup)
		if outcome:sub(1, 3) == "ok " then break end
		outcomes[position] = outcome
	end
	return outcomes
end

--- One row per authority: how many consecutive positions stop the repair where.
local SWEEPS = {
	{ "source for an installed start", "current", "start", nil, {
			{ 8, "changed 0000 -" },
			{ 3, "changed 1000 -" },
			{ 2, "service_gone 1010 -" },
			{ 3, "changed 1010 -" },
			{ 2, "changed 1011 -" },
			{ 2, "service_gone 1011 -" },
			{ 1, "pending 1011 -" },
			{ 6, "changed 1011 -" },
	} },
	{ "installed runtime for a start", "runtime", "start", nil, {
			{ 1, "no_descriptor 0000 -" },
			{ 2, "changed 0000 -" },
			{ 1, "seal 1000 -" },
			{ 1, "changed 1000 -" },
			{ 1, "service_gone 1010 -" },
			{ 1, "changed 1010 -" },
			{ 1, "service_gone 1011 -" },
			{ 2, "changed 1011 -" },
			{ 3, "partial 1011 write" },
	} },
	{ "source across an installation", "current", "download", { installed = false, with_network = true }, {
			{ 11, "changed 0000 -" },
			{ 3, "changed 1000 -" },
			{ 5, "changed 1100 -" },
			{ 2, "service_gone 1110 -" },
			{ 3, "changed 1110 -" },
			{ 2, "changed 1111 -" },
			{ 2, "service_gone 1111 -" },
			{ 1, "pending 1111 -" },
			{ 6, "changed 1111 -" },
	} },
	{ "installed runtime after an installation", "runtime", "download", { installed = false, with_network = true }, {
			{ 1, "no_descriptor 0000 -" },
			{ 2, "changed 0000 -" },
			{ 1, "seal 1000 -" },
			{ 1, "changed 1000 -" },
			{ 1, "changed 1100 -" },
			{ 1, "service_gone 1110 -" },
			{ 1, "changed 1110 -" },
			{ 1, "service_gone 1111 -" },
			{ 2, "changed 1111 -" },
			{ 3, "partial 1111 write" },
	} },
}

helpers.describe("runtime repair withdrawals", function()
	for _, case in ipairs(SWEEPS) do
		local label, field, action, options, expected = (table.unpack or unpack)(case)
		helpers.it("stops where each refused answer of the " .. label .. " lands", function()
			local wanted = {}
			for _, row in ipairs(expected) do
				for _ = 1, row[1] do wanted[#wanted + 1] = row[2] end
			end
			helpers.assert_eq(sweep(field, action, options), wanted)
		end)
	end
end)





-- ================================
-- ================================
-- ======= 2/ Ended Owners ========
-- ================================
-- ================================

--- @return table w A running application whose service stays open when cancelled.
local function stopping()
	local w = world()
	w.hold.service = true
	w:running()
	return w
end

helpers.describe("runtime repair ended owners", function()
	helpers.it("asks no authority of an application being stopped", function()
		local w = stopping()
		local authorized = w.seen.service[3].authorized
		helpers.assert_eq(authorized(), true)
		helpers.assert_eq(w.controller:stop_app(), false)
		local asked = 0
		w.on_app_current = function() asked = asked + 1 end
		w.runtime.current = function() asked = asked + 1 return true end
		helpers.assert_eq(authorized(), false)
		helpers.assert_eq(asked, 0)
	end)

	helpers.it("asks no application proof once the runtime check stopped it", function()
		local w = world()
		local stop = false
		w.hold.service = true
		w.runtime.current = function()
			if stop then w.controller:stop_app() end
			return true
		end
		w:running()
		local authorized = w.seen.service[3].authorized
		local asked = 0
		w.on_app_current = function() asked = asked + 1 end
		stop = true
		helpers.assert_eq(authorized(), false)
		helpers.assert_eq(asked, 0)
	end)

	for label, spoil in pairs({
		["whose proof lapsed"] = function(w) w.app_source = false end,
		["whose service is no longer current"] = function(w) w:last("service").current_answer = false end,
		["whose service exited"] = function(w) w:last("service").exited = true end,
	}) do
		helpers.it("answers no response for an application " .. label, function()
			local w = world()
			w:running()
			local receipt = w.controller:capture_response()
			helpers.assert_eq(w.controller:response_current(receipt, World.ORIGIN), true)
			spoil(w)
			helpers.assert_eq(w.controller:response_current(receipt, World.ORIGIN), false)
		end)
	end
end)

helpers.describe("runtime repair ended requests", function()
	helpers.it("asks no source of a repair that ended", function()
		local w = world()
		w:running()
		local current = w.seen.probe[3]
		local asked = 0
		w.on_current = function() asked = asked + 1 end
		helpers.assert_eq(current(), false)
		helpers.assert_eq(asked, 0)
	end)

	helpers.it("asks no source for a cancelled, moved or expired repair", function()
		for label, spoil in pairs({
			cancelled = function(w) w.request:cancel() end,
			moved = function(w) w.snapshot.origin = "http://127.0.0.1:1" end,
			expired = function(w) w.now = TIMEOUT + 1 end,
		}) do
			local w = world()
			w.hold.probe = true
			w:start()
			local current = w.seen.probe[3]
			spoil(w)
			local asked = 0
			w.on_current = function() asked = asked + 1 end
			helpers.assert_eq(current(), false, label)
			helpers.assert_eq(asked, 0, label)
		end
	end)

	-- A refusal settled inside its own start was then reported as still cleaning up
	helpers.it("reports no pending cleanup once a refusal settled", function()
		local w = world({ answer = { status = "broken" } })
		w:start()
		helpers.assert_eq(w.request:is_settled(), true)
		helpers.assert_eq(w.request.cleanup_error, nil)
		helpers.assert_eq(w.request:retry_cleanup(), true)
		helpers.assert_eq(w.request:cancel(), true)
		helpers.assert_eq(w.request.cleanup_error, nil)
	end)

	helpers.it("records an observer that raises on a busy owner, and only then", function()
		local w = world()
		w:start()
		local busy = w.controller:start(w.snapshot, "start", true)
		helpers.assert_eq(busy:on_result(function() end), true)
		helpers.assert_eq(busy.observer_error, nil)
		busy:on_result(function() error("x") end)
		helpers.assert_eq(busy.observer_error, "runtime_observer_refused")
	end)

	helpers.it("releases the proof of a stopped application with its response receipt", function()
		local proofs = setmetatable({}, { __mode = "v" })
		local w = world()
		proofs[1] = {}
		w.capture_answer = proofs[1]
		w:running()
		do local _ = w.controller:capture_response() end
		helpers.assert_eq(w.controller:stop_app(), true)
		w.request, w.ops, w.seen, w.capture_answer, w.accept = nil, {}, {}, nil, nil
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_eq(proofs[1], nil)
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ The Writer ========
-- ==============================
-- ==============================

--- @param publish function publish(w, accept) -> written.
--- @return table w A repair taken to its writer.
local function writing(publish)
	local w = world()
	w.restored = true
	w.publish = function(accept) return publish(w, accept) end
	w:start()
	w:ready()
	return w
end

helpers.describe("runtime repair writer acknowledgement", function()
	local refusals = {
		{ "a writer that never acknowledges", function() return true end },
		{ "a writer that fails after acknowledging", function(w, accept) accept(w.proof) return false end },
		{ "a repair cancelled after the acknowledgement", function(w, accept)
			accept(w.proof)
			w.request:cancel()
			return true
		end },
		{ "a budget that lapsed after the acknowledgement", function(w, accept)
			accept(w.proof)
			w.now = TIMEOUT + 1
			return true
		end },
	}
	for _, row in ipairs(refusals) do
		helpers.it("compensates " .. row[1], function()
			local w = writing(row[2])
			helpers.assert_eq(w.compensations, 1)
			helpers.assert_eq(w.request.result.ok, false)
			helpers.assert_eq(w.controller:app_status(), "absent")
		end)
	end

	helpers.it("accepts one acknowledgement, and none from inside the capture", function()
		local answers, captures = {}, 0
		local w = writing(function(w, accept)
			w.on_capture = function()
				captures = captures + 1
				if captures == 1 then answers.inner = accept(w.proof) end
			end
			answers.first = accept(w.proof)
			answers.second = accept(w.proof)
			return true
		end)
		helpers.assert_eq(answers, { inner = false, first = true, second = false })
		helpers.assert_eq(captures, 1)
		helpers.assert_eq(w.request.result.ok, true)
	end)

	local lapses = {
		{ "a cancelled repair", function(w) w.request:cancel() end },
		{ "an expired budget", function(w) w.now = TIMEOUT + 1 end },
	}
	for _, row in ipairs(lapses) do
		helpers.it("captures no proof for " .. row[1], function()
			local answer, captures = nil, 0
			writing(function(w, accept)
				row[2](w)
				w.on_capture = function() captures = captures + 1 end
				answer = accept(w.proof)
				return true
			end)
			helpers.assert_eq(answer, false)
			helpers.assert_eq(captures, 0)
		end)
		helpers.it("refuses a proof captured during " .. row[1], function()
			local answer
			writing(function(w, accept)
				w.on_capture = function() row[2](w) end
				answer = accept(w.proof)
				return true
			end)
			helpers.assert_eq(answer, false)
		end)
	end

	for _, value in ipairs({ { false, "false" }, { nil, "absent" } }) do
		helpers.it("refuses an application proof that is " .. value[2], function()
			local answer
			writing(function(w, accept)
				w.capture_answer = value[1]
				answer = accept(value[1])
				return true
			end)
			helpers.assert_eq(answer, false)
		end)
	end
end)





-- =================================
-- =================================
-- ======= 4/ Between Stages =======
-- =================================
-- =================================

--- @return table w A repair whose master timer stays open when cancelled.
local function held_budget()
	local w = world()
	w.hold.master = true
	w:start()
	return w
end

helpers.describe("runtime repair between stages", function()
	helpers.it("refuses at once a service that exits as its readiness is read", function()
		local w = held_budget()
		-- The fifth question of this turn is the one asked with the readiness answer
		local asked = 0
		w.on_current = function()
			asked = asked + 1
			if asked == 5 then w:last("service").exited = true end
		end
		w:ready()
		helpers.assert_eq(w.request.result and w.request.result.error, "runtime_source_changed")
		helpers.assert_eq(w.seen.publish, nil)
	end)

	helpers.it("calls no writer for a service that exits as the budget retires", function()
		local w = world({ shape = { master = function(timer)
			local cancel = timer.cancel
			function timer:cancel()
				timer.on_cancel_hook()
				return cancel(self)
			end
			return timer
		end } })
		w:start()
		w:last("master").on_cancel_hook = function() w:last("service").exited = true end
		w:ready()
		refused(w, "runtime_source_changed")
		helpers.assert_eq(w.seen.publish, nil)
	end)

	helpers.it("times out a probe that leaves no time for another", function()
		local w = world()
		w:start()
		w.on_is_running = function() w.now = TIMEOUT end
		w:last("probe"):answer({ ok = false })
		-- The budget names the timeout itself as soon as its remainder is read
		refused(w, "bootstrap_timeout")
	end)

	helpers.it("probes again on an explicit retry after an unheard settlement", function()
		local w = world({ async_verify = true, shape = { verify = function(operation)
			function operation:on_settled() return true end
			return operation
		end } })
		w:start()
		w:last("verify"):answer({ ok = true })
		helpers.assert_eq(w:count("service"), 0)
		w.request:retry_cleanup()
		helpers.assert_eq(w:count("service"), 1)
	end)
end)

helpers.describe("runtime repair after a settled stage", function()
	helpers.it("serves a network lookup that answered inside its own start", function()
		local w = world({ with_network = true, installed = false, shape = { network = function(operation)
			operation:close()
			function operation:on_settled(fn) fn() return true end
			operation.done({ ok = true, environment = {} })
			return operation
		end } })
		w:start("download")
		w.installed = true
		w:last("install"):answer({ ok = true })
		helpers.assert_eq(w:count("service"), 1)
	end)

	helpers.it("starts the service once an installation verified inside the same turn", function()
		local w = world({ installed = false })
		w:start("download")
		w.installed = true
		w:last("install"):answer({ ok = true })
		helpers.assert_eq(w:count("service"), 1)
	end)

	helpers.it("needs an installed descriptor after the installation", function()
		local w = world({ installed = false })
		w:start("download")
		w.answer = { status = "broken", runtime = w.runtime }
		w:last("install"):answer({ ok = true })
		refused(w, "runtime_installed_descriptor_unavailable")
	end)

	helpers.it("refuses a runtime that lapses as it names its binary", function()
		local w = world()
		w.runtime.executable = function()
			w.runtime_source = false
			return World.BINARY
		end
		w:start()
		refused(w, "runtime_source_changed")
		helpers.assert_eq(w:count("verify"), 0)
	end)
end)
