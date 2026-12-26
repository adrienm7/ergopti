--- tests/unit/ai/engine/local_servers/test_owner_receipts_mutation.lua

--- ==============================================================================
--- MODULE: Local Server Owner Receipts
--- DESCRIPTION:
--- A menu receipt stays stale once anything moved, even when later moves follow;
--- it is collectable, and the owner reports and answers under its own name.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.discovery_world")
local Steps = require("tests.support.ai.local_owner_steps")
local Recording = require("tests.support.ai.engine.runtime.recording_logger")





-- =====================================
-- =====================================
-- ======= 1/ Stale receipts ===========
-- =====================================
-- =====================================

--- Sweeps the first server and returns a receipt of what the menu showed.
local function shown(Servers, world)
	world.sweep(Servers, { ["9001"] = World.models("m1") })
	local receipt = Servers.capture("alpha")
	helpers.assert_eq(Servers.is_current(receipt), true)
	return receipt
end

helpers.describe("local server receipts stay stale", function()
	helpers.it("after new verdicts followed by a cancellation", function()
		World.run(function(Servers, world)
			local receipt = shown(Servers, world)
			world.sweep(Servers, { ["9001"] = World.models("m2") })
			Servers.cancel()
			helpers.assert_eq(Servers.is_current(receipt), false)
		end)
	end)

	helpers.it("after a cancellation followed by new verdicts", function()
		World.run(function(Servers, world)
			local receipt = shown(Servers, world)
			Servers.cancel()
			world.sweep(Servers, { ["9001"] = World.models("m2") })
			helpers.assert_eq(Servers.is_current(receipt), false)
		end)
	end)

	helpers.it("after a new configured row followed by a cancellation", function()
		World.run(function(Servers, world)
			local receipt = shown(Servers, world)
			world.entries = { Steps.configured() }
			helpers.assert_eq(Servers.order(), { "alpha", "beta", "configured:c1" })
			Servers.cancel()
			helpers.assert_eq(Servers.is_current(receipt), false)
		end)
	end)

	helpers.it("after an unsaved address followed by a saved model", function()
		World.run(function(Servers, world)
			world.entries = { World.entry() }
			world.sweep(Servers, { ["9001"] = World.models("m2") })
			local receipt = Servers.capture("alpha")
			local typed = Servers.capture("beta")
			helpers.assert_eq(Servers.apply(typed, { base_url = "http://127.0.0.1:9100/v1" }, World.yes),
				{ saved = false, pending = true })
			helpers.assert_eq(Servers.apply(Servers.capture("alpha"), { model = "m2" }, World.yes).saved, true)
			helpers.assert_eq(Servers.is_current(receipt), false)
		end)
	end)

	helpers.it("after a saved model followed by an unsaved address", function()
		World.run(function(Servers, world)
			world.entries = { World.entry() }
			world.sweep(Servers, { ["9001"] = World.models("m2") })
			local receipt = Servers.capture("alpha")
			helpers.assert_eq(Servers.apply(Servers.capture("alpha"), { model = "m2" }, World.yes).saved, true)
			helpers.assert_eq(Servers.apply(Servers.capture("beta"), { base_url = "http://127.0.0.1:9100/v1" },
				World.yes).pending, true)
			helpers.assert_eq(Servers.is_current(receipt), false)
		end)
	end)

	helpers.it("is let go with its last holder", function()
		World.run(function(Servers)
			local weak = setmetatable({}, { __mode = "v" })
			local function take() weak[1] = Servers.capture("alpha") end
			take()
			Steps.collect()
			helpers.assert_eq(weak[1], nil, "a dropped receipt keeps no credential alive")
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Fields and names =========
-- =====================================
-- =====================================

helpers.describe("local server owner answers", function()
	helpers.it("probes a typed address with no key when none was typed", function()
		World.run(function(Servers, world)
			Servers.apply(Servers.capture("beta"), { base_url = "http://127.0.0.1:9100/v1" }, World.yes)
			helpers.assert_eq(Servers.target("beta").token, "")
			world.sweep(Servers, {})
			local probed = world.calls[#world.calls]
			helpers.assert_eq(probed.url, "http://127.0.0.1:9100/v1/models")
			helpers.assert_eq(probed.headers.Authorization, nil)
		end)
	end)

	helpers.it("holds nothing for a pause made before anything was read", function()
		World.run(function(Servers)
			Servers.pause()
			helpers.assert_eq(Servers.is_held(), false)
		end)
	end)

	helpers.it("reports its sweeps under llm.local_servers", function()
		local attach, tags = Recording.attach, {}
		Recording.attach = function(world)
			attach(world)
			return setmetatable({}, { __index = function()
				return function(tag, message) tags[#tags + 1] = { tag, message } end
			end })
		end
		local ok, failure = pcall(World.run, function(Servers, world)
			world.sweep(Servers, { ["9001"] = World.models("m1") })
		end)
		Recording.attach = attach
		if not ok then error(failure, 0) end
		local swept = 0
		for _, line in ipairs(tags) do
			if line[2] == "Local servers swept: %s." then
				helpers.assert_eq(line[1], "llm.local_servers")
				swept = swept + 1
			end
		end
		helpers.assert_eq(swept, 1)
	end)
end)
