--- tests/unit/hotstrings/ui/test_programmable_menu.lua

--- ==============================================================================
--- MODULE: Programmable Hotstring Menu Ports Test (Linux driver)
--- DESCRIPTION:
--- The native ports behind the personal-script rows: what each row does to the
--- runtime and the saved preferences, and that a runtime replaced since the menu
--- was drawn is never driven by its old rows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")

local KEYS = require("settings.engine.keys").KEY
local ENABLED = KEYS.HOTSTRINGS_DYNAMIC_USER_CODE_ENABLED
local TIME = KEYS.HOTSTRINGS_DYNAMIC_USER_CODE_TIME_ACTIVATION_SECONDS
local SOURCE = "/home/someone/my hotstrings.lua"

--- A runtime that records what it was asked.
local function runtime(world)
	local native = { enabled = true, answer = true, adopted = {} }
	native.is_enabled = function()
		if world.on_is_enabled then world.on_is_enabled() end
		return native.enabled
	end
	native.user_code_source_path = function() return SOURCE end
	native.user_code_problem = function() return world.problem end
	native.reload_user_code = function() world.calls[#world.calls + 1] = "reload"; return native.answer end
	native.create_user_code_example = function() world.calls[#world.calls + 1] = "create"; return native.answer end
	native.user_code_scope_snapshot = function() return { revision = 1 } end
	native.user_code_scope_adopt = function(_, seconds, enabled)
		native.adopted[#native.adopted + 1] = { enabled, seconds }
		if world.on_adopt then world.on_adopt() end
		return true
	end
	native.user_code_scope_restore = function()
		world.calls[#world.calls + 1] = "restore"
		return world.restores
	end
	return native
end

--- The doubles of the menu's collaborators.
local function doubles(world)
	return {
		["hotstrings.engine.matcher.preferences"] = {
			get = function(key) return world.saved[key] end,
			set_many = function(values)
				world.writes[#world.writes + 1] = values
				return world.save_answer
			end,
		},
		["core.process.adapters.shell_runner"] = {
			quote = function(text) return "<" .. text .. ">" end,
			run = function(command) world.commands[#world.commands + 1] = command; return world.run_answer end,
		},
		["core.ui.ui.text_prompt"] = {
			ask_async = function(...)
				world.prompt = { ... }
				return world.prompt_opens
			end,
		},
		["menu.ui.builder.dialogs"] = {
			show_error = function(message, title) world.errors[#world.errors + 1] = { message, title } end,
		},
	}
end

--- Draws the menu over a recording runtime, then runs `body` with its rows.
local function with_menu(body, setup)
	local world = { calls = {}, writes = {}, commands = {}, errors = {}, changes = 0, save_answer = true,
		run_answer = true, restores = true, prompt_opens = true, saved = { [ENABLED] = false, [TIME] = 0.5 } }
	Seams.with_modules(doubles(world), function()
		world.native = runtime(world)
		world.ctx = { dyn_hotstrings = world.native, on_menu_changed = function() world.changes = world.changes + 1 end }
		if setup then setup(world) end
		helpers.with_available_programs({ ["xdg-open"] = true }, function()
			local rows = helpers.load_module("hotstrings.ui.menu.programmatic_hotstrings").build(world.ctx)
			world.rows = rows
			world.feature, world.open, world.reload, world.create = rows[1], rows[2], rows[3], rows[4]
			world.toggle, world.delay = rows[1].menu[1], rows[1].menu[2]
			body(world)
		end)
	end)
end

local I18n = require("core.i18n.engine.i18n")

helpers.describe("programmable menu: what the rows show", function()
	helpers.it("shows the saved switch, the delay and the runtime's problem", function()
		with_menu(function(world)
			helpers.assert_eq(world.feature.checked, false)
			helpers.assert_true(world.delay.title:find("500", 1, true) ~= nil, world.delay.title)
			helpers.assert_true(world.toggle.disabled ~= true)
			helpers.assert_eq(world.feature.title, I18n.get("menu.hotstrings.user_code.title"))
		end)
		with_menu(function(world)
			helpers.assert_true(world.feature.title:find(I18n.get("menu.hotstrings.user_code.problem_missing"), 1, true) ~= nil)
			helpers.assert_eq(world.open.disabled, true)
		end, function(world) world.problem = "missing" end)
	end)

	helpers.it("greys the controls when the runtime is off or answers loosely", function()
		for _, answer in ipairs({ false, "yes" }) do
			with_menu(function(world)
				helpers.assert_eq(world.toggle.disabled, true)
				helpers.assert_eq(world.delay.disabled, true)
			end, function(world) world.native.enabled = answer end)
		end
	end)
end)

helpers.describe("programmable menu: source actions", function()
	helpers.it("opens the source in the background with the desktop opener", function()
		with_menu(function(world)
			helpers.assert_eq(world.open.fn(), true)
			local opener = require("core.process.engine.system_commands").path("xdg-open")
			helpers.assert_eq(world.commands, { opener .. " <" .. SOURCE .. "> >/dev/null 2>&1 &" })
			helpers.assert_eq(world.changes, 1)
			world.run_answer = "started"
			helpers.assert_eq(world.open.fn(), false, "only a confirmed launch counts")
		end)
	end)

	helpers.it("reloads and creates through the runtime and reports its refusal", function()
		with_menu(function(world)
			helpers.assert_eq(world.reload.fn(), true)
			helpers.assert_eq(world.create.fn(), true)
			helpers.assert_eq(world.calls, { "reload", "create" })
			world.native.answer = "done"
			helpers.assert_eq(world.reload.fn(), false)
			helpers.assert_eq(world.create.fn(), false)
		end)
	end)

	helpers.it("drives nothing once the runtime was replaced", function()
		with_menu(function(world)
			world.ctx.dyn_hotstrings = runtime(world)
			for _, row in ipairs({ world.open, world.reload, world.create, world.toggle }) do
				helpers.assert_eq(row.fn(), false)
			end
			helpers.assert_eq({ #world.commands, #world.calls, #world.writes, #world.native.adopted }, { 0, 0, 0, 0 })
		end)
	end)

	helpers.it("redraws through the menu's callback when it has one", function()
		with_menu(function(world)
			world.ctx.on_menu_changed = nil
			helpers.assert_eq(world.reload.fn(), true)
			world.ctx.on_menu_changed = "not a function"
			helpers.assert_eq(world.reload.fn(), true)
			helpers.assert_eq(world.changes, 0)
		end)
	end)
end)

helpers.describe("programmable menu: saving the switch", function()
	helpers.it("arms the runtime and saves both values", function()
		with_menu(function(world)
			helpers.assert_eq(world.toggle.fn(), true)
			helpers.assert_eq(world.native.adopted, { { true, 0.5 } })
			helpers.assert_eq(world.writes, { { [ENABLED] = true, [TIME] = 0.5 } })
			helpers.assert_eq({ world.changes, #world.calls }, { 1, 0 })
		end)
	end)

	helpers.it("restores the runtime when the save is not confirmed", function()
		with_menu(function(world)
			world.save_answer = "saved"
			local lines = Seams.logs(function() helpers.assert_eq(world.toggle.fn(), false) end)
			helpers.assert_eq(world.calls, { "restore" })
			helpers.assert_eq(#Seams.level(lines, "error"), 0)
		end)
	end)

	helpers.it("says so when the runtime could not be put back", function()
		with_menu(function(world)
			world.save_answer, world.restores = false, false
			local lines = Seams.logs(function() helpers.assert_eq(world.toggle.fn(), false) end)
			helpers.assert_eq(#Seams.level(lines, "error"), 1)
		end)
	end)

	helpers.it("does not arm a runtime replaced while its state was read", function()
		with_menu(function(world)
			world.on_is_enabled = function() world.ctx.dyn_hotstrings = runtime(world) end
			helpers.assert_eq(world.toggle.fn(), false)
			helpers.assert_eq({ #world.native.adopted, #world.writes }, { 0, 0 })
		end)
	end)

	helpers.it("does not save for a runtime replaced while it was being armed", function()
		with_menu(function(world)
			world.on_adopt = function() world.ctx.dyn_hotstrings = runtime(world) end
			helpers.assert_eq(world.toggle.fn(), false)
			helpers.assert_eq(#world.writes, 0)
			helpers.assert_eq(world.calls, { "restore" })
		end)
	end)
end)

helpers.describe("programmable menu: typing a delay", function()
	helpers.it("asks without blocking, prefilled with the saved milliseconds", function()
		with_menu(function(world)
			helpers.assert_eq(world.delay.fn(), true)
			local title, question, prefill, secret, extra, answer = unpack(world.prompt, 1, 6)
			helpers.assert_eq({ title, question }, { I18n.get("menu.hotstrings.user_code.title"),
				I18n.get("menu.hotstrings.delay_prompt") })
			helpers.assert_eq({ prefill, secret }, { "500", false })
			helpers.assert_nil(extra)
			helpers.assert_eq(answer("250"), true)
			helpers.assert_eq(world.writes, { { [ENABLED] = false, [TIME] = 0.25 } })
		end)
		with_menu(function(world)
			world.prompt_opens = false
			helpers.assert_eq(world.delay.fn(), false)
		end)
	end)

	helpers.it("explains a delay it refuses, and logs it", function()
		with_menu(function(world)
			world.delay.fn()
			local lines = Seams.logs(function() helpers.assert_eq(world.prompt[6]("soon"), false) end)
			helpers.assert_eq(Seams.level(lines, "warn"), { "Typed activation delay refused." })
			helpers.assert_eq(#world.errors, 1)
			helpers.assert_true(world.errors[1][1] ~= "")
			helpers.assert_eq(world.errors[1][2], I18n.get("dialog.value_check.title"))
			helpers.assert_eq(#world.writes, 0)
		end)
	end)
end)
