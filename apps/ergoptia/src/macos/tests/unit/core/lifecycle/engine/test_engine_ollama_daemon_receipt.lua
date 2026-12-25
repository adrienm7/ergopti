--- tests/unit/core/lifecycle/engine/test_engine_ollama_daemon_receipt.lua

--- ==============================================================================
--- MODULE: Managed Daemon Receipt Exact Contract
--- DESCRIPTION:
--- Every admission check of the receiver, every line of the fixed frame protocol
--- and the three ways custody of a nonce is released.
--- ==============================================================================

local helpers = require("tests.helpers")
local Receipt = require("core.lifecycle.engine.core.managed_ollama_daemon_receipt")

local counter = 0

--- A task, its unused nonce and ports over controllable physical facts.
local function new_task()
	counter = counter + 1
	local task = { settled = false, attempted = false }
	local nonce = string.format("%032x", 0xe000000 + counter)
	local ports = {
		max_protocol_bytes = 1000,
		is_settled = function(t) assert(t == task, "foreign task"); return task.settled end,
		was_start_attempted = function(t) assert(t == task, "foreign task"); return task.attempted end,
	}
	return task, nonce, ports
end

local function open(changes)
	local task, nonce, ports = new_task()
	for key, value in pairs(changes or {}) do ports[key] = value end
	local receiver = assert(Receipt.new(task, nonce, ports))
	return receiver, task, nonce, ports
end

local function line(nonce, role) return "ERGOPTI_MANAGED_DAEMON_V1 " .. nonce .. " " .. role .. "\n" end

local function refused(task, nonce, ports, reason)
	local receiver, why = Receipt.new(task, nonce, ports)
	helpers.assert_nil(receiver)
	helpers.assert_eq(why, reason)
end

helpers.describe("daemon receipt admission (engine-daemon-receipt)", function()
	helpers.it("admits only a table task with a fresh 32 digit lowercase hex nonce", function()
		local task, nonce, ports = new_task()
		refused("task", nonce, ports, "protocol")
		refused(task, 7, ports, "protocol")
		for _, bad in ipairs({ nonce:sub(2), nonce .. "a", "A" .. nonce:sub(2), "g" .. nonce:sub(2),
				nonce:sub(2) .. "\n", " " .. nonce:sub(2) }) do
			refused(task, bad, ports, "protocol")
		end
		helpers.assert_not_nil(Receipt.new(task, nonce, ports))
	end)

	helpers.it("never issues a task or a held nonce twice", function()
		local _, task, nonce, ports = open()
		local other_task, other_nonce, other_ports = new_task()
		refused(task, other_nonce, ports, "protocol")
		refused(other_task, nonce, other_ports, "protocol")
	end)

	helpers.it("refuses unknown or ill-typed ports", function()
		local task, nonce, ports = new_task()
		refused(task, nonce, nil, "state")
		refused(task, nonce, "ports", "state")
		local function with(key, value)
			local copy = {}
			for k, v in pairs(ports) do copy[k] = v end
			copy[key] = value
			return copy
		end
		refused(task, nonce, with("extra", true), "state")
		refused(task, nonce, with("was_start_attempted", true), "state")
		for _, budget in ipairs({ 0, -1, 1.5, math.huge, 0 / 0, "10" }) do
			refused(task, nonce, with("max_protocol_bytes", budget), "state")
		end
		refused(task, nonce, { is_settled = ports.is_settled }, "state")
		refused(task, nonce, { max_protocol_bytes = 10 }, "state")
		refused(task, nonce, with("is_settled", { false }), "state")
		for _, predicate in ipairs({ function() return true end, function() return nil end,
				function() error(false) end }) do
			refused(task, nonce, with("is_settled", predicate), "state")
		end
		helpers.assert_not_nil(Receipt.new(task, nonce, { max_protocol_bytes = 1, is_settled = ports.is_settled }))
	end)

	helpers.it("rechecks custody after a predicate that reentered", function()
		for _, shared in ipairs({ "task", "nonce" }) do
			local task, nonce, ports = new_task()
			local other_task, other_nonce, other_ports = new_task()
			local entered = false
			local outer_ports = { max_protocol_bytes = 100, is_settled = function()
				if not entered then
					entered = true
					if shared == "task" then
						assert(Receipt.new(task, other_nonce, ports.max_protocol_bytes
							and { max_protocol_bytes = 100, is_settled = function() return false end }))
					else
						assert(Receipt.new(other_task, nonce, other_ports))
					end
				end
				return false
			end }
			refused(task, nonce, outer_ports, "protocol")
		end
	end)
end)

local function rejects(frames, label)
	local receiver, task, nonce = open()
	local ok, why = receiver.feed(task, frames(nonce))
	helpers.assert_eq(ok, false, label)
	helpers.assert_eq(why, "protocol", label)
	helpers.assert_eq({ receiver.feed(task, "x") }, { false, "state" }, label)
	task.settled = true
	helpers.assert_eq({ receiver.finish(task, 0) }, { false, "protocol" }, label)
	helpers.assert_eq(receiver.ready_observed(task), false, label)
	helpers.assert_eq({ receiver.rollback_prepared(task) }, { false, "pending" }, label)
end

helpers.describe("daemon receipt frames (engine-daemon-receipt)", function()
	helpers.it("accepts ACTIVE, READY and RETIRED in order, across fragments", function()
		local receiver, task, nonce = open()
		local stream = line(nonce, "ACTIVE") .. line(nonce, "READY")
		for index = 1, #stream do
			helpers.assert_eq(receiver.feed(task, stream:sub(index, index)), true)
		end
		helpers.assert_eq(receiver.ready_observed(task), true)
		helpers.assert_eq(receiver.feed(task, line(nonce, "RETIRED 0")), true)
		helpers.assert_eq(receiver.ready_observed(task), false, "a retired daemon is not ready")
		task.settled = true
		helpers.assert_eq({ receiver.finish(task, 0) }, { true, "retired" })
	end)

	helpers.it("refuses every other line", function()
		rejects(function(n) return line(n, "READY") end, "ready before active")
		rejects(function(n) return line(n, "ACTIVE") .. line(n, "ACTIVE") end, "active twice")
		rejects(function(n) return line(n, "ACTIVE") .. line(n, "READY") .. line(n, "READY") end, "ready twice")
		rejects(function(n) return line(n:reverse(), "ACTIVE") end, "foreign nonce")
		rejects(function(n) return "x" .. line(n, "ACTIVE") end, "leading bytes")
		rejects(function(n) return line(n, "OTHER") end, "unknown role")
		rejects(function() return "\n" end, "empty line")
		rejects(function(n) return line(n, "RETIRED 0") end, "clean exit without READY")
		rejects(function(n) return line(n, "RETIRED 77") end, "77 without READY")
		rejects(function(n) return line(n, "RETIRED 78") .. line(n, "ACTIVE") end, "frame after RETIRED")
		rejects(function(n) return line(n, "RETIRED 078") end, "leading zero")
		rejects(function(n) return line(n, "RETIRED 00") end, "double zero")
		rejects(function(n) return line(n, "ACTIVE") .. line(n, "READY") .. line(n, "RETIRED 256") end, "over 255")
		rejects(function(n) return line(n, "ACTIVE") .. line(n, "READY") .. line(n, "RETIRED 1000") end, "long")
		rejects(function(n) return line(n, "ACTIVE") .. line(n, "READY") .. line(n, "RETIRED -1") end, "negative")
		rejects(function(n) return line(n, "ACTIVE") .. "\t" end, "control byte")
		rejects(function() return "\127" end, "delete byte")
		rejects(function() return "\195\169" end, "non ASCII")
		rejects(function() return "\r" end, "carriage return")
	end)

	helpers.it("accepts a refusal exit of 78 without READY and the bounds 1 and 255 with it", function()
		for _, case in ipairs({ { "RETIRED 78", 78, false }, { "RETIRED 255", 255, true }, { "RETIRED 1", 1, true },
				{ "RETIRED 100", 100, true } }) do
			local receiver, task, nonce = open()
			if case[3] then helpers.assert_true(receiver.feed(task, line(nonce, "ACTIVE") .. line(nonce, "READY"))) end
			helpers.assert_eq(receiver.feed(task, line(nonce, case[1])), true, case[1])
			task.settled = true
			helpers.assert_eq({ receiver.finish(task, case[2]) }, { true, "retired" }, case[1])
		end
	end)
end)

helpers.describe("daemon receipt attribution (engine-daemon-receipt)", function()
	helpers.it("bounds the protocol by its byte budget, inclusive", function()
		local receiver, task = open({ max_protocol_bytes = 4 })
		helpers.assert_eq(receiver.feed(task, "ab"), true)
		helpers.assert_eq(receiver.feed(task, "cd"), true)
		helpers.assert_eq({ receiver.feed(task, "e") }, { false, "protocol" })
		local other, other_task = open({ max_protocol_bytes = 4 })
		helpers.assert_eq({ other.feed(other_task, "abcde") }, { false, "protocol" })
	end)

	helpers.it("attributes input to the original task only", function()
		local receiver, task = open()
		helpers.assert_eq({ receiver.feed({}, "a") }, { false, "identity" })
		helpers.assert_eq({ receiver.finish({}, 0) }, { false, "identity" })
		helpers.assert_eq({ receiver.rollback_prepared({}) }, { false, "identity" })
		helpers.assert_eq({ receiver.release_unpublished({}) }, { false, "identity" })
		helpers.assert_eq(receiver.ready_observed({}), false)
		helpers.assert_eq({ receiver.feed(task, 5) }, { false, "protocol" })
		helpers.assert_eq({ receiver.feed(task, "a") }, { false, "state" })
	end)

	helpers.it("observes READY only while the task is live", function()
		local receiver, task, nonce = open()
		helpers.assert_eq(receiver.ready_observed(task), false)
		receiver.feed(task, line(nonce, "ACTIVE") .. line(nonce, "READY"))
		helpers.assert_eq(receiver.ready_observed(task), true)
		helpers.assert_eq(receiver.ready_observed({}), false)
		task.settled = true
		helpers.assert_eq(receiver.ready_observed(task), false)
		task.settled = nil
		helpers.assert_eq(receiver.ready_observed(task), false)
		local raising = false
		local second, second_task, second_nonce = open({ is_settled = function()
			if raising then error(false) end
			return false
		end })
		second.feed(second_task, line(second_nonce, "ACTIVE") .. line(second_nonce, "READY"))
		raising = true
		helpers.assert_eq(second.ready_observed(second_task), false)
	end)
end)

local function retired_frame(status)
	local receiver, task, nonce, ports = open()
	receiver.feed(task, line(nonce, "ACTIVE") .. line(nonce, "READY"))
	receiver.feed(task, line(nonce, "RETIRED " .. status))
	return receiver, task, nonce, ports
end

helpers.describe("daemon receipt retirement (engine-daemon-receipt)", function()
	helpers.it("waits for physical settlement", function()
		local receiver, task = retired_frame(3)
		helpers.assert_eq({ receiver.finish(task, 3) }, { false, "pending" })
		task.settled = 1
		helpers.assert_eq({ receiver.finish(task, 3) }, { false, "pending" })
		task.settled = true
		helpers.assert_eq({ receiver.finish(task, 3) }, { true, "retired" })
		helpers.assert_eq({ receiver.feed(task, "a") }, { false, "state" })
	end)

	helpers.it("treats a raising predicate as pending", function()
		local raising = false
		local receiver, task, nonce = open({ is_settled = function()
			if raising then error(true) end
			return false
		end })
		receiver.feed(task, line(nonce, "RETIRED 78"))
		raising = true
		helpers.assert_eq({ receiver.finish(task, 78) }, { false, "pending" })
	end)

	helpers.it("refuses a callback status that does not match the frame", function()
		for _, status in ipairs({ 4, 2, "3", 3.5, -1, 256, "nil" }) do
			local receiver, task = retired_frame(3)
			task.settled = true
			local given = status
			if status == "nil" then given = nil end
			helpers.assert_eq({ receiver.finish(task, given) }, { false, "protocol" }, tostring(status))
			helpers.assert_eq({ receiver.finish(task, 3) }, { false, "protocol" }, "the refusal is final")
		end
	end)

	helpers.it("refuses a missing frame or a trailing partial line", function()
		local receiver, task = open()
		task.settled = true
		helpers.assert_eq({ receiver.finish(task, 0) }, { false, "protocol" })
		local partial, partial_task = retired_frame(0)
		partial.feed(partial_task, "x")
		partial_task.settled = true
		helpers.assert_eq({ partial.finish(partial_task, 0) }, { false, "protocol" })
	end)

	helpers.it("frees the nonce after retirement but never the task", function()
		local receiver, task, nonce, ports = retired_frame(0)
		task.settled = true
		receiver.finish(task, 0)
		local other_task, _, other_ports = new_task()
		helpers.assert_not_nil(Receipt.new(other_task, nonce, other_ports))
		task.settled = false
		local _, fresh_nonce = new_task()
		refused(task, fresh_nonce, ports, "protocol")
	end)

	helpers.it("keeps a successor's custody when a predecessor finishes again", function()
		local receiver, task, nonce = retired_frame(0)
		task.settled = true
		receiver.finish(task, 0)
		local second_task, _, second_ports = new_task()
		assert(Receipt.new(second_task, nonce, second_ports))
		receiver.finish(task, 0)
		receiver.release_unpublished(task)
		local third_task, _, third_ports = new_task()
		refused(third_task, nonce, third_ports, "protocol")
	end)
end)

helpers.describe("daemon receipt preactivation release (engine-daemon-receipt)", function()
	helpers.it("rolls back only a prepared task that never attempted to start", function()
		local receiver, task, nonce = open()
		task.settled = true
		helpers.assert_eq({ receiver.rollback_prepared(task) }, { true, "prepared" })
		local other_task, _, other_ports = new_task()
		helpers.assert_not_nil(Receipt.new(other_task, nonce, other_ports), "the nonce is free")
		helpers.assert_eq({ receiver.rollback_prepared(task) }, { false, "pending" }, "once")
		helpers.assert_eq({ receiver.feed(task, "a") }, { false, "state" })
	end)

	helpers.it("retains custody while provenance or settlement is uncertain", function()
		local function pending(setup, changes)
			local receiver, task, nonce = open(changes)
			setup(receiver, task, nonce)
			helpers.assert_eq({ receiver.rollback_prepared(task) }, { false, "pending" })
		end
		pending(function() end)
		pending(function(_, task) task.settled, task.attempted = true, true end)
		pending(function(_, task) task.settled, task.attempted = true, nil end)
		pending(function(receiver, task) receiver.feed(task, "a"); task.settled = true end)
		for _, answers in ipairs({ { { error = true } }, { { false }, { true } }, { { false }, { error = true } },
				{ { false }, { nil } } }) do
			local call, live = 0, false
			pending(function() live = true end, {
				is_settled = function() return live end,
				was_start_attempted = function()
					call = call + 1
					local answer = answers[call] or answers[#answers]
					if answer.error then error(false) end
					return answer[1]
				end,
			})
		end
		local raising = false
		pending(function() raising = true end, { is_settled = function()
			if raising then error(true) end
			return false
		end })
		local task, nonce, ports = new_task()
		ports.was_start_attempted = nil
		local receiver = assert(Receipt.new(task, nonce, ports))
		task.settled = true
		helpers.assert_eq({ receiver.rollback_prepared(task) }, { false, "pending" })
	end)

	helpers.it("rechecks custody after the rollback's own predicates reentered", function()
		for _, mode in ipairs({ "bytes", "invalid", "joined" }) do
			local receiver, task, live
			local calls = 0
			receiver, task = open({
				is_settled = function() return live == true end,
				was_start_attempted = function()
					calls = calls + 1
					if calls == 2 then
						if mode == "bytes" then receiver.feed(task, "a")
						elseif mode == "invalid" then receiver.feed(task, 1)
						else receiver.release_unpublished(task) end
					end
					return false
				end,
			})
			live = true
			helpers.assert_eq({ receiver.rollback_prepared(task) }, { false, "pending" }, mode)
		end
	end)
end)

helpers.describe("daemon receipt unpublished release (engine-daemon-receipt)", function()
	helpers.it("releases a dead daemon that never published, and only that", function()
		local receiver, task, nonce = open()
		helpers.assert_eq({ receiver.release_unpublished(task) }, { false, "pending" })
		task.settled = 1
		helpers.assert_eq({ receiver.release_unpublished(task) }, { false, "pending" })
		task.settled = true
		helpers.assert_eq({ receiver.release_unpublished(task) }, { true, "dead_unpublished" })
		local other_task, _, other_ports = new_task()
		helpers.assert_not_nil(Receipt.new(other_task, nonce, other_ports))
		task.settled = false
		helpers.assert_eq({ receiver.release_unpublished(task) }, { true, "dead_unpublished" })
		helpers.assert_eq({ receiver.feed(task, "a") }, { false, "state" })

		local published, published_task, published_nonce = open()
		published.feed(published_task, line(published_nonce, "ACTIVE") .. line(published_nonce, "READY"))
		published_task.settled = true
		helpers.assert_eq({ published.release_unpublished(published_task) }, { false, "published" })

		local raising = false
		local failing, failing_task = open({ is_settled = function()
			if raising then error(true) end
			return false
		end })
		raising = true
		helpers.assert_eq({ failing.release_unpublished(failing_task) }, { false, "pending" })
	end)
end)
