--- tests/unit/gestures/engine/actions/registry/test_layer_and_capsword.lua

--- ==============================================================================
--- MODULE: The navigation layer, CapsWord and one-shot modifier actions
--- DESCRIPTION:
--- What entering and leaving the navigation layer writes and publishes, when
--- CapsWord lights CapsLock and when it must not, which modifiers a one-shot
--- action arms, and what each says when the remap layer cannot serve it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Registry = require("tests.support.gestures.registry_fixture")
local eq = helpers.assert_eq

local BRIDGE = "keyboard.adapters.karabiner.ke_variables"
local LEASE = "keyboard.adapters.karabiner.lease_controller"
local WATCHERS = "keyboard.engine.runtime.watchers"
local SENTINELS = "hotstrings.engine.expander.control_sentinels"
local REMAP = "keyboard.engine"
local REVISION = 7

--- A registry over a scripted remap layer.
--- @param open function
--- @return table world, table remap { writes, layers, capslock, notes, active, phase, revision }
local function open_remap(open)
	local world = open()
	local remap = { writes = {}, layers = {}, capslock = {}, notes = 0, phase = "active", revision = REVISION }
	package.loaded[BRIDGE] = {
		set = function(name, value, settle)
			remap.writes[#remap.writes + 1] = { name = name, value = value, settle = settle }
			return true
		end,
		capsword_known_active = function() return remap.active == true end,
		capsword_revision = function() return remap.revision end,
	}
	package.loaded[SENTINELS] = {
		publish_nav_layer = function(active) remap.layers[#remap.layers + 1] = active end,
	}
	package.loaded[LEASE] = { status = function() return remap.phase end }
	package.loaded[WATCHERS] = {
		note_capsword_activated = function() remap.notes = remap.notes + 1 end,
		deactivate_capsword_by_action = function() return remap.deactivated end,
	}
	package.loaded["platform.input.key_state"].set_capslock = function(on)
		remap.capslock[#remap.capslock + 1] = on
	end
	return world, remap
end

local function written(remap)
	local out = {}
	for index, write in ipairs(remap.writes) do out[index] = write.name .. "=" .. write.value end
	return out
end

--- Runs an action over each way a module can be unusable.
--- @param open function
--- @param module_name string
--- @param check function fn(world, remap)
local function for_each_broken(open, module_name, check)
	for _, shape in ipairs(Registry.BROKEN) do
		local world, remap = open_remap(open)
		Registry.set_loader(module_name, shape.loader)
		check(world, remap)
		world.expect_quiet()
	end
end

helpers.describe("the navigation layer", function()
	Registry.it("is set and cleared, and the wheel follows each settled write", function(open)
		local world, remap = open_remap(open)
		world.run("layer_on")
		world.run("layer_off")
		eq(written(remap), { "layer_active=1", "layer_active=0" })
		eq(remap.layers, {}, "a queued write is not a change yet")
		remap.writes[2].settle(true, "written")
		eq(remap.layers, { false })
		world.run("layer_on")
		remap.writes[3].settle(true, "written")
		eq(remap.layers, { false, true })
		world.expect_quiet()
		eq(world.log.debug, {})
	end)

	Registry.it("leaves the wheel alone when the write did not reach the engine", function(open)
		for _, outcome in ipairs({ { false, "written" }, { true, "queued" }, { nil, "refused" } }) do
			for _, action in ipairs({ "layer_on", "layer_off" }) do
				local world, remap = open_remap(open)
				world.run(action)
				remap.writes[1].settle(outcome[1], outcome[2])
				eq(remap.layers, {})
				world.expect_line("debug", "did not settle", outcome[2])
			end
		end
	end)

	Registry.it("ignores an entry settled after the exit that followed it", function(open)
		local world, remap = open_remap(open)
		world.run("layer_on")
		world.run("layer_off")
		remap.writes[1].settle(true, "written")
		eq(remap.layers, {}, "the wheel must not enter a layer the user already left")
		world.expect_line("debug", "superseded")
		remap.writes[2].settle(true, "written")
		eq(remap.layers, { false })
	end)

	Registry.it("says when the wheel cannot follow, or the remap layer is missing", function(open)
		for_each_broken(open, SENTINELS, function(world, remap)
			world.run("layer_on")
			remap.writes[1].settle(true, "written")
			world.expect_line("error", "wheel")
		end)
		for index = 1, 2 do
			local world = open_remap(open)
			Registry.set_loader(BRIDGE, Registry.BROKEN[index].loader)
			for _, action in ipairs({ "layer_on", "layer_off", "capsword" }) do
				eq(world.run(action), nil, action)
				world.expect_line("error", "ke_variables")
			end
		end
	end)
end)

helpers.describe("the CapsWord action", function()
	--- A world whose activation was written and is about to settle.
	local function activated(open)
		local world, remap = open_remap(open)
		world.run("capsword")
		eq(written(remap), { "capsword=1" })
		return world, remap, function(ok, reason) remap.writes[1].settle(ok, reason, REVISION) end
	end

	Registry.it("lights CapsLock and starts the delay once written", function(open)
		local world, remap, settle = activated(open)
		eq(remap.capslock, {})
		settle(true, "written")
		eq({ remap.capslock, remap.notes }, { { true }, 1 })
		world.expect_quiet()
		eq(world.log.debug, {})
	end)

	Registry.it("lights nothing when the write failed, the lease left or a newer one came", function(open)
		for _, case in ipairs({
			{ settle = { false, "written" }, words = { "did not settle", "written" } },
			{ settle = { true, "nonzero-exit" }, words = { "did not settle", "nonzero-exit" } },
			{ spoil = function(remap) remap.phase = "paused" end, words = { "lease phase", "paused" } },
			{ spoil = function() package.loaded[LEASE].status = function() error("lease lost", 0) end end,
				words = { "lease phase", "lease lost" } },
			{ spoil = function(remap) remap.revision = REVISION + 1 end, words = { "superseded" } },
			{ spoil = function() package.loaded[BRIDGE].capsword_revision = function() error("gone", 0) end end,
				words = { "superseded" } },
		}) do
			local world, remap, settle = activated(open)
			if case.spoil then case.spoil(remap) end
			settle(table.unpack(case.settle or { true, "written" }))
			eq({ remap.capslock, remap.notes }, { {}, 0 }, case.words[1])
			world.expect_line("debug", table.unpack(case.words))
		end
	end)

	Registry.it("lights nothing without a lease to verify, and says so", function(open)
		for_each_broken(open, LEASE, function(world, remap)
			world.run("capsword")
			remap.writes[1].settle(true, "written", REVISION)
			eq(remap.capslock, {})
			world.expect_line("error", "lease")
		end)
	end)

	Registry.it("says when the inactivity delay cannot start", function(open)
		local world, remap, settle = activated(open)
		Registry.set_loader(WATCHERS, Registry.BROKEN[1].loader)
		settle(true, "written")
		eq(remap.capslock, { true })
		world.expect_line("error", "inactivity delay", "damaged")
	end)

	Registry.it("switches a running CapsWord off, and says when it could not", function(open)
		local world, remap = open_remap(open)
		remap.active, remap.deactivated = true, true
		world.run("capsword")
		world.expect_quiet()
		remap.deactivated = false
		world.run("capsword")
		world.expect_line("error", "could not switch CapsWord off")
		eq(remap.writes, {}, "nothing asks for a new CapsWord")
		for_each_broken(open, WATCHERS, function(broken, running)
			running.active = true
			broken.run("capsword")
			broken.expect_line("error", "cannot switch CapsWord off")
			eq(running.writes, {})
		end)
	end)
end)

helpers.describe("one-shot modifier actions", function()
	local STICKY = {
		sticky_ctrl = "ctrl", sticky_cmd = "cmd", sticky_option = "alt",
		sticky_cmd_shift = "cmd+shift", sticky_cmd_option = "cmd+alt", sticky_cmd_ctrl = "cmd+ctrl",
		sticky_option_shift = "alt+shift", sticky_option_ctrl = "alt+ctrl", sticky_ctrl_shift = "ctrl+shift",
		sticky_cmd_option_shift = "cmd+alt+shift", sticky_cmd_option_ctrl = "cmd+alt+ctrl",
		sticky_cmd_shift_ctrl = "cmd+shift+ctrl", sticky_option_shift_ctrl = "alt+shift+ctrl",
		sticky_hyper = "cmd+alt+shift+ctrl", sticky_altgr = "alt", sticky_altgr_shift = "alt+shift",
	}

	--- @return table world, table armed Every arm asked for, « cmd+shift 2.5 gestures ».
	local function open_sticky(open, timeout_ms)
		local world, armed = open(), {}
		package.loaded["gestures.engine.sticky_modifiers"].toggle = function(mods, seconds, parent)
			armed[#armed + 1] = { table.concat(mods, "+"), seconds, parent }
			return true
		end
		package.loaded[REMAP] = { get_sticky_timeout = function() return timeout_ms end }
		return world, armed
	end

	Registry.it("arm their modifiers for the user's delay, under the asking parent", function(open)
		local world, armed = open_sticky(open, 2500)
		for action, mods in pairs(STICKY) do
			world.run(action)
			world.run(action, Registry.KEYBOARD)
			eq(armed, { { mods, 2.5, "gestures" }, { mods, 2.5, "shortcut_bindings" } }, action)
			armed[1], armed[2] = nil, nil
		end
		world.expect_quiet()
	end)

	Registry.it("arm nothing on a delay nobody set, and name it", function(open)
		for _, value in ipairs({ -1, "soon", 1.5 }) do
			local world, armed = open_sticky(open, value)
			world.run("sticky_cmd")
			eq(armed, {})
			world.expect_line("error", "'" .. tostring(value) .. "'")
		end
	end)

	Registry.it("arm nothing when the remap engine gives no delay", function(open)
		for _, shape in ipairs(Registry.BROKEN) do
			local world, armed = open_sticky(open, 2500)
			Registry.set_loader(REMAP, shape.loader)
			world.run("sticky_cmd")
			eq(armed, {}, shape.name)
			world.expect_line("error", "get_sticky_timeout")
		end
	end)

	Registry.it("arm Shift through the hotstring engine's own one-shot", function(open)
		local world, armed = open_sticky(open, 2500)
		local expander = Registry.install_owner("hotstrings.engine.expander", { "arm_one_shot_shift" })
		eq(world.run("sticky_shift"), expander.answers.arm_one_shot_shift)
		eq({ #expander.calls, armed }, { 1, {} })
	end)
end)
