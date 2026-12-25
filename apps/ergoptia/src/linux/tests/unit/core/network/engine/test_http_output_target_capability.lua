--- tests/unit/core/network/engine/test_http_output_target_capability.lua

--- ==============================================================================
--- MODULE: Private HTTP Output Target Capabilities
--- DESCRIPTION:
--- Drives registration, observation, continuation and completion of the output
--- target over tests/support/core/http_output_target_fixture.lua. Each case
--- changes one native answer.
---
--- FEATURES & RATIONALE:
--- 1. A continuation or a completion needs every native observation at once, so
---    one table breaks them one by one against an admitted control.
--- 2. Reentrant and ambiguous native steps are scripted inside the doubles: they
---    are the cases a real descriptor cannot produce on demand.
--- ==============================================================================

local helpers = require("tests.helpers")
local Target = require("core.network.engine.http_output_target")
local Fixture = require("tests.support.core.http_output_target_fixture")

local eq = helpers.assert_eq
local world_of, attached = Fixture.world_of, Fixture.attached
local LIMIT = 9007199254740991 -- The largest integer a Lua number counts exactly.


-- ======================================
-- ======================================
-- ======= 1/ Registration ==============
-- ======================================
-- ======================================

helpers.describe("output target registration", function()
	helpers.it("needs a whole lease, a ticket and an acknowledged settlement listener", function()
		for _, name in ipairs({ "bind_input", "write", "write_pending", "resume_admit", "eof", "cancel", "failure", "bytes", "on_settled" }) do
			local world = world_of()
			world.lease[name] = nil
			eq(Target.create(world.lease, world.ticket), nil, name)
			world.lease[name] = true
			eq(Target.create(world.lease, world.ticket), nil, name)
		end
		local world = world_of()
		eq(Target.create(world.lease, nil), nil)
		eq(Target.create("lease", world.ticket), nil)
		eq(Target.create(nil, world.ticket), nil)
		for _, answer in ipairs({ function() return false end, function() return 1 end, function() error("native") end,
			function(listener) listener(); return true end }) do
			world = world_of({ on_settled = answer })
			eq(Target.create(world.lease, world.ticket), nil)
		end
	end)
	helpers.it("is valid until one producer claims it, and nothing once its lease settles", function()
		local world = attached(nil, true)
		eq(Target.valid(world.target), true)
		eq(Target.owns(world.target, world.ticket, nil), false, "an unclaimed target has no producer")
		eq(Target.valid({}), false)
		world.sink = assert(Target.attach(world.target, world.producer, world.input))
		eq(world.called("bind_input"), { { world.ticket, world.producer, world.input } })
		eq(Target.valid(world.target), false)
		eq(Target.owns(world.target, world.ticket, world.producer), true)
		eq(Target.owns(world.target, {}, world.producer), false)
		eq(Target.owns(world.target, world.ticket, {}), false)
		eq(Target.attach(world.target, world.producer, world.input), nil)
		world.settle()
		eq(Target.owns(world.target, world.ticket, world.producer), false)
		eq(Target.bytes(world.target), nil)
		eq(Target.base(world.target), nil)
		eq(Target.failure(world.target), nil)
		eq(Target.resume_admit(world.target, world.producer), false)
		eq(Target.attach(world.target, world.producer, world.input), nil)
		eq(#world.called("bytes"), 0)
	end)
	helpers.it("binds only a whole input the lease accepts", function()
		for _, name in ipairs({ "pause", "resume", "live", "write_ack" }) do
			local world = attached(nil, true)
			world.input[name] = nil
			eq(Target.attach(world.target, world.producer, world.input), nil, name)
			eq(Target.valid(world.target), true, "a refused input leaves the target free")
		end
		local world = attached(nil, true)
		eq(Target.attach(world.target, world.producer, "input"), nil)
		for _, answer in ipairs({ false, 1, function() error("native") end }) do
			world = attached({ bind_input = answer }, true)
			eq(Target.attach(world.target, world.producer, world.input), nil)
			eq(#world.called("cancel"), 1, "a refused binding withdraws the output")
		end
	end)
end)


-- ======================================
-- ======================================
-- ======= 2/ Observations ==============
-- ======================================
-- ======================================

helpers.describe("output target observations", function()
	helpers.it("counts only exact non-negative integers", function()
		for _, case in ipairs({ { 0, 0 }, { 7, 7 }, { LIMIT, LIMIT }, { LIMIT + 1 }, { -1 }, { 0.5 }, { "7" }, { false }, { 0 / 0 },
			{ math.huge }, { function() error("native") end } }) do
			local world = attached({ bytes = case[1], base = case[1] })
			eq(Target.bytes(world.target), case[2])
			eq(Target.base(world.target), case[2])
			eq(world.called("bytes"), { { world.ticket } })
			eq(world.called("base"), { { world.ticket } })
		end
		local world = world_of()
		world.lease.base = nil
		eq(Target.base(assert(Target.create(world.lease, world.ticket))), 0, "a lease that never resumes starts at 0")
	end)
	helpers.it("copies the scalar fields of a typed failure and nothing else", function()
		local failure = { stage = "file_write", native_errno = "ENOSPC", private = {} }
		local world = attached({ failure = failure })
		local copy = Target.failure(world.target)
		eq(copy, { stage = "file_write", native_errno = "ENOSPC" })
		copy.stage = "changed"
		eq(Target.failure(world.target).stage, "file_write")
		eq(world.called("failure")[1], { world.ticket })
		for _, answer in ipairs({ "ENOSPC", false, function() error({ stage = "raised" }) end }) do
			eq(Target.failure(attached({ failure = answer }).target), nil)
		end
	end)
	helpers.it("resumes only the exact idle producer the lease admits", function()
		local function admit() end
		local world = attached()
		eq(Target.resume_admit(world.target, world.producer, admit), true)
		eq(world.called("resume_admit"), { { world.ticket, admit } })
		eq(Target.resume_admit(world.target, {}, admit), false)
		eq(Target.resume_admit(attached(nil, true).target, nil, admit), false, "an unclaimed target")
		for _, answer in ipairs({ false, 1, function() error("native") end, function(w) w.settle(); return true end,
			function(w) w.sink:stop(); return true end, function(w) w.answers.resume_admit = true; w.sink:consume("abc"); return true end }) do
			world = attached({ resume_admit = answer })
			eq(Target.resume_admit(world.target, world.producer, admit), false)
		end
		world = attached()
		assert(world.sink:consume("abc"))
		eq(Target.resume_admit(world.target, world.producer, admit), false, "a write is pending")
		world = attached()
		world.sink:stop()
		eq(Target.resume_admit(world.target, world.producer, admit), false, "the input is stopped")
		eq(#world.called("resume_admit"), 0)
	end)
end)


-- ======================================
-- ======================================
-- ======= 3/ Continuation ==============
-- ======================================
-- ======================================

--- Final native admission of a continuation.
--- @return boolean
local function admission() return true end

-- What makes an otherwise admitted native result refused, for both successors.
local BROKEN = {
	{ report = function(world) error({ result = world.result, reader_eof = true, physical_settled = true, cancelled = false, received_bytes = 5 }) end }, { report = function() return "receipt" end },
	{ report = function() return nil end },
	{ report = function(world) world.settle(); return { result = world.result, reader_eof = true, physical_settled = true, cancelled = false, received_bytes = 5 } end },
	{ observed = { result = {} } }, { observed = { reader_eof = false } }, { observed = { reader_eof = 1 } },
	{ observed = { physical_settled = false } }, { observed = { cancelled = true } }, { observed = { cancelled = 0 } },
	{ observed = { received_bytes = 4 } }, { observed = { received_bytes = "5" } }, { observed = { received_bytes = 6 } },
	{ bytes = function() error(5, 0) end }, { bytes = "5" }, { bytes = -1, observed = { received_bytes = -1 } },
	{ write_pending = true }, { write_pending = function() return nil end }, { write_pending = function() error(false) end },
	{ failure = { stage = "file_write" } }, { failure = function() error(nil) end }, { failure = function(world) world.settle() end },
}

--- An attached world with one entry of BROKEN applied.
--- @param change table|nil
--- @return table world
local function observed_world(change)
	local answers, observed = {}, nil
	for name, value in pairs(change or {}) do
		if name == "observed" then observed = value else answers[name] = value end
	end
	local world = attached(answers)
	world.observed = observed
	return world
end

helpers.describe("output target continuation", function()
	helpers.it("hands each disposition to the lease and answers a new private target", function()
		for _, disposition in ipairs({ "relay", "redirect", "resume", "rewind", "restart" }) do
			local world = attached({ base = 5 })
			local successor = Target.next(world.target, world.producer, world.result, disposition, admission)
			eq(Target.valid(successor), true, disposition)
			assert(not rawequal(successor, world.target), "one attempt, one capability")
			eq(world.called("begin_continuation"), { { world.ticket, world.producer, disposition, admission } })
			eq(world.called("report"), { { world.ticket, world.producer, world.result } })
			assert(Target.attach(successor, world.producer, world.input))
			eq(Target.owns(successor, world.answers.begin_continuation, world.producer), true, "the new ticket")
			eq(Target.next(world.target, world.producer, world.result, disposition, admission), nil, "one successor per attempt")
			world.settle()
			eq(Target.owns(successor, world.answers.begin_continuation, world.producer), false)
		end
	end)
	helpers.it("refuses a request that is not the exact attempt's", function()
		local world = attached()
		for _, arguments in ipairs({ { {}, world.producer, "redirect", admission }, { world.target, {}, "redirect", admission },
			{ world.target, world.producer, "follow", admission }, { world.target, world.producer, "redirect", true } }) do
			eq(Target.next(arguments[1], arguments[2], world.result, arguments[3], arguments[4]), nil)
		end
		eq(world.calls, { { "bind_input", world.ticket, world.producer, world.input } })
		assert(Target.next(world.target, world.producer, world.result, "redirect", admission), "a refused request reserves nothing")
		world = attached(nil, true)
		eq(Target.next(world.target, nil, world.result, "redirect", admission), nil, "an unclaimed target")
		world = attached(nil, true)
		world.input.continuation_receipt = nil
		assert(Target.attach(world.target, world.producer, world.input))
		eq(Target.next(world.target, world.producer, world.result, "redirect", admission), nil)
		world = world_of()
		world.lease.begin_continuation = nil
		world.target = assert(Target.create(world.lease, world.ticket))
		assert(Target.attach(world.target, world.producer, world.input))
		eq(Target.next(world.target, world.producer, world.result, "redirect", admission), nil)
		eq(#world.called("report"), 0)
	end)
	helpers.it("needs every native observation at once", function()
		for index, change in ipairs(BROKEN) do
			local world = observed_world(change)
			eq(Target.next(world.target, world.producer, world.result, "redirect", admission), nil, "case " .. index)
			eq(#world.called("begin_continuation"), 0, "case " .. index)
		end
	end)
	helpers.it("needs what each disposition stands on", function()
		for _, case in ipairs({
			{ "redirect", { status = 302 } }, { "redirect", { redirect_receipt = {}, ok = true }, admitted = true },
			{ "relay", { ok = true }, base = 5 }, { "resume", { ok = true } }, { "rewind", { ok = true } }, { "restart", {} },
			{ "relay", { ok = false }, base = 4 }, { "relay", { ok = false }, base = 5, admitted = true },
			{ "relay", { ok = false }, base = "unknown" }, { "relay", { ok = false }, base = "unknown", bytes = 0, admitted = true },
			{ "resume", { ok = false }, bytes = 0 }, { "resume", { ok = false }, bytes = 1, admitted = true },
			{ "restart", { ok = false }, bytes = 0, admitted = true }, { "rewind", { ok = false }, bytes = 0, admitted = true },
		}) do
			local bytes = case.bytes or 5
			local world = attached({ base = case.base, bytes = bytes })
			world.result, world.observed = case[2], { received_bytes = bytes }
			local successor = Target.next(world.target, world.producer, world.result, case[1], admission)
			eq(successor ~= nil, case.admitted == true, helpers.inspect(case))
			eq(#world.called("begin_continuation"), case.admitted and 1 or 0)
		end
	end)
end)

helpers.describe("output target successor", function()
	helpers.it("reserves the attempt before any native step can ask again", function()
		local world = attached()
		local inner = "unset"
		world.answers.report = function(w)
			w.answers.report = nil
			inner = Target.next(w.target, w.producer, w.result, "redirect", admission)
			return w.input.continuation_receipt(w.input, w.ticket, w.producer, w.result)
		end
		assert(Target.next(world.target, world.producer, world.result, "redirect", admission))
		eq(inner, nil)
	end)
	helpers.it("creates nothing when the lease refuses the successor", function()
		for _, answer in ipairs({ function() return nil end, function() error("native") end, function(w) w.settle(); return {} end }) do
			local world = attached({ begin_continuation = answer })
			eq(Target.next(world.target, world.producer, world.result, "redirect", admission), nil)
			eq(#world.settlers, 1)
		end
	end)
end)


-- ======================================
-- ======================================
-- ======= 4/ Completion ================
-- ======================================
-- ======================================

--- The world of a finished download.
--- @param change table|nil As for observed_world.
--- @return table world
local function finished(change)
	local world = observed_world(change)
	world.result = { ok = true, status = 200 }
	return world
end

helpers.describe("output target completion", function()
	helpers.it("answers one private token that seals once through the exact lease", function()
		local world = finished()
		local token = Target.complete(world.target, world.producer, world.result)
		eq(token, {}, "the token exports nothing")
		eq(world.called("report"), { { world.ticket, world.producer, world.result } })
		eq(Target.complete(world.target, world.producer, world.result), nil, "one completion per attempt")
		local function sealed() end
		eq(Target.seal_owned(token, "digest", 9, {}, sealed), nil, "another lease")
		eq(Target.seal_owned({}, "digest", 9, world.lease, sealed), nil)
		eq(Target.seal({}, "digest", 9, sealed), nil)
		eq(#world.called("seal_sha256"), 0)
		assert(rawequal(Target.seal_owned(token, "digest", 9, world.lease, sealed), world.answers.seal_sha256))
		eq(world.called("seal_sha256"), { { world.ticket, "digest", 9, sealed } })
		eq(Target.seal_owned(token, "digest", 9, world.lease, sealed), nil)
		eq(Target.seal(token, "digest", 9, sealed), nil)
		eq(#world.called("seal_sha256"), 1)
	end)
	helpers.it("seals nothing after its lease settled or when the seal is refused", function()
		local world = finished()
		local token = assert(Target.complete(world.target, world.producer, world.result))
		world.settle()
		eq(Target.seal(token, "digest", 9, admission), nil)
		eq(#world.called("seal_sha256"), 0)
		for _, answer in ipairs({ false, function() error("native") end }) do
			world = finished({ seal_sha256 = answer })
			token = assert(Target.complete(world.target, world.producer, world.result))
			eq(Target.seal(token, "digest", 9, admission), nil)
			eq(Target.seal(token, "digest", 9, admission), nil)
			eq(#world.called("seal_sha256"), 1, "a refused seal is not retried")
		end
		world = finished()
		token = assert(Target.complete(world.target, world.producer, world.result))
		assert(rawequal(Target.seal(token, "digest", 9, admission), world.answers.seal_sha256))
	end)
	helpers.it("needs every native observation at once and at least one byte", function()
		local cases = { { bytes = 0, observed = { received_bytes = 0 } } }
		for _, change in ipairs(BROKEN) do cases[#cases + 1] = change end
		for index, change in ipairs(cases) do
			local world = finished(change)
			eq(Target.complete(world.target, world.producer, world.result), nil, "case " .. index)
		end
	end)
end)

helpers.describe("output target completion request", function()
	helpers.it("refuses a result that is not the exact attempt's success", function()
		local world = finished()
		eq(Target.complete({}, world.producer, world.result), nil)
		eq(Target.complete(world.target, {}, world.result), nil)
		for _, result in ipairs({ "ok", { ok = false }, { ok = 1 } }) do eq(Target.complete(world.target, world.producer, result), nil) end
		eq(#world.called("report"), 0)
		assert(Target.complete(world.target, world.producer, world.result), "a refused request reserves nothing")
		world = attached(nil, true)
		eq(Target.complete(world.target, nil, { ok = true }), nil, "an unclaimed target")
		world = attached(nil, true)
		world.input.continuation_receipt = nil
		assert(Target.attach(world.target, world.producer, world.input))
		eq(Target.complete(world.target, world.producer, { ok = true }), nil)
		world = world_of()
		world.lease.seal_sha256 = nil
		world.target = assert(Target.create(world.lease, world.ticket))
		assert(Target.attach(world.target, world.producer, world.input))
		eq(Target.complete(world.target, world.producer, { ok = true }), nil)
		eq(#world.called("report"), 0)
	end)
	helpers.it("reserves the completion before any native step can ask again", function()
		local world = finished()
		local inner = "unset"
		world.answers.report = function(w)
			w.answers.report = nil
			inner = Target.complete(w.target, w.producer, w.result)
			return w.input.continuation_receipt(w.input, w.ticket, w.producer, w.result)
		end
		assert(Target.complete(world.target, world.producer, world.result))
		eq(inner, nil)
	end)
	helpers.it("forgets a token its caller dropped", function()
		local world = finished()
		local tokens = setmetatable({}, { __mode = "k" })
		tokens[assert(Target.complete(world.target, world.producer, world.result))] = true
		collectgarbage(); collectgarbage()
		eq(next(tokens), nil)
	end)
end)
