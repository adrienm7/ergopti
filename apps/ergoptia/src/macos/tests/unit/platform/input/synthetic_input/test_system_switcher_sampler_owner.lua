--- tests/unit/platform/input/synthetic_input/test_system_switcher_sampler_owner.lua

--- ==============================================================================
--- MODULE: System Switcher Sampler Ownership Tests
--- DESCRIPTION:
--- Which helper file may run, and who owns its process from the request to its
--- physical end.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.switcher_sampler_world")
local eq = helpers.assert_eq

--- Runs `body(world, sampler)` over an admitted helper.
local function with_sampler(body)
	World.run(function(world) body(world, assert(world.new(World.config()))) end)
end

helpers.describe("switcher sampler: the helper it admits (system-switcher-sampler)", function()
	helpers.it("refuses a descriptor with any wrong field", function()
		World.run(function(world)
			eq(type(world.new(World.config())), "table")
			eq(type(world.new(World.config({ dev = 0, ino = 9007199254740991 }))), "table")
			local refused = {
				{ path = false }, { path = 7 }, { path = "SystemSwitcherState" }, { path = "/tmp/a\0b" },
				{ sha256 = false }, { sha256 = 7 }, { sha256 = string.rep("a", 63) }, { sha256 = string.rep("a", 65) },
				{ sha256 = string.rep("A", 64) }, { sha256 = string.rep("a", 63) .. "g" }, { sha256 = "g" .. string.rep("a", 63) },
				{ dev = false }, { dev = -1 }, { dev = 1.5 }, { dev = "3" }, { ino = false }, { ino = -1 },
				{ ino = 9007199254740992 }, { ino = "40" },
			}
			for index, changes in ipairs(refused) do
				helpers.assert_nil(world.new(World.config(changes)), "descriptor " .. index)
			end
			helpers.assert_nil(world.new(nil))
			helpers.assert_nil(world.new("text"))
			helpers.assert_nil(world.new(setmetatable(World.config(), {})))
		end)
	end)

	helpers.it("runs only the exact file of the descriptor, before and after reading it", function()
		local other_device, other_file = { mode = "file", dev = 4, ino = 40 }, { mode = "file", dev = 3, ino = 41 }
		local link = { mode = "link", dev = 3, ino = 40 }
		for index, wrong in ipairs({ other_device, other_file, link, false, "raise" }) do
			for _, order in ipairs({ "before", "after" }) do
				with_sampler(function(world, sampler)
					eq(sampler.current(), true)
					world.looks = 0
					world.attributes = order == "before" and { wrong, world.file } or { world.file, wrong }
					eq(sampler.current(), false, order .. " " .. index)
				end)
			end
		end
	end)

	helpers.it("reads one byte past its size limit at most, and refuses that byte", function()
		with_sampler(function(world, sampler)
			world.bytes = string.rep("x", World.SIZE_LIMIT)
			eq(sampler.current(), true)
			eq(world.asked, World.SIZE_LIMIT + 1)
			eq(#world.hashed, World.SIZE_LIMIT)
			world.bytes = world.bytes .. "x"
			eq(sampler.current(), false)
		end)
	end)

	helpers.it("refuses a file it cannot read whole or whose digest differs", function()
		local rows = {
			{ "unreadable", true }, { "bytes", false }, { "closes", false }, { "closes", "yes" },
			{ "digest", string.rep("b", 64) }, { "digest", 7 }, { "digest", nil },
		}
		for index, row in ipairs(rows) do
			with_sampler(function(world, sampler)
				world[row[1]] = row[2]
				eq(sampler.current(), false, "case " .. index)
			end)
		end
		with_sampler(function(world, sampler)
			world.digest = World.DIGEST:upper()
			eq(sampler.current(), true, "the digest's letter case says nothing")
			eq(world.hashed, "helper")
		end)
	end)
end)

helpers.describe("switcher sampler: starting the helper (system-switcher-sampler)", function()
	helpers.it("runs the pinned path with the request number and no launcher authority", function()
		with_sampler(function(world, sampler)
			eq(sampler.request({}), true)
			eq(world.task.path, World.PATH)
			eq(world.task.arguments, { "1" })
			eq(world.task.started_with, { PATH = "/usr/bin" })
		end)
	end)

	helpers.it("numbers the requests from 1 to 9999, then again from 1", function()
		with_sampler(function(world, sampler)
			local seen = {}
			for index = 1, 10000 do
				local cap = {}
				sampler.request(cap)
				if index == 2 or index >= 9999 then seen[#seen + 1] = world.task.arguments[1] end
				world.task.running = false
				sampler.retire(cap)
			end
			eq(seen, { "2", "9999", "1" })
		end)
	end)

	helpers.it("accepts one request at a time, of a table", function()
		with_sampler(function(world, sampler)
			eq(sampler.request("cap"), false)
			eq(sampler.request(nil), false)
			helpers.assert_nil(world.task)
			local cap = {}
			eq(sampler.request(cap), true)
			local task = world.task
			eq(sampler.request({}), false)
			eq(sampler.request(cap), false)
			helpers.assert_true(rawequal(world.task, task), "no second process")
		end)
	end)

	helpers.it("starts nothing without the exact file, then samples again once it is back", function()
		with_sampler(function(world, sampler)
			local cap = {}
			world.digest = "changed"
			eq(sampler.request(cap), false)
			helpers.assert_nil(world.task)
			eq({ sampler.take(cap) }, { false }, "the refused request is over")
			world.digest = World.DIGEST
			eq(sampler.request(cap), true)
		end)
	end)
end)

helpers.describe("switcher sampler: a helper that does not start (system-switcher-sampler)", function()
	helpers.it("frees the request when no process could be built", function()
		local constructors = {
			function() error("no task") end, function() return nil end, function() return false end,
		}
		for index, construct in ipairs(constructors) do
			with_sampler(function(world, sampler)
				local cap = {}
				world.construct = construct
				eq(sampler.request(cap), false, "constructor " .. index)
				world.construct = nil
				eq(sampler.retire(cap), true)
				eq(sampler.request(cap), true)
			end)
		end
	end)

	helpers.it("does not start a process whose environment or file is not the admitted one", function()
		local cases = {
			function(world) world.environment_refused = true end,
			function(world) world.environment = function() return { PATH = 7 } end end,
			function(world) world.environment = function() return { PATH = "/usr/bin", ERGOPTI_LOG_TOKEN = "authority" } end end,
			function(world) world.environment = function() error("no environment") end end,
			-- The file changes between the first check (two looks) and the start.
			function(world) world.attributes = { world.file, world.file, { mode = "file", dev = 3, ino = 41 } } end,
		}
		for index, prepare in ipairs(cases) do
			with_sampler(function(world, sampler)
				local cap = {}
				world.looks = 0
				prepare(world)
				eq(sampler.request(cap), false, "case " .. index)
				helpers.assert_nil(world.task.started_with, "never started")
				eq({ sampler.take(cap) }, { false })
			end)
		end
	end)

	helpers.it("keeps the process of a refused start until it has ended", function()
		local starts = {
			function() return false end, function() return {} end, function() return nil end,
			function() error("spawned, then raised") end,
		}
		for index, start in ipairs(starts) do
			with_sampler(function(world, sampler)
				local cap = {}
				world.start = start
				eq(sampler.request(cap), false, "start " .. index)
				helpers.assert_nil(sampler.take(cap), "it may still run")
				eq(sampler.request({}), false)
				world.stdout, world.decoded = "{}", World.frame(1)
				world.task:finish(0, "{}", "")
				eq({ sampler.take(cap) }, { false }, "its answer was never admitted")
			end)
		end
	end)
end)

helpers.describe("switcher sampler: the end of the helper (system-switcher-sampler)", function()
	helpers.it("answers its own request, once, after the process has ended", function()
		with_sampler(function(world, sampler)
			local cap = {}
			helpers.assert_nil(sampler.take(cap), "nothing was asked")
			sampler.request(cap)
			helpers.assert_nil(sampler.take({}), "another owner's request")
			helpers.assert_nil(sampler.take(cap), "it still runs")
			for _, state in ipairs({ function() error("unknown") end, function() return nil end }) do
				world.is_running = state
				helpers.assert_nil(sampler.take(cap), "its end is not known")
			end
			world.is_running, world.stdout, world.decoded = nil, "{}", World.frame(1)
			world.task:finish(0, "{}", "")
			helpers.assert_nil(sampler.take({}))
			eq((sampler.take(cap)), true)
			helpers.assert_nil(sampler.take(cap), "it is delivered once")
			eq(sampler.request(cap), true)
			world.task.running = false
			eq({ sampler.take(cap) }, { false }, "an end without an answer says nothing")
		end)
	end)

	helpers.it("checks the file again before it believes the answer", function()
		with_sampler(function(world, sampler)
			local cap = {}
			sampler.request(cap)
			world.stdout, world.decoded = "{}", World.frame(1)
			world.task:finish(0, "{}", "")
			world.digest = "changed"
			eq({ sampler.take(cap) }, { false })
		end)
	end)

	helpers.it("stops the process of its owner only, and waits for its end", function()
		with_sampler(function(world, sampler)
			local cap = {}
			eq(sampler.retire(cap), true, "nothing runs")
			sampler.request(cap)
			eq(sampler.retire({}), false)
			eq(world.task.terminations, 0)
			world.terminate = function(task) return task end
			eq(sampler.retire(cap), false, "it still runs")
			world.terminate = function() error("not permitted") end
			eq(sampler.retire(cap), false)
			world.terminate = nil
			eq(sampler.retire(cap), true)
			eq(world.task.terminations, 3)
			eq(sampler.request(cap), true)
			world.task.running = false
			eq(sampler.retire(cap), true)
			eq(world.task.terminations, 0, "a process that ended is not stopped")
		end)
	end)
end)

helpers.describe("switcher sampler: late and nested calls (system-switcher-sampler)", function()
	helpers.it("ignores the late answer of a retired process", function()
		with_sampler(function(world, sampler)
			local first, second = {}, {}
			sampler.request(first)
			local late = world.task
			sampler.retire(first)
			sampler.request(second)
			world.task.running = false
			late:finish(0, "{}", "")
			eq({ sampler.take(second) }, { false })
		end)
	end)

	helpers.it("refuses every call made from inside a native call of the request", function()
		with_sampler(function(world, sampler)
			local cap, heard = {}, {}
			local function reenter()
				heard[#heard + 1] = { sampler.request({}), sampler.retire(cap), sampler.take(cap) == nil }
			end
			world.construct = function() reenter() end
			sampler.request(cap)
			world.construct = nil
			sampler.retire(cap)
			world.start = function(task) reenter(); return task end
			sampler.request(cap)
			local function answering() world.is_running = nil; reenter(); return false end
			world.is_running = answering
			eq((sampler.take(cap)), false)
			world.start = nil
			sampler.request(cap)
			world.is_running = answering
			eq(sampler.retire(cap), true)
			local refused = { false, false, true }
			eq(heard, { refused, refused, refused, refused })
		end)
	end)
end)
