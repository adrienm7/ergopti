--- tests/unit/menu/ui/shortcuts/test_menu_declared_owners.lua

--- ==============================================================================
--- MODULE: Shortcuts Submenu — Declared Commands, Counts and Providers
--- DESCRIPTION:
--- What shortcuts/ui/menu/shortcuts.lua hands the renderer for each declared
--- row: the address editor, the script chords' group, the counts in the group
--- titles, the windows it opens, the personal and keep-awake groups, the
--- extensions' shortcuts and the named phase of each stage.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.shortcuts.menu_desk")
local ConfigKeys = require("settings._generated.keys")

local COMMAND = ConfigKeys.COMMAND
local case, logged = Desk.case, Desk.logged
local OK = "T:button.ok"

--- The submenu's captured render arguments.
local function built(world)
	Desk.build(world)
	return Desk.root(world)
end

--- The « edit the address » row heading the Ctrl group.
local function address_row(world)
	built(world).providers.keyboard_slots()
	return world.slots.leading.secondary_[1]
end

--- A script control with two slots.
local function script_control(world)
	world.ctx.script_control = {
		SCRIPT_BINDING_PREFIX = "script__",
		script_chord_slots = function() return { { id = "one" }, { id = "two" } } end,
		script_chord_holder = function() return "right_option" end,
	}
	return world.ctx.script_control
end

--- The script chords' group as the renderer would build it.
local function script_group(world)
	built(world).groups.script_control()
	return world.built.script_control_group
end

helpers.describe("the Shortcuts address editor", function()
	case("heads the Ctrl group and publishes the typed address", function(world)
		local typed
		world.ctx.commit_chatgpt_url = function(url) typed = url; return true end
		local row = address_row(world)
		helpers.assert_eq(row.label, "T:menu.shortcuts.chatgpt_url_item")
		helpers.assert_nil(row.disabled)
		world.answers = { { OK, "https://new.test/?q=" } }
		row.action()
		helpers.assert_eq(typed, "https://new.test/?q=")
		helpers.assert_eq(world.updates, 1)
		helpers.assert_eq(world.prompts[1], { kind = "text", "T:dialog.shortcuts.chatgpt_title",
			"T:dialog.shortcuts.chatgpt_prompt", "https://typed.test", OK, "T:button.cancel" })
	end)

	case("names what an address needs when the typed one is refused", function(world)
		local commits = 0
		world.ctx.commit_chatgpt_url = function() commits = commits + 1; return true end
		world.answers = { { OK, "not an address" } }
		helpers.assert_eq(address_row(world).action(), false)
		helpers.assert_eq(commits, 0)
		helpers.assert_eq(#world.alerts, 1)
		helpers.assert_eq(world.alerts[1][1], "T:dialog.value_check.title")
		helpers.assert_eq(world.alerts[1][3], OK)
		helpers.assert_true(logged(world, "warn", "Typed ChatGPT URL refused"))
	end)

	for name, answer in pairs({
		["cancelled"] = { "T:button.cancel", "https://new.test" },
		["left empty"] = { OK, "" },
		["without text"] = { OK },
		["broken"] = { raise = "no window" },
	}) do
		case("publishes nothing when the prompt is " .. name, function(world)
			world.ctx.commit_chatgpt_url = function() error("must not commit") end
			world.answers = { answer }
			address_row(world).action()
			helpers.assert_eq(world.updates, 0)
			helpers.assert_eq(#world.alerts, 0)
		end)
	end

	case("refuses without a committing owner or a confirmed commit", function(world)
		world.answers = { { OK, "https://new.test" }, { OK, "https://new.test" } }
		helpers.assert_eq(address_row(world).action(), false)
		world.ctx.commit_chatgpt_url = function() return "yes" end
		helpers.assert_eq(address_row(world).action(), false)
		helpers.assert_eq(world.updates, 0)
	end)

	case("draws no submenu without the editor's frame", function(world)
		world.missing_frame = "shortcut_chatgpt_editor_frame"
		helpers.assert_nil(Desk.build(world))
		helpers.assert_nil(world.built.shortcuts_menu)
	end)

	case("grays the slot rows while Shortcuts is off, never the tap keys", function(world)
		local rows = built(world).providers
		helpers.assert_eq(rows.keyboard_slots(), { "slot rows" })
		helpers.assert_nil(world.slots.disabled)
		helpers.assert_true(world.slots.ctx == world.ctx)
		world.state.shortcuts = false
		built(world).providers.keyboard_slots()
		helpers.assert_eq(world.slots.disabled, true)
		helpers.assert_eq(built(world).providers.tap_keys(), { "tap rows" })
		helpers.assert_nil(world.tap_rows.disabled)
		helpers.assert_true(world.tap_rows.ctx == world.ctx)
	end)
end)

helpers.describe("the script chords' group", function()
	case("is skipped, with a warning, without script control", function(world)
		for _, control in ipairs({ false, { SCRIPT_BINDING_PREFIX = "x" } }) do
			world.ctx.script_control = control or nil
			helpers.assert_nil(script_group(world))
			helpers.assert_true(logged(world, "warn", "Script control absent"))
		end
	end)

	case("draws one row per slot, naming its chord and its action", function(world)
		local control = script_control(world)
		world.state.script_control_shortcuts = { one = "open_url" }
		local bindings = {}
		world.ctx.gestures = {
			get_action_label = function(action) return "label " .. action end,
			get_action_parameter = function() end,
		}
		local group = script_group(world)
		local rows = group.providers.script_control_shortcuts()
		helpers.assert_eq(rows[1].label, "right_option+one → label open_url @script__one")
		helpers.assert_eq(rows[2].label, "right_option+two → label none @nil")
		helpers.assert_eq(group.category, "Shortcuts")
		helpers.assert_true(group.ctx.state == world.state and group.ctx.updateMenu == world.ctx.updateMenu,
			"the group renders over the menu's own context")
		rows[1].action()
		helpers.assert_eq(world.picked, { world.ctx, control, "one", "right_option+one" })
		helpers.assert_eq(world.offered[1].setting, { family = "script", slot = "one" })
		world.picked = nil
		world.offered[2].open()
		helpers.assert_eq(world.picked[3], "two")
		helpers.assert_true(bindings ~= nil)
	end)

	case("reads no parameter without a gesture reader or a binding prefix", function(world)
		local control = script_control(world)
		world.state.script_control_shortcuts = { one = "open_url", two = "#Heading" }
		world.ctx.gestures = { get_action_label = function(action) return "label " .. action end }
		local rows = script_group(world).providers.script_control_shortcuts()
		helpers.assert_eq(rows[1].label, "right_option+one → label open_url @nil")
		helpers.assert_eq(rows[2].label, "right_option+two → Heading")
		control.SCRIPT_BINDING_PREFIX = nil
		world.ctx.gestures.get_action_parameter = function() end
		rows = script_group(world).providers.script_control_shortcuts()
		helpers.assert_eq(rows[1].label, "right_option+one → label open_url @nil")
		world.ctx.gestures = nil
		rows = script_group(world).providers.script_control_shortcuts()
		helpers.assert_eq(rows[1].label, "right_option+one → open_url")
	end)

	case("switches, restores and clears through the menu's owners", function(world)
		script_control(world)
		local scopes, commits = {}, 0
		world.ctx.commit_script_chords = function() commits = commits + 1; return true end
		world.ctx.apply_script_chords_scope = function(mode) scopes[#scopes + 1] = mode; return true end
		local commands = script_group(world).ctx.commands
		helpers.assert_eq(commands[COMMAND.SCRIPT_CONTROL_TOGGLE](), true)
		helpers.assert_eq({ commits, world.updates }, { 1, 1 })
		helpers.assert_eq(commands[COMMAND.SCOPE_RESTORE](), true)
		helpers.assert_eq(commands[COMMAND.SCOPE_CLEAR](), true)
		helpers.assert_eq(scopes, { "recommended", "clear" })
		world.ctx.apply_script_chords_scope = function() return "yes" end
		commands = script_group(world).ctx.commands
		helpers.assert_eq(commands[COMMAND.SCOPE_RESTORE](), false)
		helpers.assert_eq(commands[COMMAND.SCOPE_CLEAR](), false)
	end)
end)

helpers.describe("the script chords' group (2)", function()
	case("refuses a row whose owner is missing or refuses", function(world)
		script_control(world)
		local commands = script_group(world).ctx.commands
		for _, id in ipairs({ COMMAND.SCRIPT_CONTROL_TOGGLE, COMMAND.SCOPE_RESTORE, COMMAND.SCOPE_CLEAR }) do
			helpers.assert_eq(commands[id](), false)
		end
		world.ctx.commit_script_chords = function() return false end
		helpers.assert_eq(script_group(world).ctx.commands[COMMAND.SCRIPT_CONTROL_TOGGLE](), false)
		helpers.assert_eq(world.updates, 0)
	end)

	case("ticks its title from the switch and keeps the menu's other getters", function(world)
		script_control(world)
		world.ctx.state_getters = { other = function() return 1 end }
		local getters = script_group(world).ctx.state_getters
		helpers.assert_eq(getters.script_control_enabled(), true)
		helpers.assert_true(getters.other == world.ctx.state_getters.other)
		world.state.script_control_enabled = "yes"
		helpers.assert_eq(script_group(world).ctx.state_getters.script_control_enabled(), false)
		helpers.assert_eq(built(world).ctx.state_getters.script_control_enabled(), false)
		world.state.script_control_enabled = true
		helpers.assert_eq(built(world).ctx.state_getters.script_control_enabled(), true)
	end)

	case("counts the slots that hold an action", function(world)
		local function total() return built(world).ctx.state_getters.script_control_total() end
		helpers.assert_eq(total(), 0)
		world.ctx.script_control = {}
		helpers.assert_eq(total(), 0)
		script_control(world)
		helpers.assert_eq(total(), 0)
		world.state.script_control_shortcuts = { one = "open_url", two = "none" }
		helpers.assert_eq(total(), 1)
		world.state.script_control_shortcuts = nil
		helpers.assert_eq(total(), 0)
	end)
end)
