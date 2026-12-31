--- tests/unit/hotstrings/menu/entries/test_programmable_and_typography.lua

--- ==============================================================================
--- MODULE: Programmable Hotstring And Typography Rows
--- DESCRIPTION:
--- The programmable hotstring submenu and the typing typography group of the
--- macOS menu: what their rows show and what a click leaves in the owners, the
--- saved state and on screen.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local KEYS = "menu.hotstrings.user_code."
local ENABLED = "dynamichotstrings_user_code_enabled"
local SECONDS = "dynamichotstrings_user_code_time_activation_seconds"

-- The source owner of the user's own hotstring file.
local function source_owner()
	local owner = { adopted = {}, restored = 0, reloads = 0, creates = 0, refuse = false }
	function owner.user_code_source_path() return "/virtual/hotstrings.lua" end
	function owner.user_code_problem() return owner.problem end
	function owner.reload_user_code() owner.reloads = owner.reloads + 1 return true end
	function owner.create_user_code_example() owner.creates = owner.creates + 1 return true end
	function owner.user_code_scope_snapshot() return {} end
	function owner.user_code_scope_adopt(_, seconds, enabled)
		owner.adopted[#owner.adopted + 1] = { enabled, seconds }
		return not owner.refuse
	end
	function owner.user_code_scope_restore()
		owner.restored = owner.restored + 1
		return not owner.stuck
	end
	return owner
end

local function with_source(body)
	helpers.with_fresh_modules({ "hotstrings.engine.dynamic", "hotstrings.ui.menu.programmatic_hotstrings",
		"core.process.adapters.shell_runner" }, function()
		Desk.run(function(desk, ctx)
			local owner = source_owner()
			package.loaded["hotstrings.engine.dynamic"] = owner
			desk.keymap.add_group("dynamichotstrings", {})
			local Programmable = require("hotstrings.ui.menu.programmatic_hotstrings")
			local function menu() return Programmable.build(ctx) end
			body(desk, ctx, owner, menu)
		end)
	end)
end

helpers.describe("the programmable hotstring rows", function()
	helpers.it("start from the shipped settings and save the switch", function()
		with_source(function(desk, ctx, owner, menu)
			local Manifest = require("menu.engine.manifest_reader")
			local shipped = Manifest.default_for("hotstrings.dynamic.user_code.enabled")
			local seconds = Manifest.default_for("hotstrings.dynamic.user_code.time_activation_seconds")
			local switch = Rows.get(menu(), KEYS .. "title").menu
			helpers.assert_eq(Rows.get(switch, KEYS .. "title").checked == true, shipped)
			helpers.assert_eq(Rows.click(Rows.get(switch, KEYS .. "title")), true)
			helpers.assert_eq(ctx.state[ENABLED], not shipped)
			helpers.assert_eq(ctx.state[SECONDS], seconds)
			helpers.assert_eq(owner.adopted, { { not shipped, seconds } })
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
		end)
	end)

	helpers.it("keeps the previous settings when they cannot be saved", function()
		for _, failing in ipairs({ "refuses", "throws" }) do
			with_source(function(desk, ctx, owner, menu)
				ctx.state[ENABLED], ctx.state[SECONDS] = true, 2
				if failing == "refuses" then desk.save_answer = false
				else ctx.save_prefs = function() error("disk full", 0) end end
				helpers.assert_eq(Rows.click(Rows.get(Rows.get(menu(), KEYS .. "title").menu, KEYS .. "title")), false)
				helpers.assert_eq({ ctx.state[ENABLED], ctx.state[SECONDS] }, { true, 2 }, failing)
				helpers.assert_eq(owner.restored, 1, "the source owner is put back")
			end)
		end
	end)

	helpers.it("opens the user's file in the text editor", function()
		with_source(function(desk, _, _, menu)
			Rows.click(Rows.get(menu(), KEYS .. "open_source"))
			helpers.assert_eq(desk.runs, { { "/usr/bin/open", { "-e", "/virtual/hotstrings.lua" } } })
		end)
	end)

	helpers.it("names a missing source on its row", function()
		with_source(function(_, _, owner, menu)
			owner.problem = "missing"
			helpers.assert_true(menu()[1].title:find(KEYS .. "problem_missing", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("the programmable hotstring delay", function()
	helpers.it("asks for the delay in milliseconds and saves the typed one", function()
		with_source(function(desk, ctx, owner, menu)
			ctx.state[ENABLED], ctx.state[SECONDS] = true, 2
			local function delay_row()
				return Rows.get(Rows.get(menu(), KEYS .. "title").menu, "hs_config.label_delay")
			end
			desk.answers = { { "3000" }, { cancel = true } }
			helpers.assert_eq(Rows.click(delay_row()), true)
			local prompt = desk.prompts[1]
			helpers.assert_eq(prompt.title, KEYS .. "title")
			helpers.assert_eq(prompt.message, "menu.hotstrings.delay_prompt")
			helpers.assert_eq(prompt.default, "2000")
			helpers.assert_eq({ prompt.ok, prompt.cancel }, { "common.ok", "common.cancel" })
			helpers.assert_eq(ctx.state[SECONDS], 3)
			Rows.click(delay_row())
			helpers.assert_eq(ctx.state[SECONDS], 3, "a canceled prompt changes nothing")
			helpers.assert_eq(#owner.adopted, 1)
		end)
	end)

	helpers.it("says in words why a delay is refused", function()
		with_source(function(desk, ctx, owner, menu)
			ctx.state[ENABLED], ctx.state[SECONDS] = true, 2
			desk.answers = { { "soon" } }
			Rows.click(Rows.get(Rows.get(menu(), KEYS .. "title").menu, "hs_config.label_delay"))
			helpers.assert_eq(desk.alerts[1].title, "dialog.value_check.title")
			helpers.assert_true(desk.alerts[1].message ~= nil and desk.alerts[1].message ~= "")
			helpers.assert_eq(desk.alerts[1].buttons[1], "common.ok")
			helpers.assert_eq(#owner.adopted, 0)
		end)
	end)

	helpers.it("grays its switch while dynamic hotstrings are off", function()
		with_source(function(desk, _, _, menu)
			desk.keymap.groups.dynamichotstrings = false
			local switch = Rows.get(Rows.get(menu(), KEYS .. "title").menu, KEYS .. "title")
			helpers.assert_eq(switch.disabled, true)
		end)
	end)
end)

local function with_typography(body)
	helpers.with_fresh_modules({ "hotstrings.ui.menu.typography_rows",
		"hotstrings.engine.dynamic.typography.typography_settings" }, function()
		Desk.run(function(desk, ctx)
			local applied = {}
			desk.keymap.set_typography_settings = function(settings)
				applied[#applied + 1] = settings
				return not desk.refuse_typography
			end
			local Typography = require("hotstrings.ui.menu.typography_rows")
			local Settings = require("hotstrings.engine.dynamic.typography.typography_settings")
			local Manifest = require("menu.engine.manifest_menu")
			local function items() return Typography.group(ctx, Manifest).items end
			body(desk, ctx, applied, items, Settings)
		end)
	end)
end

-- The first row that is a switch, and the language submenu's parent.
local function switch_row(items) return items[1] end

helpers.describe("the typography group", function()
	helpers.it("saves a switch and publishes it to the engine", function()
		with_typography(function(desk, ctx, applied, items, Settings)
			local name = Settings.LEAVES[1]
			local row = Rows.get(items(), "menu.hotstrings.typography." .. name)
			local before = Settings.current()[name]
			helpers.assert_eq(row.checked == true, before)
			helpers.assert_eq(Rows.click(row), true)
			helpers.assert_eq(ctx.state[Settings.field(name)], not before)
			helpers.assert_eq(applied[1][name], not before)
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
		end)
	end)

	helpers.it("keeps the old value when the save is refused", function()
		with_typography(function(desk, ctx, applied, items, Settings)
			desk.save_answer = false
			ctx.state[Settings.field(Settings.LEAVES[1])] = true
			helpers.assert_eq(Rows.click(switch_row(items())), false)
			helpers.assert_eq(ctx.state[Settings.field(Settings.LEAVES[1])], true)
			helpers.assert_eq({ #applied, desk.redraws }, { 0, 0 })
		end)
	end)

	helpers.it("redraws the saved choice the engine refused", function()
		with_typography(function(desk, _, _, items)
			desk.refuse_typography = true
			helpers.assert_eq(Rows.click(switch_row(items())), false)
			helpers.assert_eq(desk.redraws, 1)
		end)
	end)

	helpers.it("offers one row per language and saves the chosen one", function()
		with_typography(function(_, ctx, applied, items, Settings)
			local Languages = require("hotstrings.engine.languages")
			local Locales, Variants = require("_generated.locale_table"), require("_generated.locale_variants")
			local parent = Rows.get(items(), "menu.hotstrings.typography.language")
			local current = Settings.current().language
			helpers.assert_eq(Rows.title(parent),
				"menu.hotstrings.typography.language: " .. Languages.name(current, Locales))
			local codes = Settings.languages()
			helpers.assert_eq(#Rows.children(parent), #codes)
			local seen = {}
			for index, code in ipairs(codes) do
				helpers.assert_eq(Rows.title(Rows.children(parent)[index]), Languages.label(code, Locales, Variants))
				seen[code] = Rows.title(Rows.children(parent)[index])
				helpers.assert_eq(Rows.children(parent)[index].checked == true, code == current, code)
			end
			helpers.assert_eq(seen["fr-CA"], "🇨🇦 Français (Canada)", "a variant is offered under its own name")
			Rows.click(Rows.children(parent)[#codes])
			helpers.assert_eq(ctx.state.typography_language, codes[#codes])
			helpers.assert_eq(applied[1].language, codes[#codes])
		end)
	end)
end)
