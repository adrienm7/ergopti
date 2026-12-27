--- tests/unit/updater/engine/archive/test_artifact_install.lua

--- ==============================================================================
--- MODULE: Native Artifact Installation Admission Tests
--- DESCRIPTION:
--- A committed artifact gives one installation at a time, under its own
--- deadline and only while its owner and execution stay live. A refused one
--- retires the budget it took and leaves the artifact installable.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.artifact_world")
local Steps = require("tests.unit.updater.engine.archive.artifact_steps")

local function committed(body, configure)
	World.run(configure, function(world)
		Steps.commit(Steps.reserve(world))
		body(world)
	end)
end

local function yes() return true end

local function begin(world, admission, execution, brand, transaction)
	return world.factory.begin_install(brand or world.brand, transaction or world.transaction,
		{ "defaults" }, admission or yes, execution or yes)
end

helpers.describe("Updater installation admission", function()
	helpers.it("captures one budget and one listing cap for the accepted installation", function()
		committed(function(world)
			local token = begin(world)
			helpers.assert_not_nil(token)
			helpers.assert_eq(world.args.capture, { { "defaults" }, 0.25 })
			helpers.assert_eq(world.args.capture_listing, { { "defaults" } })
			helpers.assert_eq({ world.args.feeder_new[2], world.args.feeder_new[3] }, { 4096 })
			helpers.assert_eq(world.calls.capture, 1)
			helpers.assert_eq(world.factory.install_current(token), true)
			helpers.assert_eq(world.args.admit, { world.budget, 0.25 })
			helpers.assert_nil(begin(world), "one installation at a time")
			helpers.assert_eq(world.calls.capture, 1)
		end)
	end)

	helpers.it("refuses before any capture for a foreign or unready artifact", function()
		committed(function(world)
			helpers.assert_nil(begin(world, nil, nil, {}))
			helpers.assert_nil(begin(world, nil, nil, nil, {}))
			helpers.assert_nil(world.factory.begin_install(world.brand, world.transaction, {}, true, yes))
			helpers.assert_nil(world.factory.begin_install(world.brand, world.transaction, {}, yes, true))
			helpers.assert_nil(world.factory.begin_ollama_install(world.brand, world.transaction, yes, yes))
			world.factory.cancel_transfer(world.brand)
			helpers.assert_nil(begin(world))
			helpers.assert_nil(world.calls.capture)
		end)
		World.run(nil, function(world)
			Steps.reserve(world)
			helpers.assert_nil(begin(world))
			Steps.verify(world)
			helpers.assert_nil(begin(world))
			helpers.assert_nil(world.calls.capture)
		end)
	end)

	helpers.it("is not an operation of the pinned registry", function()
		World.run(nil, function(world)
			Steps.commit(Steps.reserve_pinned(world))
			helpers.assert_nil(begin(world))
			helpers.assert_nil(world.calls.capture)
		end)
	end)

end)

helpers.describe("Updater installation capture refusals", function()
	local function refused(configure, admission, retired)
		committed(function(world)
			if configure then configure(world) end
			helpers.assert_nil(begin(world, admission and admission(world)))
			helpers.assert_eq(world.calls.retire or 0, retired)
			world.on = {}
			world.install_deadline = 900
			helpers.assert_not_nil(begin(world), "the artifact stays installable")
		end)
	end

	helpers.it("requires a native admission answering true", function()
		refused(nil, function() return function() return "true" end end, 0)
		refused(nil, function() return function() error("not admitted") end end, 0)
	end)

	helpers.it("requires a budget, a listing cap, a feeder and a numeric deadline", function()
		refused(function(w) w.on.capture = function() return nil end end, nil, 0)
		refused(function(w) w.on.capture = function() error("no budget") end end, nil, 0)
		refused(function(w) w.on.capture_listing = function() return nil end end, nil, 1)
		refused(function(w) w.on.capture_listing = function() error("no cap") end end, nil, 1)
		refused(function(w) w.on.feeder_new = function() return nil end end, nil, 1)
		refused(function(w) w.on.feeder_new = function() return { "feeder" } end end, nil, 1)
		refused(function(w) w.on.budget_deadline = function() return "900" end end, nil, 1)
		refused(function(w) w.on.admit = function() return "true" end end, nil, 1)
	end)

	helpers.it("admits again after capturing, and retires the budget when that fails", function()
		for _, late in ipairs({ function() return false end, function() return 1 end,
			function() error("withdrawn") end }) do
			local calls = 0
			refused(nil, function()
				return function()
					calls = calls + 1
					if calls == 2 then return late() end
					return true
				end
			end, 1)
		end
	end)

	helpers.it("stops when the artifact is canceled by any step of the capture", function()
		for _, name in ipairs({ "capture", "capture_listing", "feeder_new", "admit" }) do
			committed(function(world)
				world.on[name] = function()
					world.factory.cancel_transfer(world.brand)
					if name == "feeder_new" then return function() end end
					if name == "admit" then return true end
					return { name }
				end
				helpers.assert_nil(begin(world), name)
				-- A budget not yet held by the installation is left to the collector.
				helpers.assert_eq(world.calls.retire or 0, name == "capture" and 0 or 1, name)
				helpers.assert_eq(world.factory.artifact_settled(world.brand), true, name)
			end)
		end
		committed(function(world)
			helpers.assert_nil(begin(world, function()
				world.factory.cancel_transfer(world.brand)
				return true
			end))
			helpers.assert_nil(world.calls.capture)
		end)
	end)

end)

helpers.describe("Updater installation currency", function()
	helpers.it("requires every operation of the budget policy", function()
		for _, name in ipairs({ "capture", "admit", "deadline", "retire", "capture_listing" }) do
			committed(function(world)
				package.loaded["updater.engine.install_budget"][name] = nil
				helpers.assert_nil(begin(world), name)
				helpers.assert_nil(world.calls.capture, name)
			end)
		end
	end)

	helpers.it("admits the execution, the budget and nothing else for the token", function()
		committed(function(world)
			local execution = true
			local token = begin(world, nil, function() return execution end)
			helpers.assert_eq(world.factory.install_current({}), false)
			execution = "true"
			helpers.assert_eq(world.factory.install_current(token), false)
			execution = true
			world.on.admit = function() return "true" end
			helpers.assert_eq(world.factory.install_current(token), false)
			world.on.admit = function() error("budget gone") end
			helpers.assert_eq(world.factory.install_current(token), false)
			world.on = {}
			helpers.assert_eq(world.factory.install_current(token), true)
			world.on.hrtime = function() error("no clock") end
			helpers.assert_eq(world.factory.install_current(token), false)
		end)
	end)

	helpers.it("answers false from inside its own probe and after a cancellation", function()
		committed(function(world)
			local token, nested
			token = begin(world, nil, function()
				if token and nested == nil then
					nested = "asked"
					nested = world.factory.install_current(token)
				end
				return true
			end)
			helpers.assert_eq(world.factory.install_current(token), true)
			helpers.assert_eq(nested, false)
			world.factory.cancel_transfer(world.brand)
			helpers.assert_eq(world.factory.install_current(token), false)
		end)
	end)
end)

helpers.describe("Pinned installation admission", function()
	local function pinned(body)
		World.run(nil, function(world)
			Steps.commit(Steps.reserve_pinned(world))
			body(world, function(admission, execution)
				return world.factory.begin_ollama_install(world.brand, world.transaction, admission or yes,
					execution or yes)
			end)
		end)
	end

	helpers.it("uses the master deadline and the zstd feeder", function()
		pinned(function(world, start)
			local token = start()
			helpers.assert_not_nil(token)
			helpers.assert_eq({ world.args.feeder_new[2], world.args.feeder_new[3] }, { nil, true })
			helpers.assert_eq(world.factory.install_current(token), true)
			helpers.assert_nil(start(), "one installation at a time")
			helpers.assert_nil(world.calls.capture)
		end)
	end)

	helpers.it("stays current only inside the live master bound", function()
		pinned(function(world, start)
			local token = start()
			local current = function() return world.factory.install_current(token) end
			world.now = 100
			helpers.assert_eq(current(), false)
			world.now = -1
			helpers.assert_eq(current(), false)
			world.now = 0
			helpers.assert_eq(current(), true)
			world.now = 0 / 0
			helpers.assert_eq(current(), false)
			world.now = 1
			world.master.limit = 101
			helpers.assert_eq(current(), false)
			world.master.limit, world.master.alive = 100, "true"
			helpers.assert_eq(current(), false)
			world.master.alive = true
			world.master.broken = true
			helpers.assert_eq(current(), false)
		end)
	end)

	helpers.it("refuses a foreign, unready or withdrawn pinned artifact", function()
		pinned(function(world)
			local start = world.factory.begin_ollama_install
			helpers.assert_nil(start({}, world.transaction, yes, yes))
			helpers.assert_nil(start(world.brand, {}, yes, yes))
			helpers.assert_nil(start(world.brand, world.transaction, true, yes))
			helpers.assert_nil(start(world.brand, world.transaction, yes, true))
			helpers.assert_nil(world.calls.feeder_new)
		end)
		pinned(function(world, start)
			world.source = false
			helpers.assert_nil(start())
			helpers.assert_nil(world.calls.feeder_new)
			world.source = true
			helpers.assert_nil(start(function() return "true" end))
			helpers.assert_nil(start(function() error("refused") end))
			world.on.feeder_new = function() return false end
			helpers.assert_nil(start())
			world.on.feeder_new = nil
			helpers.assert_nil(start(function() world.source = false; return true end))
			world.source = true
			helpers.assert_not_nil(start(), "each refusal released its place")
		end)
	end)

	helpers.it("needs the committed pinned length", function()
		World.run(nil, function(world)
			Steps.verify(Steps.reserve_pinned(world))
			helpers.assert_nil(world.factory.begin_ollama_install(world.brand, world.transaction, yes, yes))
			helpers.assert_nil(world.calls.feeder_new)
		end)
	end)
end)
