--- tests/unit/gestures/engine/config/test_manager_lifecycle_guards.lua

--- ==============================================================================
--- MODULE: Gesture Manager Lifecycle Guards
--- DESCRIPTION:
--- Ownership taken while a gesture is being delivered, receipts and leases that
--- outlive their transaction, a reader that stops or never finishes starting,
--- and the manifest's own say on whether gestures start switched on.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local HOLDS = "gestures.engine.click_hold"
local READER = "platform.input.evdev_reader"
local FINDER = "gestures.adapters.touchpad_finder"
local TRACKER = "gestures.engine.incremental_tracker"
local MANIFEST = "menu.engine.manifest_reader"
local CATALOGUE = "_generated.action_catalogue"

local function yes() return true end
local function nothing() end

--- A click-hold port recording toggles, whose retirement runs `port.on_retire`.
local function holds()
	local port = { toggled = {}, all_released = true }
	function port.toggle(button, binding)
		port.toggled[#port.toggled + 1] = button .. " " .. binding
		return true
	end
	function port.capture_binding_retirement()
		return function() if port.on_retire then port.on_retire() end end
	end
	function port.release_all() return port.all_released end
	function port.capture_retirement() return nothing end
	port.pump, port.holding, port.retire_binding = nothing, nothing, nothing
	return port
end

--- Runs a case with gestures enabled over a recording click-hold port.
local function enabled(options, body)
	local port = holds()
	World.run({ modules = { [HOLDS] = { new = function() return port end } },
		late = { [READER] = { TOUCHPAD = "t", close = yes } }, init = options.init },
	function(world)
		world.M._test_begin_reading({})
		helpers.assert_true(world.M.enable())
		body(world.M, port, world)
	end)
end

helpers.describe("gestures: a click toggle meets a change taken while it is delivered", function()
	local TAKERS = {
		["a scoped change"] = function(manager) assert(manager.capture_scope_click_retirement()) end,
		["a parameter transaction"] = function(manager) assert(manager.acquire_parameter_configuration({})) end,
	}
	for owner, take in pairs(TAKERS) do
		for action, button in pairs({ left_click_toggle = "1", right_click_toggle = "3" }) do
			helpers.it("holds nothing for " .. action .. " once " .. owner .. " began", function()
				local manager, armed
				local function paused()
					if armed then
						armed = false
						take(manager)
					end
					return false
				end
				enabled({ init = { is_paused = paused } }, function(loaded, port)
					manager = loaded
					assert(manager.set_action("tap_3", action))
					local tap = { fingers = 3, tap = true }
					helpers.assert_eq(manager.dispatch_gesture(tap), true)
					armed = true
					helpers.assert_eq(manager.dispatch_gesture(tap), false)
					helpers.assert_eq(port.toggled, { button .. " tap_3" })
				end)
			end)
		end
	end
end)

helpers.describe("gestures: ownership that outlives its transaction", function()
	helpers.it("leaves a newer scoped change in place when an older one finishes", function()
		enabled({}, function(manager, port)
			assert(manager.set_action("tap_3", "left_click_toggle"))
			local finish = manager.capture_scope_click_retirement()
			local newer
			port.on_retire = function()
				port.on_retire = nil
				finish(false)
				newer = manager.capture_scope_click_retirement()
			end
			local state = assert(manager.capture_scope_state())
			state.actions.tap_3 = "none"
			assert(manager.apply_scope_state_provisional(state))
			finish(true)
			helpers.assert_true(newer ~= nil, "the retirement started a newer change")
			helpers.assert_eq(manager.set_action("tap_4", "enter"), false, "still owned by the newer one")
			newer(false)
			helpers.assert_eq(manager.set_action("tap_4", "enter"), true)
		end)
	end)

	helpers.it("expires a delivery guard taken while parameters were held", function()
		World.run({}, function(world)
			local owner = {}
			assert(world.M.acquire_parameter_configuration(owner))
			local current = world.M.capture_parameter_delivery_guard()
			assert(world.M.release_parameter_configuration(owner))
			helpers.assert_eq(current(), false)
		end)
	end)

	helpers.it("seals no click receipt after its lease was released", function()
		World.run({}, function(world)
			local owner = {}
			assert(world.M.acquire_parameter_configuration(owner))
			local receipt = assert(world.M.capture_click_configuration(owner, "tap_2"))
			assert(world.M.release_parameter_configuration(owner))
			helpers.assert_eq(world.M.seal_click_configuration(owner, receipt), false)
		end)
	end)

	helpers.it("judges no document for a token that holds nothing", function()
		World.run({}, function(world)
			local asked = 0
			local matches = world.M.parameter_configuration_matches({},
				{ gesture_parameters = { tap_3__open_url = "https://example.org" } },
				function() asked = asked + 1; return true end)
			helpers.assert_eq(matches, false)
			helpers.assert_eq(asked, 0)
		end)
	end)

	helpers.it("refuses a scope state that does not say whether gestures are on", function()
		World.run({}, function(world)
			local state = assert(world.M.capture_scope_state())
			state.enabled = nil
			helpers.assert_eq(world.M.apply_scope_state(state), false)
			helpers.assert_eq(world.M.is_enabled(), false)
		end)
	end)

	helpers.it("does not acknowledge a stop whose clicks are still held", function()
		enabled({}, function(manager, port)
			local state = assert(manager.capture_scope_state())
			state.enabled, state.reading = false, false
			port.all_released = false
			helpers.assert_eq(manager.apply_scope_state(state), false)
			helpers.assert_eq(manager.is_enabled(), true)
		end)
	end)
end)

helpers.describe("gestures: the reader's own lifetime", function()
	helpers.it("lets go of its decoder and its tracker once stopped", function()
		local held = setmetatable({}, { __mode = "v" })
		World.run({
			modules = { [TRACKER] = { new = function()
				local tracker = {}
				held.tracker = tracker
				return tracker
			end } },
			late = { [READER] = { TOUCHPAD = "t", close = yes } },
		}, function(world)
			(function()
				local decoder = {}
				held.decoder = decoder
				world.M._test_begin_reading(decoder, 10, 10)
			end)()
			assert(world.M.stop_reading())
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(held.decoder)
			helpers.assert_nil(held.tracker)
		end)
	end)

	helpers.it("drains nothing from a reader that failed while starting", function()
		local drained = 0
		local touchpad = { path = "/dev/input/event9", name = "pad", max_fingers = 5 }
		World.run({ late = {
			[FINDER] = { find = function() return touchpad end, read_resolution = function() return 10, 10 end },
			[READER] = {
				TOUCHPAD = "t",
				open = yes,
				abs_info = function() error("ioctl refused") end,
				mt_slot_values = nothing,
				drain = function() drained = drained + 1; return 1 end,
			},
		} }, function(world)
			helpers.assert_eq(pcall(world.M.start_reading), false)
			helpers.assert_eq(world.M.pump(), 0)
			helpers.assert_eq(drained, 0)
		end)
	end)

	helpers.it("names the one slot a touchpad cannot count far enough for", function()
		local catalogue = {}
		for key, value in pairs(require(CATALOGUE)) do catalogue[key] = value end
		catalogue.slots = { single = { "tap_2", "tap_5" }, axis = { "swipe_3_horiz" } }
		local touchpad = { path = "/dev/input/event9", name = "pad", max_fingers = 4 }
		World.run({ modules = { [CATALOGUE] = catalogue }, late = {
			[FINDER] = { find = function() return touchpad end, read_resolution = nothing, read_axes = nothing },
			[READER] = { TOUCHPAD = "t", open = yes },
		} }, function(world)
			helpers.assert_eq(world.M.start_reading(), true)
			helpers.assert_eq(World.count(world, "info", "1 of 3 gesture slot(s) can never fire: tap_5"), 1)
		end)
	end)

	helpers.it("starts switched on when the manifest says so and nothing else does", function()
		local manifest = require(MANIFEST)
		local switched_on = setmetatable({ default_for = function(path)
			if path == "gestures.enabled" then return true end
			return manifest.default_for(path)
		end }, { __index = manifest })
		World.run({ modules = { [MANIFEST] = switched_on }, no_init = true }, function(world)
			world.M._test_begin_reading({})
			world.M.init({ persist = false })
			helpers.assert_eq(world.M.is_enabled(), true)
		end)
	end)
end)
