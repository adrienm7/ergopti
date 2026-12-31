--- tests/unit/core/lifecycle/engine/receipts/test_engine_ollama_daemon_custody.lua

--- ==============================================================================
--- MODULE: Managed Daemon Nonce Custody
--- DESCRIPTION:
--- A nonce belongs to one receiver at a time. A receiver whose daemon ended must
--- not release the nonce its successor holds, and one that can no longer roll
--- back answers so without asking the native task anything.
--- ==============================================================================

local helpers = require("tests.helpers")
local Receipt = require("core.lifecycle.engine.core.managed_ollama_daemon_receipt")

local NONCE = string.rep("5e", 16)

--- Ports that answer a settled task, never started, and count what they are asked.
--- @return table ports
--- @return table asked { settled = n, attempted = n }
local function counting_ports(task)
	local asked = { settled = 0, attempted = 0 }
	return {
		max_protocol_bytes = 1000,
		is_settled = function()
			asked.settled = asked.settled + 1
			return task.settled
		end,
		was_start_attempted = function()
			asked.attempted = asked.attempted + 1
			return false
		end,
	}, asked
end

--- @param last string Last digit of the nonce, one per test: a held one stays held.
local function open(last)
	local task, nonce = { settled = false }, NONCE:sub(1, 31) .. last
	local ports, asked = counting_ports(task)
	return assert(Receipt.new(task, nonce, ports)), task, nonce, asked
end

helpers.describe("daemon nonce custody (engine-daemon-custody)", function()
	helpers.it("keeps the nonce of a successor opened while the first receiver was being released", function()
		local task, nonce = { settled = false }, NONCE:sub(1, 31) .. "0"
		local ports = counting_ports(task)
		local receiver, successor
		local reentered = false
		ports.is_settled = function()
			if task.settled and not reentered then
				reentered = true
				helpers.assert_eq(receiver.release_unpublished(task), true, "released by the inner call")
				local next_task = { settled = false }
				successor = Receipt.new(next_task, nonce, (counting_ports(next_task)))
			end
			return task.settled
		end
		receiver = assert(Receipt.new(task, nonce, ports))
		task.settled = true
		helpers.assert_eq({ receiver.release_unpublished(task) }, { true, "dead_unpublished" })
		helpers.assert_eq(type(successor), "table")
		local third_task = { settled = false }
		local third, reason = Receipt.new(third_task, nonce, (counting_ports(third_task)))
		helpers.assert_nil(third, "the successor still holds the nonce")
		helpers.assert_eq(reason, "protocol")
	end)

	helpers.it("answers a rollback it cannot grant without asking the task", function()
		local cases = {
			{ "a refused protocol", function(receiver, task)
				helpers.assert_eq(receiver.feed(task, 1), false)
			end },
			{ "a released daemon", function(receiver, task)
				helpers.assert_eq(receiver.release_unpublished(task), true)
			end },
			{ "a daemon that already spoke", function(receiver, task)
				helpers.assert_eq(receiver.feed(task, "E"), true)
			end },
		}
		for index, case in ipairs(cases) do
			local receiver, task, _, asked = open(tostring(index))
			task.settled = true
			case[2](receiver, task)
			local before = { asked.settled, asked.attempted }
			helpers.assert_eq({ receiver.rollback_prepared(task) }, { false, "pending" }, case[1])
			helpers.assert_eq({ asked.settled, asked.attempted }, before, case[1] .. ": the task is not asked")
		end
	end)
end)
