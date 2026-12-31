--- tests/unit/keyboard/tap_hold/test_tap_hold_menu_edges.lua

--- ==============================================================================
--- MODULE: Linux Tap-Holds Submenu, its edges
--- DESCRIPTION:
--- What a retired edit tells the person, every key of a hand, missing manifest
--- rows, the order of the picker lists and the probe before and after its hook
--- is registered.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.tap_hold_menu_fixture")
local T = Fixture.text

local function save_failures(world) return #world.dialogs.errors end

--- The real renderer, except that the rows of `section` are not declared.
local function renderer_without(section)
	local real = require("menu.engine.manifest_menu")
	local double = setmetatable({}, { __index = real })
	double.template_rows = function(key, ...)
		if key == section then return nil end
		return real.template_rows(key, ...)
	end
	return double
end

local function logged(world, level, part)
	for _, line in ipairs(world.lines) do
		if line.level == level and line.text:find(part, 1, true) then return line.text end
	end
	return nil
end

helpers.describe("tap_hold (linux): a retired edit is told as a failed save", function()
	helpers.it("when it is retired while the tap list is built, or before the pick", function()
		local world_ref
		local gestures = { get_action_label = function() world_ref.manager.live = false return "label" end }
		Fixture.with_menu({ actions = { "custom" }, ctx = { gestures = gestures } }, function(world)
			world_ref = world
			Fixture.key_row(world, "tab").menu[3].fn()
			helpers.assert_eq({ save_failures(world), #world.picker.opens }, { 1, 0 })
		end)
		Fixture.with_menu({}, function(world)
			Fixture.key_row(world, "tab").menu[3].fn()
			world.manager.live = false
			world.picker.opens[1].pick("copy")
			helpers.assert_eq(save_failures(world), 1)
		end)
	end)
end)

helpers.describe("tap_hold (linux): the lists and rows of the submenu", function()
	helpers.it("lists a key's tap actions by name, whatever order the engine gives", function()
		local names = { c = "Charlie", a = "Alpha", b = "Bravo" }
		local gestures = { get_action_label = function(id) return names[id] end }
		Fixture.with_menu({ actions = { "c", "a", "b" }, ctx = { gestures = gestures } }, function(world)
			Fixture.key_row(world, "tab").menu[3].fn()
			local labels = {}
			for _, item in ipairs(world.picker.opens[1].spec.items) do labels[#labels + 1] = item.label end
			helpers.assert_eq(labels, { "Alpha", "Bravo", "Charlie" })
		end)
	end)

	helpers.it("lists actions that share one name", function()
		local actions = {}
		for index = 1, 40 do actions[index] = "same" .. index end
		local gestures = { get_action_label = function() return "Same" end }
		Fixture.with_menu({ actions = actions, ctx = { gestures = gestures } }, function(world)
			Fixture.key_row(world, "tab").menu[3].fn()
			helpers.assert_eq(#world.picker.opens[1].spec.items, 40)
		end)
	end)

	helpers.it("names a dance slot's action as the tap rows do", function()
		Fixture.with_menu({ keys = { tab = { tap_action_2 = "copy" } } }, function(world)
			helpers.assert_true(Fixture.find(Fixture.key_row(world, "tab").menu,
				T("menu.tapholds.key_dance_tap", "2", T("sg_actions.copy"))) ~= nil)
		end)
	end)

	helpers.it("ticks the switch with the feature, and lists every key of both hands", function()
		Fixture.with_menu({}, function(world)
			helpers.assert_eq(world.rows[1].checked, true)
			for _, entry in ipairs(require("tap_hold.engine.key_catalog").of_hand(world.manager.key_catalog(), "right")) do
				helpers.assert_true(Fixture.key_row(world, entry.id) ~= nil, entry.id)
			end
		end)
		Fixture.with_menu({ feature = false }, function(world)
			helpers.assert_true(world.rows[1].checked ~= true)
		end)
	end)

	helpers.it("rounds a delay of a whole second to 1000 ms", function()
		Fixture.with_menu({ global_seconds = 1, own_delay = { tab = true },
			keys = { tab = { tap_action = "copy", time_activation_seconds = 1 } } }, function(world)
			helpers.assert_true(Fixture.find(world.rows, T("menu.tapholds.tap_hold_title", "1000 ms")) ~= nil)
			helpers.assert_eq(Fixture.key_row(world, "tab").menu[6].title, T("menu.tapholds.key_tap_delay", "1000 ms"))
			helpers.assert_eq(Fixture.key_row(world, "tab").menu[7].title,
				T("menu.tapholds.key_tap_delay_use_global", "1000 ms"))
			Fixture.find(world.rows, T("menu.tapholds.tap_hold_title", "1000 ms")).fn()
			helpers.assert_eq(world.dialogs.prompts[1].default, "1000")
		end)
	end)

	helpers.it("offers the shipped global delay in milliseconds, whatever it is", function()
		Fixture.with_menu({ doubles = { ["tap_hold.engine.loader"] = { GLOBAL_DEFAULT_SECONDS = 1 } } }, function(world)
			Fixture.find(world.rows, T("menu.tapholds.tap_hold_title", "200 ms")).fn()
			helpers.assert_eq(world.dialogs.prompts[1].message, T("menu.tapholds.tap_hold_dialog_prompt", 1000))
		end)
	end)
end)

helpers.describe("tap_hold (linux): rows the manifest does not declare", function()
	helpers.it("builds no parent row when the absent row is not declared", function()
		for _, declared in ipairs({ false, { {}, {} } }) do
			local double = setmetatable({ template_rows = function() return declared or nil end },
				{ __index = require("menu.engine.manifest_menu") })
			Fixture.replacing({ ["menu.engine.manifest_menu"] = double }, function()
				helpers.assert_nil(require("tap_hold.ui.menu_tap_holds").build({}))
			end)
		end
	end)

	helpers.it("leaves a key out when its rows are not declared", function()
		Fixture.with_menu({ doubles = { ["menu.engine.manifest_menu"] = renderer_without("tap_hold_key_rows") } },
			function(world)
				local name = require("platform.input.keycodes.key_names").label("tab", "linux",
					require("core.i18n.engine.i18n").get)
				helpers.assert_nil(Fixture.find(world.rows, name .. "  :  "))
			end)
	end)

	helpers.it("says which rows are missing when the Copilot reason is not declared", function()
		local logger, lines = Fixture.logger()
		Fixture.replacing({ ["core.logger.engine.shim"] = logger }, function()
			-- The renderer is bound under this logger, so its refusals are read here.
			local renderer = require("menu.engine.manifest_menu")
			local template_rows = renderer.template_rows
			renderer.template_rows = function(key, ...)
				if key == "tap_hold_copilot_rows" then return nil end
				return template_rows(key, ...)
			end
			require("tap_hold.ui.menu_tap_holds").build({ tap_holds = Fixture.manager() })
			local message = "the Linux Copilot key reason rows are not declared"
			local line
			for _, entry in ipairs(lines) do
				if entry.text:find(message, 1, true) then line = entry.text end
			end
			helpers.assert_true(line ~= nil, "the refusal is logged")
			helpers.assert_nil(line:find("menu_tap_holds.lua:%d+: " .. message), "as the module words it")
		end)
	end)

	helpers.it("refuses a dance slot row the manifest does not declare", function()
		local double = setmetatable({ command_row = function() return nil end },
			{ __index = require("menu.engine.manifest_menu") })
		Fixture.replacing({ ["menu.engine.manifest_menu"] = double }, function()
			local manager = Fixture.manager()
			local ok, failure = pcall(require("tap_hold.ui.dance_rows").build,
				{ manager = manager }, { id = "tab" }, {}, false)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("the tap-dance slot rows are not declared", 1, true) ~= nil,
				tostring(failure))
		end)
	end)

	helpers.it("lists the dance picker's actions as actions, even when they share one name", function()
		local actions = {}
		for index = 1, 40 do actions[index] = "same" .. index end
		Fixture.with_menu({ actions = actions, ctx = { gestures = { get_action_label = function() return "Same" end } } },
			function(world)
				Fixture.find(Fixture.key_row(world, "tab").menu, T("menu.tapholds.key_dance_tap", "2", "—")).fn()
				local items = world.picker.opens[1].spec.items
				helpers.assert_eq({ #items, items[1].type }, { 40, "action" })
			end)
	end)

	helpers.it("logs the Reload asked for", function()
		Fixture.with_menu({ remap = false, ctx = { on_reload = function() return true end } }, function(world)
			Fixture.find(world.rows, T("menu.global.reload")).fn()
			helpers.assert_true(logged(world, "info", "Reload requested") ~= nil)
		end)
	end)
end)

helpers.describe("tap_hold (linux): the remap probe without a hook", function()
	--- Runs body over a fresh probe.
	local function with_probe(body)
		local Capabilities = require("menu.engine.capabilities")
		local Capability = require("tap_hold.ui.remap_capability")
		Capabilities._reset_for_test()
		Capability._reset_for_test()
		local ok, err = pcall(body, Capability)
		Capabilities._reset_for_test()
		Capability._reset_for_test()
		if not ok then error(err, 0) end
	end

	helpers.it("never rebuilds before a hook is registered, or once it is forgotten", function()
		with_probe(function(Capability)
			local rebuilds = 0
			local function rebuild() rebuilds = rebuilds + 1 end
			helpers.assert_eq(Capability.poll(rebuild), false)
			local running = true
			Capability.register({ isRunning = function() return running end, get_mode = function() return "intercept" end },
				{ is_initialized = function() return true end })
			running = false
			Capability._reset_for_test()
			helpers.assert_eq(Capability.poll(rebuild), false)
			helpers.assert_eq(rebuilds, 0)
		end)
	end)

	helpers.it("notes a change while there is no tray to rebuild yet", function()
		with_probe(function(Capability)
			local running = true
			Capability.register({ isRunning = function() return running end, get_mode = function() return "intercept" end },
				{ is_initialized = function() return true end })
			running = false
			helpers.assert_eq(Capability.poll(nil), true)
		end)
	end)

	helpers.it("blames the caller for a hook it cannot read", function()
		with_probe(function(Capability)
			local ok, failure = pcall(function()
				Capability.register({}, { is_initialized = function() return true end })
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("test_tap_hold_menu_edges.lua:", 1, true) ~= nil, tostring(failure))
		end)
	end)
end)
