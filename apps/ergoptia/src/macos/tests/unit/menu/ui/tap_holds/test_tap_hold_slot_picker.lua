--- tests/unit/menu/ui/tap_holds/test_tap_hold_slot_picker.lua

--- ==============================================================================
--- MODULE: What A Tap-Hold Slot Picker Offers
--- DESCRIPTION:
--- The list one slot's picker opens with, the picks it accepts, and the list of
--- every tap for a key of a keyboard set apart.
--- ==============================================================================

local helpers = require("tests.helpers")

local function action(id, category, extra)
	local entry = { id = id, label = "label " .. id, category = category }
	for key, value in pairs(extra or {}) do entry[key] = value end
	return entry
end

local function heading(text) return { type = "heading", level = 1, text = text } end
local function item(id, label) return { type = "action", id = id, label = label or ("label " .. id) } end

--- Runs `body` over the real slot picker with its neighbors doubled.
local function run(body)
	return helpers.with_stub_scope({ "tap_hold.ui.slot_picker", "core.logger.engine.logger", "core.i18n.engine.i18n",
		"tap_hold.engine.file", "shortcuts.engine.actions.every_action", "layouts.ui.menu.keyboard_slots",
		"gestures.engine", "shortcuts.ui.menu.utils", "shortcuts.ui.action_picker" }, function()
		local world = { opened = {}, logs = {}, log_names = {}, result = true }
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(name, message, ...)
				world.logs[#world.logs + 1] = level .. " " .. string.format(message, ...)
				world.log_names[#world.log_names + 1] = name
			end
		end })
		-- Loaded before the other doubles: the loader resets some neighbors it knows.
		local picker = helpers.load_with_stubs("tap_hold.ui.slot_picker", {})
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
		package.loaded["shortcuts.ui.action_picker"] = { open = function(options, on_confirm)
			world.opened[#world.opened + 1] = { options = options, confirm = on_confirm }
			return world.result
		end }
		package.loaded["tap_hold.engine.file"] = { context = function()
			return { hs_of_action = { refused_mine = "mine_here", refused_listed = "cut" },
				shared_of_action = { ke_copy = "copy", ke_theirs = "refused_theirs", mine_here = "refused_mine" } }
		end }
		local gestures = { get_action_parameter_spec = function() return nil end }
		package.loaded["gestures.engine"] = gestures
		package.loaded["layouts.ui.menu.keyboard_slots"] = { build_action_items = function(given)
			assert(given == gestures)
			return { heading("Shared"), item("cut", "Cut"), item("copy", "Copy"),
				{ type = "action", id = "grayed", label = "Grayed", disabled = true } }
		end }
		package.loaded["shortcuts.ui.menu.utils"] = { picker_parameter_fields = function(_, items)
			-- As the real one does for an action whose requirement is absent.
			for _, listed in ipairs(items) do
				if listed.id == "copy" then listed.disabled = world.copy_unavailable end
			end
		end }
		package.loaded["shortcuts.engine.actions.every_action"] = {
			grey_valued = function() end,
			complete = function(items, driver, _, replace)
				assert(driver == "hs")
				local complete = {}
				for index, value in ipairs(items) do complete[index] = value end
				for _, id in ipairs({ "refused_mine", "refused_theirs", "refused_listed" }) do
					local replacement = replace(id)
					if replacement == nil then replacement = { type = "action", id = id, label = id, disabled = true } end
					if replacement then complete[#complete + 1] = replacement end
				end
				return complete
			end,
		}
		world.karabiner = { AVAILABLE_ACTIONS = {
			action("none", "Special"),
			action("plain", ""),
			action("cut", "Edit"),
			action("ke_copy", "Edit"),
			action("mine_here", "Own"),
			action("os_one", "Keys"),
			action("os_two", "Keys"),
			action("ke_theirs", "Gone"),
			action("shift", "Mods", { holdable = true, tappable = false }),
		} }
		world.picker = picker
		body(world)
	end)
end

helpers.describe("every tap for a key of a keyboard set apart", function()
	local function open(world, target)
		local picked = {}
		helpers.assert_eq(world.picker.pick_tap(world.karabiner, target, function(id)
			picked[#picked + 1] = id
			return "saved " .. id
		end), true)
		return world.opened[1], picked
	end

	helpers.it("lists the shared actions, then only the engine's own under their headings", function()
		run(function(world)
			local opened = open(world, { suffix = "Tab", current = "cut", named = "copy" })
			helpers.assert_eq(opened.options.presentation_id, "tap_hold_action")
			helpers.assert_eq(opened.options.presentation_suffix, "Tab")
			helpers.assert_eq(opened.options.current, "copy", "the file's name, when the list holds it")
			helpers.assert_eq(opened.options.items, {
				heading("Shared"), item("cut", "Cut"), item("copy", "Copy"),
				{ type = "action", id = "grayed", label = "Grayed", disabled = true },
				item("mine_here", "sg_actions.refused_mine"),
				{ type = "action", id = "refused_theirs", label = "refused_theirs", disabled = true },
				item("plain"), heading("Keys"), item("os_one"), item("os_two"),
			})
		end)
	end)

	helpers.it("marks the catalogue's id when the list has no action under the file's name", function()
		run(function(world)
			local opened = open(world, { suffix = "Tab", current = "os_one", named = "unlisted_name" })
			helpers.assert_eq(opened.options.current, "os_one")
		end)
	end)

	helpers.it("refuses an action whose requirement is absent", function()
		run(function(world)
			world.copy_unavailable = true
			local opened, picked = open(world, { suffix = "Tab", current = "cut", named = "cut" })
			helpers.assert_eq(opened.options.items[3], { type = "action", id = "copy", label = "Copy", disabled = true })
			helpers.assert_eq(opened.confirm("copy"), false)
			helpers.assert_eq(picked, {})
		end)
	end)

	helpers.it("saves only what the list offers enabled, and none", function()
		run(function(world)
			local opened, picked = open(world, { suffix = "Tab", current = "cut", named = "cut" })
			for _, refused in ipairs({ "grayed", "refused_theirs", "shift", "ke_copy", "unknown" }) do
				helpers.assert_eq(opened.confirm(refused), false, refused)
			end
			helpers.assert_eq(opened.confirm(nil), false)
			helpers.assert_eq(picked, {})
			for _, id in ipairs({ "none", "cut", "os_two" }) do
				helpers.assert_eq(opened.confirm(id), "saved " .. id)
			end
			helpers.assert_eq(picked, { "none", "cut", "os_two" })
		end)
	end)

	helpers.it("says when the picker did not open", function()
		run(function(world)
			world.result = "yes"
			helpers.assert_eq(world.picker.pick_tap(world.karabiner, { current = "cut", named = "cut" },
				function() end), false)
		end)
	end)

	helpers.it("lists the engine's actions when the engine has no catalogue", function()
		run(function(world)
			world.karabiner.AVAILABLE_ACTIONS = nil
			local opened = open(world, { suffix = "Tab", current = "cut", named = "cut" })
			helpers.assert_eq(#opened.options.items, 6)
		end)
	end)
end)

helpers.describe("one slot's picker", function()
	local function open(world, target)
		return world.picker.open(world.karabiner, target, function(mutate) return mutate() end)
	end

	local function target(extra)
		local value = { slot = "tap", id = "tab", presentation_id = "tap_hold_action", suffix = "Tab",
			getter = "get_tap_action", setter = "set_tap_action" }
		for key, entry in pairs(extra or {}) do value[key] = entry end
		return value
	end

	helpers.it("logs what it opens on", function()
		run(function(world)
			world.karabiner.get_tap_action = function() return "cut" end
			helpers.assert_eq(open(world, target()), true)
			helpers.assert_eq(world.logs, { "debug Opening the set_tap_action action picker for 'tab' (current='cut')." })
			helpers.assert_eq(world.log_names, { "menu.tap_holds.picker" })
		end)
	end)

	for name, getter in pairs({ ["that raises"] = function() error("unreadable", 0) end,
		["that answers no text"] = function() return false end }) do
		helpers.it("marks none for a binding " .. name, function()
			run(function(world)
				world.karabiner.get_tap_action = getter
				open(world, target())
				helpers.assert_eq(world.opened[1].options.current, "none")
			end)
		end)
	end

	helpers.it("writes a dance slot under its field", function()
		run(function(world)
			local writes = {}
			world.karabiner.get_dance_slot = function(id, field) return id == "tab" and field == "tap_2" and "cut" or nil end
			world.karabiner.set_dance_slot = function(...) writes[#writes + 1] = { ... }; return true end
			open(world, target({ getter = "get_dance_slot", setter = "set_dance_slot", field = "tap_2" }))
			helpers.assert_eq(world.opened[1].options.current, "cut")
			helpers.assert_eq(world.opened[1].confirm("os_one"), true)
			helpers.assert_eq(writes, { { "tab", "tap_2", "os_one" } })
		end)
	end)

	helpers.it("logs a pick the slot does not offer", function()
		run(function(world)
			world.karabiner.get_tap_action = function() return "cut" end
			open(world, target())
			helpers.assert_eq(world.opened[1].confirm("shift"), false)
			helpers.assert_eq(world.logs[2], "error The tap slot of 'tab' does not offer the picked action 'shift'.")
		end)
	end)

	helpers.it("logs a picker that did not open", function()
		run(function(world)
			world.karabiner.get_tap_action = function() return "cut" end
			world.result = nil
			helpers.assert_eq(open(world, target()), false)
			helpers.assert_eq(world.logs[2], "error The set_tap_action action picker of 'tab' did not open.")
		end)
	end)

	helpers.it("offers no chord an action no chord runs", function()
		run(function(world)
			local refused = next(require("tap_hold.engine.key_combinations").CHORD_REFUSED_EVERYWHERE)
			world.karabiner.AVAILABLE_ACTIONS = { action(refused, "Mods"), action("cut", "Edit") }
			world.karabiner.get_combo_combo_action = function() return "none" end
			open(world, target({ slot = "combo", getter = "get_combo_combo_action" }))
			helpers.assert_eq(world.opened[1].options.items, { heading("Edit"), item("cut") })
		end)
	end)
end)
