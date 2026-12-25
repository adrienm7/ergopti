--- tests/unit/core/lifecycle/engine/test_engine_quit_admission.lua

--- ==============================================================================
--- MODULE: Quit Admission Exact Contract
--- DESCRIPTION:
--- Pins the log wording of each cause, the port checks, the deferral bound on a
--- clock that does not start at zero, and what a refusal reports.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The raised message without its position prefix.
local function message_of(err) return (tostring(err):gsub("^.-:%d+: ", "")) end
local Admission = require("core.lifecycle.engine.shutdown.quit_admission")

local function facts(overrides)
	local base = { owner_available = true, exit_pending = false, reload_pending = false,
		writer_active = false, publication_pending = false }
	for key, value in pairs(overrides or {}) do base[key] = value end
	return base
end

local function fixture(state, overrides)
	local f = { clock = 100, queue = {}, delays = {}, warns = {}, admitted = {}, refused = {}, reads = 0 }
	f.ports = {
		facts = function() f.reads = f.reads + 1; return state end,
		now = function() return f.clock end,
		schedule = function(delay, callback)
			f.delays[#f.delays + 1] = delay
			f.queue[#f.queue + 1] = callback
			return true
		end,
		timeout = 10, poll = 0.25,
		on_admitted = function(d) f.admitted[#f.admitted + 1] = d end,
		on_refused = function(d) f.refused[#f.refused + 1] = d end,
		warn = function(format, ...) f.warns[#f.warns + 1] = string.format(format, ...) end,
	}
	for key, value in pairs(overrides or {}) do f.ports[key] = value end
	function f.tick(seconds)
		f.clock = f.clock + seconds
		return table.remove(f.queue, 1)()
	end
	return f
end

local function refusal(callback)
	local ok, err = pcall(callback)
	helpers.assert_eq(ok, false, "the call must raise")
	return tostring(err)
end

local WRITER = "Quit waits: a global configuration writer is still active."

helpers.describe("quit admission decisions (engine-quit-admission)", function()
	helpers.it("pins the causes, the facts and each cause's log line", function()
		helpers.assert_eq(Admission.FACTS,
			{ "owner_available", "exit_pending", "reload_pending", "writer_active", "publication_pending" })
		helpers.assert_eq(Admission.decide(facts({ owner_available = false })), { admitted = false,
			cause = "owner_unavailable", message = "Quit refused: the global action owner is unavailable." })
		helpers.assert_eq(Admission.decide(facts({ exit_pending = true })), { admitted = false,
			cause = "exit_pending", message = "Quit refused: an exit already owns the process." })
		helpers.assert_eq(Admission.decide(facts({ writer_active = true })),
			{ admitted = false, deferred = true, cause = "writer_active", message = WRITER })
		helpers.assert_eq(Admission.decide(facts({ publication_pending = true })), { admitted = false,
			deferred = true, cause = "publication_pending",
			message = "Quit waits: a hotstring publication is still pending." })
	end)

	helpers.it("blames the caller for bad facts", function()
		local err = refusal(function() Admission.decide("facts") end)
		helpers.assert_contains(err, "test_engine_quit_admission.lua")
		helpers.assert_eq(message_of(err), "quit admission needs its facts")
		err = refusal(function() Admission.decide(facts({ writer_active = 1 })) end)
		helpers.assert_contains(err, "test_engine_quit_admission.lua")
		helpers.assert_eq(message_of(err), "quit admission fact 'writer_active' must be a boolean")
	end)
end)

helpers.describe("quit admission waiting (engine-quit-admission)", function()
	helpers.it("checks every port before reading anything", function()
		for _, name in ipairs({ "facts", "schedule", "now", "on_admitted", "on_refused", "warn" }) do
			local f = fixture(facts(), { [name] = "no" })
			helpers.assert_eq(message_of(refusal(function() Admission.await(f.ports) end)), "quit admission needs the " .. name .. " port")
			helpers.assert_eq(f.reads, 0)
		end
		helpers.assert_eq(message_of(refusal(function() Admission.await(nil) end)), "quit admission needs its ports")
		for _, bad in ipairs({ 0, -1, "1", false }) do
			local f = fixture(facts(), { timeout = bad })
			helpers.assert_eq(message_of(refusal(function() Admission.await(f.ports) end)), "quit admission needs a positive timeout")
			f = fixture(facts(), { poll = bad })
			helpers.assert_eq(message_of(refusal(function() Admission.await(f.ports) end)), "quit admission needs a positive poll")
		end
		helpers.assert_eq(Admission.await(fixture(facts(), { timeout = 0.5, poll = 0.5 }).ports), "admitted")
	end)

	helpers.it("polls at the given period and hands over the admitted decision", function()
		local state = facts({ writer_active = true, reload_pending = true })
		local f = fixture(state)
		helpers.assert_eq(Admission.await(f.ports), "waiting")
		helpers.assert_eq(f.delays, { 0.25 })
		helpers.assert_eq(f.warns, { WRITER })
		state.writer_active = false
		helpers.assert_eq(f.tick(1), "admitted")
		helpers.assert_eq(f.admitted, { { admitted = true, abandon_reload = true } })
		helpers.assert_eq(f.refused, {})
	end)

	helpers.it("gives up exactly at the bound and says how long it waited", function()
		local f = fixture(facts({ writer_active = true }))
		helpers.assert_eq(Admission.await(f.ports), "waiting")
		helpers.assert_eq(f.tick(9.75), "waiting")
		helpers.assert_eq(f.tick(0.25), "refused")
		helpers.assert_eq(f.warns, { WRITER, "Quit gave up waiting after 10.0 s: " .. WRITER })
		helpers.assert_eq(f.refused, { { admitted = false, deferred = true, cause = "writer_active",
			message = WRITER, timed_out = true } })
		helpers.assert_eq(#f.queue, 0)
	end)

	helpers.it("refuses when the poll is not armed with a true receipt", function()
		local f = fixture(facts({ writer_active = true }), { schedule = function() return 1 end })
		helpers.assert_eq(Admission.await(f.ports), "refused")
		helpers.assert_eq(f.warns, { WRITER, "Quit cannot wait: its poll timer was not armed." })
		helpers.assert_eq(f.refused[1].timed_out, true)
		helpers.assert_eq(#f.admitted, 0)
	end)

	helpers.it("passes a refusing decision to on_refused without waiting", function()
		local f = fixture(facts({ owner_available = false }))
		helpers.assert_eq(Admission.await(f.ports), "refused")
		helpers.assert_eq(f.refused[1].cause, "owner_unavailable")
		helpers.assert_eq(#f.warns + #f.queue + #f.admitted, 0)
	end)
end)

helpers.describe("quit admission refusal notice (engine-quit-admission)", function()
	local function ports()
		local record = { sent = {}, warns = {} }
		return {
			send = function(text, level) record.sent[#record.sent + 1] = { text, level }; return true end,
			info = function() end,
			warn = function(format, ...) record.warns[#record.warns + 1] = string.format(format, ...) end,
		}, record
	end
	local function translate(key) return "T:" .. key end

	helpers.it("logs the cause once, then notifies", function()
		local p, record = ports()
		Admission.refuse(p, translate, { admitted = false, message = "why" })
		helpers.assert_eq(record.warns, { "why", "Quit was refused; the user is notified." })
		helpers.assert_eq(record.sent, { { "T:notify.quit_refused", "error" } })
	end)

	helpers.it("does not repeat the cause of an expired deferral", function()
		local p, record = ports()
		Admission.refuse(p, translate, { admitted = false, message = "why", timed_out = true })
		helpers.assert_eq(record.warns, { "Quit was refused; the user is notified." })
		helpers.assert_eq(#record.sent, 1)
	end)

	helpers.it("rejects anything that is not a refused decision, blaming the caller", function()
		local p, record = ports()
		for _, decision in ipairs({ "refused", { admitted = false }, { admitted = true, message = "m" },
				{ message = "m" }, { admitted = false, message = 1 } }) do
			local err = refusal(function() Admission.refuse(p, translate, decision) end)
			helpers.assert_eq(message_of(err), "quit admission can only report a refused decision")
			helpers.assert_contains(err, "test_engine_quit_admission.lua")
		end
		helpers.assert_eq(message_of(refusal(function() Admission.refuse(p, translate, nil) end)),
			"quit admission can only report a refused decision")
		for _, broken in ipairs({ false, "ports", { send = p.send, info = p.info } }) do
			helpers.assert_eq(message_of(refusal(function()
				Admission.refuse(broken or nil, translate, { admitted = false, message = "m" })
			end)), "quit admission needs a warn port")
		end
		helpers.assert_eq(#record.sent + #record.warns, 0)
	end)
end)
