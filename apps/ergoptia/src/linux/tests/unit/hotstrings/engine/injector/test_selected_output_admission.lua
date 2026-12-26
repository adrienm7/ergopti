--- tests/unit/hotstrings/engine/injector/test_selected_output_admission.lua

--- ==============================================================================
--- MODULE: Selected Output Admission
--- DESCRIPTION:
--- Retires each authority behind the staged private output on its own: the field
--- publication, the channel, the Broker, the layout source and the clipboard.
--- ==============================================================================
local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.selected_output_world")

--- Prepares a stage, applies `retire`, then asserts the payload never starts.
local function refused_after_prepare(text, retire)
	World.with(text, function(world, stage)
		helpers.assert_true(stage.prepare(), "the case needs a prepared stage")
		retire(world)
		local result = stage.payload()
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(result.failed_phase, "payload admission")
		helpers.assert_eq(#world.runs, 0, "no transaction may start")
	end)
end

helpers.describe("selected output requires private text", function()
	for name, value in pairs({ missing = false, empty = "", numeric = 5 }) do
		helpers.it("refuses a " .. name .. " replacement before any port is read", function()
			World.with("ok", function(world)
				local ok, failure = pcall(world.module.new, value or nil, world.publication, {})
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(failure):find("requires text", 1, true) ~= nil, tostring(failure))
			end)
		end)
	end
end)

helpers.describe("selected output refuses a retired authority", function()
	local cases = {
		["the live publication refuses"] = function(world) world.live = false end,
		["the cached seal refuses"] = function(world) world.sealed = false end,
		["the Broker binding is replaced"] = function(world) world.bound = false end,
		["the Broker output method changes"] = function(world) world.broker.output_current = function() return true end end,
		["the Broker is detached"] = function(world) world.broker_gone = true end,
		["the channel is replaced"] = function(world) world.current_channel = {} end,
		["the Broker output is stale"] = function(world) world.output_live = false end,
		["the layout source is retired"] = function(world) world.plan_is_current = false end,
		["the planner is replaced"] = function(world) world.layout.plan = function() end end,
		["the plan check is replaced"] = function(world) world.layout.plan_current = function() return true end end,
		["the plan view is replaced"] = function(world) world.layout.plan_view = function() end end,
		["the shortcut lookup is replaced"] = function(world) world.layout.shortcut_keycode = function() end end,
		["the paste lookup is replaced"] = function(world) world.clipboard.paste_keycode = function() return 47 end end,
	}
	for name, retire in pairs(cases) do
		helpers.it("starts no payload once " .. name, function() refused_after_prepare("ok", retire) end)
	end
	helpers.it("starts no clipboard payload once the sealed layout source is retired", function()
		refused_after_prepare("snow", function(world) world.plan_is_current = false end)
	end)
end)

helpers.describe("selected output rechecks after each observation", function()
	--- A check retires the output and a later one restores it: the refusal stands.
	local function transient(boundary, text)
		World.with(text or "ok", function(world, stage)
			helpers.assert_true(stage.prepare())
			local home, consulted = world.channel, 0
			local function restore()
				consulted = consulted + 1
				world.current_channel = home
			end
			world.on[boundary] = function()
				world.current_channel = {}
				world.on.cached = restore
				if boundary == "live" then world.on.plan_current = restore end
			end
			helpers.assert_eq(stage.payload().ok, false)
			helpers.assert_eq(consulted, 0, "a retired output consults no further authority")
			helpers.assert_eq(#world.runs, 0)
		end)
	end
	helpers.it("stops at a publication check that replaced the channel", function() transient("live") end)
	helpers.it("stops at a layout check that replaced the channel", function() transient("plan_current") end)

	for _, boundary in ipairs({ "live", "plan_current" }) do
		helpers.it("consults nothing more once closed during " .. boundary, function()
			World.with("ok", function(world, stage)
				helpers.assert_true(stage.prepare())
				local after
				world.on[boundary] = function()
					stage.close()
					after = world.counts.cached
				end
				helpers.assert_eq(stage.payload().ok, false)
				helpers.assert_eq(world.counts.cached, after)
			end)
		end)
	end
	helpers.it("asks no authority for a closed stage", function()
		World.with("ok", function(world, stage)
			stage.close()
			helpers.assert_eq(stage.prepare(), false)
			helpers.assert_eq(world.counts.live + world.counts.cached, 0)
			helpers.assert_eq(world.counts.planned, 0)
		end)
	end)
	helpers.it("asks no authority once the channel was replaced", function()
		World.with("ok", function(world, stage)
			world.current_channel = {}
			helpers.assert_eq(stage.prepare(), false)
			helpers.assert_eq(world.counts.live + world.counts.cached, 0)
		end)
	end)
end)

helpers.describe("selected output gates each phase", function()
	helpers.it("plans nothing when the live publication already refuses", function()
		World.with("ok", function(world, stage)
			world.live = false
			helpers.assert_eq(stage.prepare(), false)
			helpers.assert_eq(world.counts.planned, 0)
		end)
	end)
	helpers.it("plans nothing when the Broker output is stale", function()
		World.with("ok", function(world, stage)
			world.output_live = false
			helpers.assert_eq(stage.prepare(), false)
			helpers.assert_eq(world.counts.planned, 0)
		end)
	end)
	helpers.it("seals the Broker observation from cache, with one live read", function()
		World.with("ok", function(world, stage)
			helpers.assert_true(stage.prepare())
			local before
			world.on.run = function() before = world.counts.live end
			local start = world.counts.live
			helpers.assert_true(stage.payload().ok)
			helpers.assert_eq(before - start, 1)
		end)
	end)
	helpers.it("hands the transaction a live admission and a cache-only one", function()
		World.with("ok", function(world, stage)
			helpers.assert_true(stage.prepare())
			helpers.assert_true(stage.payload().ok)
			local joined = world.runs[1].publication
			world.live = false
			helpers.assert_eq(joined.current(), false)
			helpers.assert_eq(joined.cached(), true)
		end)
	end)
	helpers.it("requires the cached seal for a live admission too", function()
		World.with("ok", function(world, stage)
			helpers.assert_true(stage.prepare())
			helpers.assert_true(stage.payload().ok)
			local joined = world.runs[1].publication
			world.sealed = false
			helpers.assert_eq(joined.current(), false)
		end)
	end)
	helpers.it("checks the layout source in the mode of the admission", function()
		World.with("ok", function(world, stage)
			helpers.assert_true(stage.prepare())
			helpers.assert_true(stage.payload().ok)
			local joined = world.runs[1].publication
			helpers.assert_true(joined.cached())
			helpers.assert_eq(world.checked_modes[#world.checked_modes], true)
			helpers.assert_true(joined.current())
			helpers.assert_eq(world.checked_modes[#world.checked_modes], false)
			helpers.assert_true(world.checked_receipts[#world.checked_receipts] == world.plan_receipt)
		end)
	end)
end)
