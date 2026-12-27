--- tests/unit/diagnostics/ui/test_native_pool_probe_picker.lua

--- ==============================================================================
--- MODULE: Action Picker Pool Probe Business Controls
--- DESCRIPTION:
--- The action picker probe controls only the two discovery ports, restores them,
--- and accepts exactly one confirmation of its own action from each window.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.native_pool_world")

local PROGRAMS = "core.process.adapters.program_providers"
local SHORTCUTS = "shortcuts.adapters.apple_shortcuts_native"

local function outcome(faults)
	local world = World.start("picker", faults)
	World.drain(world)
	return world.receipt, world
end

local function refused(reason, faults)
	local receipt = outcome(faults)
	helpers.assert_not_nil(receipt, "no receipt for " .. reason)
	helpers.assert_eq(receipt.status, "error", "reported as success: " .. reason)
	local said = table.concat(receipt.errors, "\n")
	helpers.assert_true(said:find(reason, 1, true) ~= nil, "expected " .. reason .. ", said " .. said)
end

local function last(world) return world.state.entries[#world.state.entries] end

helpers.describe("action picker pool probe ports and requests", function()
	helpers.it("answers both discovery ports without any user program", function()
		local programs, shortcuts
		outcome({ opened = function(world)
			programs = world.env.package.loaded[PROGRAMS].create()
			shortcuts = world.env.package.loaded[SHORTCUTS].create()
		end })
		helpers.assert_eq(programs.discover(), { unavailable = true })
		helpers.assert_eq(programs.invalidate(), true)
		local ok, detail = pcall(programs.resolve)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(detail):find("must not resolve a user program", 1, true) ~= nil)
		local seen
		helpers.assert_eq(shortcuts.discover(function(value) seen = value end), true)
		helpers.assert_eq(seen, { choices = {}, truncated = false })
		helpers.assert_eq(shortcuts.invalidate(), true)
	end)

	helpers.it("puts back what was loaded before it", function()
		local _, world = outcome()
		helpers.assert_eq(world.env.package.loaded[PROGRAMS], "saved providers")
		helpers.assert_nil(world.env.package.loaded[SHORTCUTS])
	end)

	helpers.it("says when a port could not be put back", function()
		local receipt = outcome({ host_close = function(world)
			world.env.package.loaded = setmetatable({}, { __newindex = function() end,
				__index = function() return "still replaced" end })
		end })
		helpers.assert_eq(receipt.business_ports_restored, false)
	end)

	helpers.it("opens each window with one owned action and reads its frozen owner", function()
		local options = {}
		local _, world = outcome({ opened = function(_, session) options[#options + 1] = session.options end })
		for index, phase in ipairs({ "a", "b" }) do
			local id = "native_probe_" .. phase .. "_nonce-1"
			helpers.assert_eq(options[index], { title = "ActionPicker native " .. phase .. " nonce-1",
				label = "Owned native diagnostic", current = "none",
				items = { { type = "action", id = id, label = id } } })
			helpers.assert_eq(world.snapshots[index],
				"@" .. World.ROOT .. "/macos/shortcuts/ui/action_picker/init.lua")
		end
		helpers.assert_eq(world.settings_result, false, "the probe must never let the action be assigned")
		helpers.assert_eq(world.scripts[1], "Boolean(typeof doConfirm === 'function' && typeof isConfirmable === "
			.. "'function' && isConfirmable(\"native_probe_a_nonce-1\"))")
	end)
end)

helpers.describe("action picker pool probe confirmations", function()
	helpers.it("refuses another action or a parameter", function()
		refused("foreign business confirmation", { parameter = function() return "argument" end })
		refused("foreign business confirmation", { post = function(_, session) session.callback("other") end })
	end)

	helpers.it("refuses a second confirmation", function()
		refused("duplicate business confirmation",
			{ post = function(world, session) session.callback(last(world).id) end })
	end)

	helpers.it("refuses a page post that was not accepted, with its detail", function()
		refused("the page refused", { post = function() return { accepted = false, detail = "the page refused" } end })
	end)

	helpers.it("waits for the page completion after the confirmation", function()
		refused("native deadline exceeded", { post = function(world, session)
			session.callback(last(world).id)
			return { silent = true }
		end })
	end)

	helpers.it("refuses a callback that the open window does not retain", function()
		refused("healthy callback retention control absent",
			{ opened = function(_, session) session.callback = nil end })
		local held = function() end
		-- The second window opens once the probe state can be reached.
		refused("healthy callback retention control absent", { opened = function(world, session)
			if session.phase ~= "b" then return end
			session.callback = nil
			last(world).weak.sentinel = held
		end })
	end)

	helpers.it("refuses a retired callback that ran again", function()
		refused("retired callback executed again",
			{ retired = function(world) last(world).confirmations = 2 end })
	end)

	helpers.it("refuses a picker that cannot close again once settled", function()
		refused("settled picker close was not idempotent", { host_close = function() return false end })
	end)
end)
