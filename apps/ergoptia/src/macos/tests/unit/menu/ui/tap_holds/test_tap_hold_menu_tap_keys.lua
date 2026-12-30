--- tests/unit/menu/ui/tap_holds/test_tap_hold_menu_tap_keys.lua

--- ==============================================================================
--- MODULE: The Number-Row Tap Key Rows
--- DESCRIPTION:
--- What a tap key's row shows, what its picker opens with, and how a pick is
--- bound: at once, or after its value is asked, with every refusal logged.
--- ==============================================================================

local helpers = require("tests.helpers")

local NEIGHBORS = { "shortcuts.engine.actions.parameter_label", "core.i18n.engine.i18n",
	"core.i18n.engine.label_value", "core.logger.engine.logger", "core.timing.engine.deferred_work",
	"layouts.adapters.input_source_broker", "shortcuts.ui.action_picker", "shortcuts.ui.menu.utils",
	"layouts.ui.menu.keyboard_slots", "shortcuts.engine.tap_keys", "keyboard.engine.setting_editors",
	"shortcuts.engine.bindings", "tap_hold.ui.menu_tap_keys" }

--- Runs `body` over the real rows module, every neighbor recorded.
local function run(body)
	return helpers.with_stub_scope(NEIGHBORS, function()
		local world = { logs = {}, log_names = {}, actions = { left = "none", right = "cut" }, set_ok = true, reconcile = true,
			opened = {}, refreshes = 0, deferred = {}, prompts = {}, offers = {}, sets = {}, source = "fr",
			names = { left = "²", right = "$" }, subscribed = {}, subscribe_ok = true }
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(name, message, ...)
				world.logs[#world.logs + 1] = level .. " " .. string.format(message, ...)
				world.log_names[#world.log_names + 1] = name
			end
		end })
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
		package.loaded["core.i18n.engine.label_value"] = { compose = function(_, label, value) return label .. "=" .. value end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, work, label)
			world.deferred[#world.deferred + 1] = { delay = delay, work = work, label = label }
			return "scheduled"
		end }
		package.loaded["layouts.adapters.input_source_broker"] = { subscribe = function(id, callback)
			world.subscribed[#world.subscribed + 1] = { id = id, callback = callback }
			return world.subscribe_ok
		end }
		package.loaded["shortcuts.ui.action_picker"] = { open = function(options, on_confirm)
			world.opened[#world.opened + 1] = { options = options, confirm = on_confirm }
		end }
		package.loaded["shortcuts.ui.menu.utils"] = {
			picker_parameter_fields = function(_, items, binding)
				world.fields_for = { items = items, binding = binding }
				return { send_vocabulary = "v", parameter_strings = "s", prompt_choices = "p", default_count = 3,
					vision_choices = "i", language_choices = "l", edit_current_label = "e" }
			end,
			prompt_action_parameter = function(_, binding, action, spec, picked, publication, commit)
				world.prompts[#world.prompts + 1] = { binding = binding, action = action, spec = spec, picked = picked,
					publication = publication, commit = commit }
				return world.committed
			end,
		}
		package.loaded["layouts.ui.menu.keyboard_slots"] = { build_action_items = function() return { "the items" } end }
		package.loaded["shortcuts.engine.tap_keys"] = {
			ensure_loaded = function(assignable) world.ensured = assignable end,
			keys = function() return { { id = "left" }, { id = "right" } } end,
			display_name = function(id) return world.names[id] end,
			get_action = function(id) return world.actions[id] end,
			binding_id = function(id) return "tap_key__" .. id end,
			set_action = function(id, action, assignable, on_error, observer)
				world.sets[#world.sets + 1] = { id, action, assignable, on_error, observer }
				if world.set_ok then world.actions[id] = action end
				return world.set_ok
			end,
		}
		package.loaded["keyboard.engine.setting_editors"] = { offer = function(ref, open)
			world.offers[#world.offers + 1] = { ref = ref, open = open }
		end }
		package.loaded["shortcuts.engine.bindings"] = { reconcile_tap_keys = function() return world.reconcile end }
		local source_id = hs.keycodes.currentSourceID
		hs.keycodes.currentSourceID = function()
			if world.source == nil then error("no source", 0) end
			return world.source
		end
		world.rows_module = require("tap_hold.ui.menu_tap_keys")
		world.gestures = {
			is_assignable = function() return true end,
			get_action_label = function(action) return "label " .. action end,
			get_action_parameter_spec = function(action) return action == "typed" and "text" or nil end,
		}
		world.ctx = { gestures = world.gestures, commit_program_parameter = "commit port",
			updateMenu = function() world.refreshes = world.refreshes + 1 end }
		local ok, err = pcall(body, world)
		hs.keycodes.currentSourceID = source_id
		if not ok then error(err, 0) end
	end)
end

local function rows(world, disabled) return world.rows_module.provide_rows(world.ctx, disabled) end

--- Opens the first key's picker and picks.
local function pick(world, action_id, picked)
	rows(world)[1].action()
	return world.opened[#world.opened].confirm(action_id, picked)
end

local function logged(world, line)
	for _, text in ipairs(world.logs) do
		if text == line then return true end
	end
	return false
end

helpers.describe("the tap key rows", function()
	helpers.it("name each key by what it types, then its action, grayed on demand", function()
		run(function(world)
			local built = rows(world)
			helpers.assert_eq({ built[1].label, built[2].label },
				{ "²=menu.shortcuts.tap_keys.unassigned", "$=label cut" })
			helpers.assert_nil(built[1].disabled)
			helpers.assert_eq(rows(world, true)[1].disabled, true)
			helpers.assert_eq(world.ensured, world.gestures.is_assignable)
		end)
	end)

	helpers.it("offer each key's picker under its own reference", function()
		run(function(world)
			rows(world)
			helpers.assert_eq(world.offers[2].ref, { family = "tap_key", id = "right" })
			world.offers[2].open()
			local options = world.opened[1].options
			helpers.assert_eq(options.title, "$")
			helpers.assert_eq(options.current, "cut")
			helpers.assert_eq(options.items, { "the items" })
			helpers.assert_eq(world.fields_for.binding, "tap_key__right")
			helpers.assert_eq({ options.send_vocabulary, options.parameter_strings, options.prompt_choices,
				options.default_count, options.vision_choices, options.language_choices, options.edit_current_label },
				{ "v", "s", "p", 3, "i", "l", "e" })
		end)
	end)

	for _, registry in ipairs({ { name = "no registry" },
		{ name = "no assignment check", value = { get_action_label = function() end } },
		{ name = "no labels", value = { is_assignable = function() end } } }) do
		helpers.it("are not listed with " .. registry.name .. ", and the log says so", function()
			run(function(world)
				world.ctx.gestures = registry.value
				helpers.assert_eq(rows(world), {})
				helpers.assert_true(logged(world, "error The gesture registry is unavailable — the tap keys cannot be listed."))
				helpers.assert_eq(world.subscribed, {})
			end)
		end)
	end
end)

helpers.describe("a tap key's pick", function()
	helpers.it("is bound at once, dispatched and shown", function()
		run(function(world)
			helpers.assert_eq(pick(world, "copy"), true)
			helpers.assert_eq(world.sets[1], { "left", "copy", world.gestures.is_assignable })
			helpers.assert_eq(world.refreshes, 1)
		end)
	end)

	helpers.it("is ignored when the picker gives no id", function()
		run(function(world)
			helpers.assert_nil(pick(world, nil))
			helpers.assert_eq(world.sets, {})
		end)
	end)

	helpers.it("needs no refresh callback", function()
		run(function(world)
			world.ctx.updateMenu = nil
			helpers.assert_eq(pick(world, "copy"), true)
		end)
	end)

	for _, refusal in ipairs({ { field = "set_ok", line = "error Tap key edit refused for 'left'." },
		{ field = "reconcile", line = "error Tap key dispatcher reconciliation refused for 'left'." } }) do
		helpers.it("reports a refused " .. refusal.field .. " and keeps the menu", function()
			run(function(world)
				world[refusal.field] = false
				helpers.assert_eq(pick(world, "copy"), false)
				helpers.assert_true(logged(world, refusal.line))
				helpers.assert_eq(world.refreshes, 0)
			end)
		end)
	end

	helpers.it("that takes a value is asked after the picker, then published as this key's binding", function()
		run(function(world)
			helpers.assert_eq(pick(world, "typed", "collected"), "scheduled")
			helpers.assert_eq(world.sets, {}, "nothing is bound before the value is stored")
			local deferred = world.deferred[1]
			helpers.assert_eq(deferred.delay, require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"))
			helpers.assert_eq(deferred.label, "menu_tap_keys.action_parameter")
			world.committed = false
			helpers.assert_eq(deferred.work(), false)
			helpers.assert_eq(world.refreshes, 0)
			world.committed = true
			helpers.assert_eq(deferred.work(), true)
			helpers.assert_eq(world.refreshes, 1)
			local prompt = world.prompts[1]
			helpers.assert_eq({ prompt.binding, prompt.action, prompt.spec, prompt.picked, prompt.commit },
				{ "tap_key__left", "typed", "text", "collected", "commit port" })
			helpers.assert_eq(prompt.publication.publishes_assignment, true)
			helpers.assert_eq(prompt.publication.section, require("settings.engine.keys").KEY.SHORTCUTS_TAP_KEYS)
			helpers.assert_eq(prompt.publication.key, "left")
			world.ctx.updateMenu = nil
			helpers.assert_eq(deferred.work(), true)
		end)
	end)

	helpers.it("with a value applies and restores through the binding and its dispatcher", function()
		run(function(world)
			pick(world, "typed")
			world.deferred[1].work()
			local publication = world.prompts[1].publication
			helpers.assert_eq(publication.apply("on error", "observer"), true)
			helpers.assert_eq(world.sets[1],
				{ "left", "typed", world.gestures.is_assignable, "on error", "observer" })
			helpers.assert_eq(publication.read(), "typed")
			helpers.assert_eq(publication.restore("none", "on error", "observer"), true)
			helpers.assert_eq(world.sets[2],
				{ "left", "none", world.gestures.is_assignable, "on error", "observer" })
			for _, step in ipairs({ publication.apply, function() return publication.restore("none") end }) do
				world.set_ok, world.reconcile = false, true
				helpers.assert_eq(step(), false)
				world.set_ok, world.reconcile = true, false
				helpers.assert_eq(step(), false)
			end
		end)
	end)
end)

helpers.describe("the tap key names following the input source", function()
	helpers.it("subscribe once and say so", function()
		run(function(world)
			rows(world); rows(world)
			helpers.assert_eq(#world.subscribed, 1)
			helpers.assert_eq(world.subscribed[1].id, "menu.tap_keys")
			helpers.assert_true(logged(world, "start Watching input-source changes for the tap-key names…"))
			helpers.assert_true(logged(world, "success Watching input-source changes for the tap-key names."))
			helpers.assert_eq(world.log_names, { "menu.tap_keys", "menu.tap_keys" })
		end)
	end)

	helpers.it("say a refused watch and ask again on the next build", function()
		run(function(world)
			world.subscribe_ok = false
			rows(world); rows(world)
			helpers.assert_eq(#world.subscribed, 2)
			helpers.assert_true(logged(world,
				"error Input-source watch refused — tap-key names refresh on the next menu build only."))
		end)
	end)

	helpers.it("rebuild only when what they show changes, even when the source cannot be read", function()
		run(function(world)
			rows(world)
			local notify = world.subscribed[1].callback
			notify()
			helpers.assert_eq(world.refreshes, 0)
			helpers.assert_true(logged(world, "debug Input-source notification without a visible change — menu kept."))
			world.source = nil
			notify()
			helpers.assert_eq(world.refreshes, 1)
			rows(world)
			notify()
			helpers.assert_eq(world.refreshes, 1)
			world.names.left = "@"
			notify()
			helpers.assert_eq(world.refreshes, 2)
		end)
	end)

	helpers.it("rebuild when a character moves from one key to its neighbor", function()
		run(function(world)
			world.names = { left = "ab", right = "c" }
			rows(world)
			world.names = { left = "a", right = "bc" }
			world.subscribed[1].callback()
			helpers.assert_eq(world.refreshes, 1)
		end)
	end)

	helpers.it("do nothing without a rebuild function", function()
		run(function(world)
			world.ctx.updateMenu = nil
			rows(world)
			world.source = "other"
			world.subscribed[1].callback()
			helpers.assert_eq(world.refreshes, 0)
		end)
	end)
end)
