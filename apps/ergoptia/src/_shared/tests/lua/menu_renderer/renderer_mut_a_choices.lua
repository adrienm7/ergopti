--- _shared/tests/lua/menu_renderer/renderer_mut_a_choices.lua

--- ==============================================================================
--- MODULE: Renderer Choice and Command Contract
--- DESCRIPTION:
--- Pins the rows a declared choice, command and checkbox become, their greyed
--- forms with the reason they name, the readiness a retained callback checks
--- again, and the late caption reader of a simple command.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local NONE, answers, with = Fixture.NONE, Fixture.answers, Fixture.with

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local Shared = require("tests.lua.menu_renderer.renderer_mut_a_choice_fixture")
local recorder = Shared.recorder
local item = Shared.item
local check = Shared.check
local build = Shared.build

--- The items of a choice without the actions, which are closures.
--- @param items table
--- @return table
local function drawn(items)
	local out = {}
	for index, item in ipairs(items) do out[index] = with(item, { action = NONE }) end
	return out
end

local function choice(changes, options)
	options = options or {}
	local calls = {}
	local renderer, lines = Fixture.bind({ menu = { with(item, changes) } }, { texts = options.texts })
	local row = renderer.choice_row("menu", "size",
		options.commands or { size = recorder(calls) },
		options.getters or { ["ui.size"] = answers(options.current) })
	return row, lines, calls, renderer
end

local function cases_declared_values()
	h.it("lists every value as a radio item, the current one ticked", function()
		local row, lines, calls, renderer = choice(nil, { current = 2, texts = { Size = "Taille", One = "Un" } })
		h.assert_eq(lines, {})
		h.assert_eq(row.label, "Taille")
		h.assert_nil(row.disabled)
		h.assert_eq(drawn(row.items), { { label = "Un", checked = false, radio = true },
			{ label = "Two", checked = true, radio = true }, { label = "+Three", checked = false, radio = true } })
		h.assert_eq(renderer.row_ref(row), "menu/size")
		h.assert_eq(renderer.row_ref(row.items[1]), "menu/size=1")
		h.assert_eq(renderer.row_ref(row.items[3]), "menu/size=3")
		h.assert_eq(row.items[3].action("ignored"), "ran", "the owner's answer reaches the caller")
		h.assert_eq(calls, { { 3 } })
	end)

	h.it("runs the command it names instead of its own id", function()
		local calls = {}
		local row = choice({ command = "resize" }, { current = 1, commands = { resize = recorder(calls) } })
		row.items[2].action()
		h.assert_eq(calls, { { 2 } })
	end)

	h.it("refuses a declaration without its four parts", function()
		for index, change in ipairs({ { i18n = NONE }, { i18n = 5 }, { path = NONE }, { path = 5 }, { choices = NONE },
			{ choices = {} }, { choices = "text" } }) do
			local row, lines = choice(change)
			h.assert_nil(row, "change " .. index)
			h.assert_eq(lines, { "error|'choice' item in 'menu' needs id, i18n, path and choices — skipped." })
		end
		local renderer, lines = Fixture.bind({ menu = { with(item, { id = NONE }) } })
		h.assert_eq(renderer.build("menu", "Menu", nil, nil, { commands = { mut = print, [""] = print } }), {})
		h.assert_eq(lines, { "error|'choice' item in 'menu' needs id, i18n, path and choices — skipped." })
		local numbered, reported = Fixture.bind({ menu = { with(item, { id = 5 }) } })
		h.assert_eq(numbered.build("menu", "Menu", nil, nil, { commands = { [5] = print } }), {})
		h.assert_eq(reported, { "error|'choice' item in 'menu' needs id, i18n, path and choices — skipped." })
	end)

	h.it("refuses a choice without its command", function()
		local row, lines = choice({ command = "resize" }, { commands = { size = print } })
		h.assert_nil(row)
		h.assert_eq(lines, { "error|No command 'resize' registered for the 'menu.size' choice — skipped." })
		local other, own = choice({ command = 5 }, { commands = { [5] = print } })
		h.assert_nil(other)
		h.assert_eq(own, { "error|No command 'size' registered for the 'menu.size' choice — skipped." })
	end)

	h.it("ticks nothing without a reader and says so", function()
		local row, lines = choice({ show_current_choice = true, i18n = "Size {1}" }, { getters = {} })
		h.assert_eq(row.label, "Size ")
		for _, value in ipairs(row.items) do h.assert_eq(value.checked, false) end
		h.assert_eq(lines, { "error|No getter for the 'ui.size' value of choice 'menu.size' — nothing is ticked." })
	end)

	h.it("answers for a missing row or another type with an error", function()
		local renderer, lines = Fixture.bind({ menu = { { type = "command", id = "go" }, item } })
		h.assert_nil(renderer.choice_row("menu", "absent"))
		h.assert_nil(renderer.choice_row("menu", "go"))
		h.assert_nil(renderer.choice_row("menu", "size"), "no command table is an empty one")
		h.assert_type(renderer.choice_row("menu", "size", { size = print }), "table")
		h.assert_eq(lines, {
			"error|Missing declared choice 'menu.absent' — provider row refused.",
			"error|Missing declared choice 'menu.go' — provider row refused.",
			"error|No command 'size' registered for the 'menu.size' choice — skipped.",
			"error|No getter for the 'ui.size' value of choice 'menu.size' — nothing is ticked.",
		})
	end)
end

local function cases_declared_values_2()
	h.it("shows the current value in the title when declared", function()
		local shown = { show_current_choice = true, i18n = "title" }
		local texts = { title = "Size: {1} / {1}", other = "Size %s", now = "Maintenant", ["common.label_value"] = "{1} → {2}" }
		local function title(changes, current)
			local row, lines = choice(with(shown, changes), { current = current, texts = texts })
			h.assert_eq(lines, {})
			return row.label
		end
		h.assert_eq(title(nil, 2), "Size: Two / Two")
		h.assert_eq(title(nil, 3), "Size: +Three / +Three")
		h.assert_eq(title(nil, 9), "Size: 9 / 9", "an unlisted value shows itself")
		h.assert_eq(title(nil, nil), "Size:  / ")
		h.assert_eq(title({ show_current_choice = "yes" }, 2), "Size: {1} / {1}")
		h.assert_eq(title({ i18n = "other", current_choice_placeholder = "%%s" }, 2), "Size Two")
		h.assert_eq(title({ current_choice_label_value = true }, 2), "Size: {1} / {1} → Two")
		h.assert_eq(title({ current_choice_label_value = "yes" }, 2), "Size: Two / Two")
		h.assert_eq(title({ choices = { { value = 1, label = "A", current_i18n = "now" }, { value = 2, label = "%1" } } }, 1),
			"Size: Maintenant / Maintenant")
		h.assert_eq(title({ choices = { { value = 1, label = "A" }, { value = 2, label = "%1" } } }, 2), "Size: %1 / %1")
	end)

	h.it("closes an open catalogue with a free entry", function()
		local open = { custom_command = "ask", custom_i18n = "Other", show_current_choice = true, i18n = "Size {1}" }
		local asked = {}
		local function free(changes, current)
			local commands = { size = print, ask = recorder(asked) }
			local row, lines = choice(with(open, changes), { current = current, commands = commands,
				texts = { Other = "Autre", unit = "px" } })
			h.assert_eq(lines, {})
			return row
		end
		local row = free(nil, 2)
		h.assert_eq(row.label, "Size Two")
		h.assert_eq(#row.items, 5)
		h.assert_eq(row.items[4], { separator = true })
		h.assert_eq(with(row.items[5], { action = NONE }), { label = "Autre", checked = false, radio = true })
		h.assert_eq(row.items[5].action("ignored"), "ran")
		h.assert_eq(asked, { {} }, "the free entry passes nothing")
		local custom = free({ custom_unit_i18n = "unit" }, 1.5)
		h.assert_eq(custom.label, "Size 1.5 px")
		h.assert_eq(custom.items[5].checked, true)
		h.assert_eq(custom.items[1].checked, false)
		h.assert_eq(free(nil, 12.0).label, "Size 12")
		h.assert_eq(free(nil, 1 / 3).label, "Size 0.333333")
		h.assert_eq(free({ custom_unit_i18n = 5 }, 7).label, "Size 7")
		h.assert_eq(free({ custom_unit_i18n = "unit" }, "wide").label, "Size wide", "only a number takes the unit")
		h.assert_eq(free({ custom_unit_i18n = "unit" }, "wide").items[5].checked, true)
		local unset = free(nil, nil)
		h.assert_eq(unset.items[5].checked, false, "an unread value is no free entry")
		h.assert_eq(unset.label, "Size ")
		h.assert_eq(free({ custom_unit_i18n = "unit" }, 2).label, "Size Two")
	end)

	h.it("refuses a free entry without its command or its label", function()
		for index, case in ipairs({ { { custom_command = "ask", custom_i18n = "Other" }, {}, "ask" },
			{ { custom_command = "ask" }, { ask = print }, "ask" },
			{ { custom_command = 5, custom_i18n = "Other" }, { [5] = print }, "5" } }) do
			local row, lines = choice(case[1], { commands = with({ size = print }, case[2]), current = 1 })
			h.assert_nil(row, "case " .. index)
			h.assert_eq(lines, { "error|No command '" .. case[3]
				.. "' registered for the 'menu.size' free entry — choice skipped." })
		end
	end)
end

local function cases_declared_values_3()
	h.it("greys a choice that is not ready, closed only when it says why", function()
		local gated = { disabled_when = { "ready" } }
		local function ready(changes, value)
			local row, _, _, renderer = choice(with(gated, changes),
				{ getters = { ["ui.size"] = answers(1), ready = answers(value) } })
			return row, renderer
		end
		local open = ready(nil, false)
		h.assert_eq(open.disabled, true)
		h.assert_eq(#open.items, 3, "without a reason it stays navigable")
		h.assert_nil(open.disabled_reason_key)
		local closed, renderer = ready({ disabled_reason_key = "why" }, false)
		h.assert_eq(closed, { label = "Size", disabled = true, disabled_reason_key = "why" })
		h.assert_eq(renderer.row_ref(closed), "menu/size")
		local live = ready({ disabled_reason_key = "why" }, true)
		h.assert_nil(live.disabled)
		h.assert_eq(#live.items, 3)
		h.assert_eq(#ready({ disabled_reason_key = 5 }, false).items, 3)
	end)
end

local command = { type = "command", id = "go", i18n = "Go" }

local function cases_declared_commands_and_checks()
	h.it("supplies the row, its reference and its owner's answer", function()
		local row, lines, calls, renderer = build(command, { texts = { Go = "Aller" } })
		h.assert_eq(with(row, { action = NONE }), { label = "Aller" })
		h.assert_eq({ row.action("a", 2) }, { "ran", "a", 2 })
		h.assert_eq(calls, { { "a", 2 } })
		h.assert_eq(renderer.row_ref(row), "menu/go")
		local ticked, _, ran, owner = build(check)
		h.assert_eq(with(ticked, { action = NONE }), { label = "Go", checked = true })
		h.assert_eq({ ticked.action("b") }, { "ran", "b" })
		h.assert_eq(ran, { { "b" } })
		h.assert_eq(owner.row_ref(ticked), "menu/go")
		h.assert_eq(build(check, { getters = { on = answers(false) } }).checked, false)
		h.assert_eq(lines, {})
	end)

	h.it("runs the command it names", function()
		local calls = {}
		build(with(command, { command = "other" }), { commands = { other = recorder(calls) } }).action(1)
		h.assert_eq(calls, { { 1 } })
		local row, lines = build(with(command, { command = 5 }), { commands = { [5] = print } })
		h.assert_nil(row)
		h.assert_eq(lines, { "warn|No command 'go' registered for 'menu.go' — item skipped." })
	end)

	h.it("refuses a row without its command or its label", function()
		for _, item in ipairs({ command, check }) do
			local row, lines = build(item, { commands = {} })
			h.assert_nil(row)
			h.assert_eq(lines, { "warn|No command 'go' registered for 'menu.go' — item skipped." })
			for _, label in ipairs({ NONE, "", 5 }) do
				local blank, reported = build(with(item, { i18n = label }))
				h.assert_nil(blank)
				h.assert_eq(reported, { "warn|'" .. item.type .. "' item missing id or i18n in 'menu' — skipped." })
			end
		end
		local renderer, lines = Fixture.bind({ menu = { with(command, { id = NONE }) } })
		h.assert_eq(renderer.build("menu", "Menu", nil, nil, { commands = { [""] = print, mut = print } }), {})
		h.assert_eq(lines, { "warn|'command' item missing id or i18n in 'menu' — skipped." })
		local numbered, reported = Fixture.bind({ menu = { with(command, { id = 5 }) } })
		h.assert_eq(numbered.build("menu", "Menu", nil, nil, { commands = { [5] = print } }), {})
		h.assert_eq(reported, { "warn|'command' item missing id or i18n in 'menu' — skipped." })
	end)

	h.it("answers for a missing row or another type with an error", function()
		local renderer, lines = Fixture.bind({ menu = { command, with(check, { id = "tick" }) } })
		h.assert_nil(renderer.command_row("menu", "tick", { tick = print }))
		h.assert_nil(renderer.command_row("menu", "absent"))
		h.assert_nil(renderer.check_row("menu", "go", { go = print }))
		h.assert_nil(renderer.check_row("menu", "absent"))
		h.assert_nil(renderer.command_row("menu", "go"))
		h.assert_nil(renderer.check_row("menu", "tick"))
		h.assert_type(renderer.command_row("menu", "go", { go = print }), "table")
		h.assert_eq(lines, {
			"error|Missing declared command 'menu.tick' — provider row refused.",
			"error|Missing declared command 'menu.absent' — provider row refused.",
			"error|Missing declared checkbox 'menu.go' — provider row refused.",
			"error|Missing declared checkbox 'menu.absent' — provider row refused.",
			"warn|No command 'go' registered for 'menu.go' — item skipped.",
			"warn|No command 'tick' registered for 'menu.tick' — item skipped.",
		})
	end)

	h.it("refuses a malformed literal prefix with its own words", function()
		for _, item in ipairs({ with(command, { label_prefix = 5 }), with(check, { label_prefix = "x" }) }) do
			local row, lines = build(item)
			h.assert_nil(row)
			h.assert_eq(lines, { "error|Invalid literal command prefix — row refused." })
		end
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	h.describe("renderer choices: declared values", cases_declared_values)
	h.describe("renderer choices: declared values", cases_declared_values_2)
	h.describe("renderer choices: declared values", cases_declared_values_3)
	h.describe("renderer choices: declared commands and checks", cases_declared_commands_and_checks)
	require("tests.lua.menu_renderer.renderer_mut_a_commands").register(helpers)
end

return M
