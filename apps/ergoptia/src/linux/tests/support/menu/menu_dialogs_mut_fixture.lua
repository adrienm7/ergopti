--- tests/support/menu/menu_dialogs_mut_fixture.lua

--- ==============================================================================
--- MODULE: Menu Dialog Commands And Parameterized Bindings (Linux) Fixtures
--- DESCRIPTION:
--- Doubles shared by the menu dialogs mutation tests.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")

local ABSENT = doubles.ABSENT

local LOG = "menu.ui.builder.dialogs"

--- Loads the dialogs over doubles; world records what each port received.
--- @param world table Scripted answers, filled in place.
--- @param body function (Dialogs, world, lines)
local function with_dialogs(world, body)
	local logger, lines = doubles.logger()
	world.commands, world.modals, world.prompted, world.offered, world.templates = {}, 0, {}, {}, {}
	local modules = {
		["core.logger.engine.shim"] = logger,
		["core.ui.engine.window_titles"] = { compose = function(title) return "W " .. tostring(title) end },
		["core.ui.ui.modal"] = { run = function(fn)
			world.modals = world.modals + 1
			world.in_modal = true
			local a, b, c, d, e = fn()
			world.in_modal = false
			return a, b, c, d, e
		end },
		["core.ui.ui.native_dialog"] = {
			EXIT_CANCELLED = 1,
			command = function() return "HOST" end,
			plain_markup = function(text) return "m(" .. tostring(text) .. ")" end,
			exit_code = function(status, how, code)
				world.exit_args = { status, how, code }
				return world.exit_code
			end,
		},
		["core.ui.ui.text_prompt"] = {
			ask_async = function(...)
				world.ask_async = { n = select("#", ...), ... }
				return "opened"
			end,
			await = function(title, text, initial)
				world.prompted[#world.prompted + 1] = { title, text, initial }
				if world.suspend then
					world.co = coroutine.running()
					return coroutine.yield()
				end
				return world.typed
			end,
			run = function(fn)
				if world.run_fails then return false, "raised" end
				local co = coroutine.create(fn)
				local ok, result = coroutine.resume(co)
				if not ok then return false, result end
				if coroutine.status(co) == "dead" then return true, result end
				return true, true
			end,
		},
		["keyboard.engine.setting_editors"] = { offer = function(ref, pick)
			world.offered[#world.offered + 1] = { ref, pick }
		end },
		["menu.engine.manifest_menu"] = world.manifest or {
			template_rows = function(menu, commands, getters, lists)
				world.templates[#world.templates + 1] = { menu = menu, commands = commands, getters = getters, lists = lists }
				return world.template_answer
			end,
		},
		["core.process.adapters.shell_runner"] = {
			exec_checked = function(command)
				world.commands[#world.commands + 1] = command
				return (table.unpack or unpack)(world.exec)
			end,
		},
		["diagnostics.engine.adapter_errors"] = { COMMAND_EXITED_NONZERO = "nonzero" },
	}
	doubles.with_modules(modules, function()
		doubles.with_fields(os, { execute = function(command)
			world.commands[#world.commands + 1] = command
			world.executed_in_modal = world.in_modal
			return (table.unpack or unpack)(world.status)
		end }, function()
			doubles.with_fields(_G, { i18n_safe = function(key) return world.texts and world.texts[key] or key end }, function()
				body(helpers.fresh_module("menu.ui.builder.dialogs"), world, lines)
			end)
		end)
	end)
end

--- A gesture catalogue whose action takes one parameter kind.
local function gestures(spec)
	local world = { validated = {} }
	world.api = {
		get_action_parameter_spec = function() return spec end,
		validate_action_parameter = function(action, value)
			world.validated[#world.validated + 1] = action .. "=" .. tostring(value)
			return value ~= "bad"
		end,
		get_action_parameter_error = function(action) return "wrong " .. action end,
		get_action_parameter = function(binding, action) return binding .. "/" .. action end,
		get_action_parameter_prompt = function(action) return "say " .. action end,
		get_action_label = function(action) return "L:" .. action end,
	}
	return world
end

--- Runs one assignment with the program transaction and pickers doubled. The
--- value is collected by the real editor module, over doubled dialogs.
--- @param world table Dialog world; `pending`, `applied`, `apply_result`.
local function with_assign(world, body)
	world.applied = {}
	local transaction = {
		pending = function() return world.pending end,
		apply = function(...)
			world.applied[#world.applied + 1] = { n = select("#", ...), ... }
			return world.apply_result ~= false
		end,
	}
	doubles.with_modules({
		["settings.engine.preferences.program_binding_transaction"] = transaction,
		["apps.ui.chooser"] = { pick = function(shell, prompt)
			world.chooser = { shell, prompt }
			return world.app, world.app_why
		end },
		["shortcuts.ui.user_action_editor"] = ABSENT,
		["core.ui.ui.choice_prompt"] = {},
		["core.i18n.engine.i18n"] = { get = function(key) return world.texts and world.texts[key] or key end },
		["ai.ui.vision_parameter_prompt"] = { ask = function(title, prior)
			world.vision = { title, prior }
			return "model-x"
		end },
		["menu.ui.command"] = { ask = function(title, prompt, prior)
			world.menu_ask = { title, prompt, prior }
			return "top/open"
		end },
	}, function()
		with_dialogs(world, function(...)
			require("shortcuts.ui.user_action_editor").ask = function(...)
				world.editor = { n = select("#", ...), ... }
				return "edited"
			end
			body(...)
		end)
	end)
end

--- One assignment; returns the result and how often assign ran.
local function assign(Dialogs, catalogue, ctx, extra, on_done)
	local assigned = 0
	local result = Dialogs.assign_parameterized_action(ctx or {}, catalogue.api, "swipe", "act",
		function() assigned = assigned + 1; return extra and extra.assign_result end, extra and extra.picked, on_done)
	return result, assigned
end

--- Runs the body with the picker, catalogue and paths doubled.
local function with_picker(world, body)
	world.path = "/c/config.toml"
	world.opened = {}
	local picker = { open = function(options, confirm)
		world.opened[#world.opened + 1] = { options = options, confirm = confirm }
		return "picker-opened"
	end }
	local catalogue = {
		get_picker_items = function() return { "all" } end,
		get_picker_parameter_fields = function(items, binding)
			world.fields = { items, binding }
			return { send_vocabulary = "sv", parameter_strings = "ps", prompt_choices = "pc", vision_choices = "vc",
				language_choices = "lc", default_count = 4, edit_current_label = "edit" }
		end,
	}
	doubles.with_modules({
		["shortcuts.ui.action_picker.bridge"] = world.picker or picker,
		["gestures.engine.manager"] = catalogue,
		["settings.engine.paths"] = { config = function(name) world.asked_config = name; return world.path .. ":" .. name end },
	}, function() with_dialogs(world, body) end)
end

local M = {}
M.ABSENT = ABSENT
M.LOG = LOG
M.EDITOR_LOG = "shortcuts.ui.user_action_editor"
M.with_dialogs = with_dialogs
M.gestures = gestures
M.with_assign = with_assign
M.assign = assign
M.with_picker = with_picker

return M
