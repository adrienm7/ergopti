--- tests/unit/core/network/engine/test_http_output_target_sink.lua

--- ==============================================================================
--- MODULE: HTTP Output Sink Backpressure
--- DESCRIPTION:
--- Feeds chunks to the sink an attached output target answers: one write at a
--- time, the native input paused until the filesystem acknowledged it, and a
--- withdrawn output after every refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Target = require("core.network.engine.http_output_target")
local attached = require("tests.support.core.http_output_target_fixture").attached

local eq = helpers.assert_eq
local MAX_CHUNK = 65536

--- The names of a world's calls after its binding, in order.
--- @param world table
--- @return string
local function steps(world)
	local names = {}
	for index = 2, #world.calls do names[#names + 1] = world.calls[index][1] end
	return table.concat(names, " ")
end

--- Consumes one chunk and answers its filesystem acknowledgement.
--- @param world table
--- @return function acknowledge fn(permit, failure)
local function written(world)
	eq(world.sink:consume("abc"), true)
	eq(world.sink:has_pending_write(), true)
	return world.called("write")[1][3]
end

helpers.describe("output sink writes", function()
	helpers.it("pauses the input, writes the exact chunk and resumes after its acknowledgement", function()
		local world = attached()
		eq(world.sink:has_pending_write(), false)
		local acknowledge = written(world)
		eq(steps(world), "live pause live write")
		eq(world.called("write")[1][1], world.ticket)
		eq(world.called("write")[1][2], "abc")
		eq(world.sink:consume("def"), false, "one write at a time")
		eq(steps(world), "live pause live write", "a refused second chunk touches nothing")
		acknowledge(true)
		eq(steps(world), "live pause live write live resume_admit resume write_ack")
		eq(world.called("resume_admit"), { { world.ticket } })
		eq(world.called("write_ack"), { {} })
		eq(world.sink:has_pending_write(), false)
		eq(Target.resume_admit(world.target, world.producer), true, "the target is idle again")
		acknowledge(true)
		eq(#world.called("write_ack"), 1, "an acknowledgement counts once")
		eq(world.sink:failure(), nil)
		eq(world.sink:consume("def"), true)
	end)
	helpers.it("accepts one byte up to the chunk bound and nothing else", function()
		for _, chunk in ipairs({ "x", ("x"):rep(MAX_CHUNK) }) do eq(attached().sink:consume(chunk), true) end
		for _, chunk in ipairs({ "", ("x"):rep(MAX_CHUNK + 1), 7, false }) do
			local world = attached()
			eq(world.sink:consume(chunk), false)
			eq(steps(world), "")
		end
	end)
	helpers.it("takes nothing from an input that is not live", function()
		for _, live in ipairs({ false, 1, function() error("native") end, function(w) w.sink:stop(); return true end,
			function(w) w.settle(); return true end }) do
			local world = attached({ live = live })
			eq(world.sink:consume("abc"), false)
			eq(#world.called("pause"), 0)
			eq(world.sink:has_pending_write(), false)
		end
	end)
	helpers.it("writes nothing when the input does not pause and withdraws the output", function()
		for _, pause in ipairs({ false, 1, function() error("native") end, function(w) w.answers.live = false; return true end,
			function(w) w.sink:stop(); return true end }) do
			local world = attached({ pause = pause })
			eq(world.sink:consume("abc"), false)
			eq(#world.called("write"), 0)
			eq(#world.called("cancel"), 1)
			eq(world.sink:has_pending_write(), false)
			world.answers.live, world.answers.pause = true, true
			eq(world.sink:consume("abc"), false, "a stopped sink never restarts")
		end
	end)
end)

helpers.describe("output sink write debt", function()
	helpers.it("clears a chunk refused before any native write and lets the input settle", function()
		for _, answer in ipairs({ false, 1, function() return nil end }) do
			local world = attached({ write = answer })
			eq(world.sink:consume("abc"), false)
			eq(steps(world), "live pause live write write_pending write_ack cancel")
			eq(world.called("write_pending"), { { world.ticket } })
			eq(world.called("write_ack"), { {} })
			eq(world.sink:has_pending_write(), false)
		end
	end)
	helpers.it("keeps the debt of a write it cannot prove absent", function()
		for _, change in ipairs({ { write = function() error("submitted") end }, { write = false, write_pending = true },
			{ write = false, write_pending = function() return nil end }, { write = false, write_pending = function() error(false, 0) end } }) do
			local world = attached(change)
			eq(world.sink:consume("abc"), false)
			eq(world.sink:has_pending_write(), true)
			eq(#world.called("write_ack"), 0)
			eq(#world.called("cancel"), 1)
			world.called("write")[1][3](true)
			eq(world.sink:has_pending_write(), false, "the late acknowledgement retires it")
			eq(#world.called("write_ack"), 1)
			eq(#world.called("resume"), 0)
		end
	end)
	helpers.it("does not clear a write acknowledged before its refusal twice", function()
		local world = attached({ write = function(_, _, _, acknowledge) acknowledge(true); return false end })
		eq(world.sink:consume("abc"), false)
		eq(#world.called("write_ack"), 1)
		eq(world.sink:has_pending_write(), false)
	end)
end)

helpers.describe("output sink acknowledgements", function()
	helpers.it("resumes only with an exact permit, a live input and the lease's admission", function()
		for _, case in ipairs({
			{ permit = 1 }, { permit = false }, { live = false }, { resume_admit = false, cancels = 1 }, { resume_admit = 1, cancels = 1 },
			{ resume_admit = function() error("native") end, cancels = 1 }, { resume_admit = function(w) w.settle(); return true end, cancels = 1 },
			{ resume_admit = function(w) w.sink:stop(); return true end, cancels = 1 },
		}) do
			local world = attached()
			local acknowledge = written(world)
			if case.live ~= nil then world.answers.live = case.live end
			if case.resume_admit ~= nil then world.answers.resume_admit = case.resume_admit end
			local permit = case.permit
			if permit == nil then permit = true end
			acknowledge(permit)
			eq(#world.called("resume"), 0, helpers.inspect(case))
			eq(#world.called("cancel"), case.cancels or 0, helpers.inspect(case))
			eq(#world.called("write_ack"), 1)
			eq(world.sink:has_pending_write(), false)
		end
	end)
	helpers.it("withdraws the output when the input cannot resume", function()
		for _, resume in ipairs({ false, 1, function() error("native") end }) do
			local world = attached({ resume = resume })
			written(world)(true)
			eq(#world.called("cancel"), 1)
			eq(#world.called("write_ack"), 1)
			eq(world.sink:consume("def"), false)
		end
		local world = attached()
		written(world)(true)
		eq(#world.called("cancel"), 0)
	end)
	helpers.it("keeps the exact write failure beyond the lease and hands out copies", function()
		local world = attached()
		local failure = { stage = "file_write", native_errno = "ENOSPC", private = {} }
		written(world)(true, failure)
		eq(#world.called("resume_admit"), 0, "a failed write never resumes")
		eq(#world.called("cancel"), 1)
		eq(world.called("write_ack"), { { { stage = "file_write", native_errno = "ENOSPC" } } })
		world.called("write_ack")[1][1].native_errno = "changed"
		failure.native_errno = "changed"
		world.settle()
		local copy = world.sink:failure()
		eq(copy, { stage = "file_write", native_errno = "ENOSPC" })
		copy.stage = "changed"
		eq(world.sink:failure().stage, "file_write")
	end)
	helpers.it("retires the write before it tells the native owner, whose own error is contained", function()
		local world = attached()
		local seen
		world.input.write_ack = nil
		local other = attached()
		other.answers.write_ack = function(w) seen = w.sink:has_pending_write(); error("native") end
		written(other)(true)
		eq(seen, false)
		written(world)(true)
		eq(#world.called("write_ack"), 1, "the method bound at first stays the one called")
	end)
end)

helpers.describe("output sink end", function()
	helpers.it("reports the end of input to the lease and takes no further byte", function()
		for _, case in ipairs({ { true, true }, { false, false }, { 1, false }, { function() error("native") end, false } }) do
			local world = attached({ eof = case[1] })
			eq(world.sink:eof(), case[2])
			eq(world.called("eof"), { { world.ticket } })
			eq(world.sink:consume("abc"), false)
			eq(Target.resume_admit(world.target, world.producer), false)
			eq(#world.called("cancel"), 0)
		end
	end)
	helpers.it("stops with or without withdrawing the output", function()
		local world = attached({ cancel = function() error("native") end })
		world.sink:stop()
		eq(#world.called("cancel"), 0)
		eq(world.sink:consume("abc"), false)
		world.sink:stop(true)
		eq(world.called("cancel"), { {} })
		eq(#world.called("live"), 0, "a stopped sink no longer asks its input")
	end)
	helpers.it("an acknowledgement after the end never resumes the input", function()
		local world = attached()
		local acknowledge = written(world)
		world.sink:eof()
		acknowledge(true)
		eq(#world.called("resume"), 0)
		eq(#world.called("write_ack"), 1)
		eq(#world.called("cancel"), 0)
	end)
end)
