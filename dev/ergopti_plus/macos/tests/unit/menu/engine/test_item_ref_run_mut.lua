--- tests/unit/menu/engine/test_item_ref_run_mut.lua

--- ==============================================================================
--- MODULE: Menu Item Reference Run
--- DESCRIPTION:
--- The second half of the item reference suite: finding and running built rows,
--- the picker tree and execution.
--- ==============================================================================

local helpers = require("tests.helpers")

local Ref = require("menu.engine.item_ref")

-- The macOS harness installs the real timing registry on demand; Linux loads it itself.
if helpers.provide_timings then helpers.provide_timings() end

-- ===================================
-- ===================================
-- ======= 3/ Running ================
-- ===================================
-- ===================================

local function tag_of(row) return row.tag end

local function resolved(fields)
	local base = { available = true, key = "m/r", ref = { menu_key = "m", row = "r" }, type = "command" }
	for key, value in pairs(fields or {}) do base[key] = value end
	return base
end

local function row(fields)
	local calls = { count = 0 }
	local base = { tag = "m/r", fn = function() calls.count = calls.count + 1; return "done" end }
	for key, value in pairs(fields or {}) do base[key] = value end
	return base, calls
end

helpers.describe("menu item ref: finding and running built rows", function()
	helpers.it("finds tagged rows depth first and survives cycles", function()
		local inner = { tag = "k", title = "inner" }
		local first = { tag = "k", title = "first", menu = { inner } }
		local cycle = {}
		cycle[1] = { title = "loop", menu = cycle }
		local found = Ref.find_rows({ "junk", 5, first, { menu = cycle }, { tag = "other" } }, tag_of, "k")
		helpers.assert_eq(#found, 2)
		helpers.assert_true(found[1] == first and found[2] == inner)
		helpers.assert_eq(Ref.find_rows(nil, tag_of, "k"), {})
	end)

	helpers.it("refuses an unavailable reference with its reason", function()
		local built, calls = row()
		helpers.assert_eq(Ref.run({ built }, tag_of, resolved({ available = false, reason_key = "why" })),
			{ status = "refused", reason_key = "why" })
		helpers.assert_eq(calls.count, 0)
	end)

	helpers.it("runs the single row and returns its result", function()
		local built, calls = row()
		helpers.assert_eq(Ref.run({ built }, tag_of, resolved()), { status = "ran", result = "done" })
		helpers.assert_eq(calls.count, 1)
	end)

	helpers.it("refuses an absent or repeated row", function()
		helpers.assert_eq(Ref.run({}, tag_of, resolved()),
			{ status = "refused", reason_key = "menu_command.refused.not_shown" })
		local one, calls = row()
		local two = row()
		helpers.assert_eq(Ref.run({ one, two }, tag_of, resolved()),
			{ status = "refused", reason_key = "menu_command.refused.per_entry" })
		helpers.assert_eq(calls.count, 0)
	end)

	helpers.it("refuses a greyed or actionless row with its tooltip when it has one", function()
		local built, calls = row({ disabled = true, tooltip = "Because" })
		helpers.assert_eq(Ref.run({ built }, tag_of, resolved()), { status = "refused", reason_text = "Because" })
		helpers.assert_eq(calls.count, 0)
		built = row({ disabled = true })
		helpers.assert_eq(Ref.run({ built }, tag_of, resolved()),
			{ status = "refused", reason_key = "menu_command.refused.greyed" })
		built = row({ disabled = true, tooltip = "" })
		helpers.assert_eq(Ref.run({ built }, tag_of, resolved()),
			{ status = "refused", reason_key = "menu_command.refused.greyed" })
		built = row({ disabled = true, tooltip = 9 })
		helpers.assert_eq(Ref.run({ built }, tag_of, resolved()),
			{ status = "refused", reason_key = "menu_command.refused.greyed" })
		helpers.assert_eq(Ref.run({ { tag = "m/r" } }, tag_of, resolved()),
			{ status = "refused", reason_key = "menu_command.refused.greyed" })
	end)

	helpers.it("does nothing when the switch already shows the asked state", function()
		for _, case in ipairs({ { "on", true }, { "off", false } }) do
			local built, calls = row({ checked = case[2] })
			helpers.assert_eq(Ref.run({ built }, tag_of, resolved({ type = "check", mode = case[1] })),
				{ status = "already" })
			helpers.assert_eq(calls.count, 0)
		end
		for _, case in ipairs({ { "on", false }, { "off", true }, { "toggle", true }, { "toggle", false } }) do
			local built, calls = row({ checked = case[2] })
			helpers.assert_eq(Ref.run({ built }, tag_of, resolved({ type = "check", mode = case[1] })).status, "ran")
			helpers.assert_eq(calls.count, 1, case[1])
		end
		-- macOS draws an unticked row without a tick field: it is off.
		local built, calls = row()
		helpers.assert_eq(Ref.run({ built }, tag_of, resolved({ type = "check", mode = "off" })).status, "already")
		helpers.assert_eq(calls.count, 0)
		helpers.assert_eq(Ref.run({ built }, tag_of, resolved({ type = "check", mode = "on" })).status, "ran")
		helpers.assert_eq(calls.count, 1)
	end)
end)

helpers.describe("menu item ref: finding and running built rows", function()
	helpers.it("skips a checked choice only", function()
		local built, calls = row({ checked = true, tag = "m/r=v" })
		local choice = resolved({ type = "choice", value = "v", key = "m/r=v" })
		helpers.assert_eq(Ref.run({ built }, tag_of, choice), { status = "already" })
		helpers.assert_eq(calls.count, 0)
		built.checked = false
		helpers.assert_eq(Ref.run({ built }, tag_of, choice).status, "ran")
		helpers.assert_eq(calls.count, 1)
		local command, command_calls = row({ checked = true })
		helpers.assert_eq(Ref.run({ command }, tag_of, resolved()).status, "ran")
		helpers.assert_eq(command_calls.count, 1)
	end)

	helpers.it("answers a greyed choice row through its own tag", function()
		local choice = resolved({ type = "choice", value = "v", key = "m/r=v" })
		local greyed = row({ disabled = true, tooltip = "No GPU" })
		helpers.assert_eq(Ref.run({ greyed }, tag_of, choice), { status = "refused", reason_text = "No GPU" })
		local live, calls = row()
		helpers.assert_eq(Ref.run({ live }, tag_of, choice),
			{ status = "refused", reason_key = "menu_command.refused.not_shown" })
		helpers.assert_eq(calls.count, 0)
		helpers.assert_eq(Ref.run({ row(), row() }, tag_of, choice),
			{ status = "refused", reason_key = "menu_command.refused.per_entry" })
		helpers.assert_eq(Ref.run({}, tag_of, choice),
			{ status = "refused", reason_key = "menu_command.refused.not_shown" })
	end)

	helpers.it("does not borrow the row tag for a valueless reference", function()
		local odd = resolved({ key = "m/other" })
		local built, calls = row({ disabled = true })
		helpers.assert_eq(Ref.run({ built }, tag_of, odd),
			{ status = "refused", reason_key = "menu_command.refused.not_shown" })
		helpers.assert_eq(calls.count, 0)
	end)
end)

-- ===================================
-- ===================================
-- ======= 4/ Picker Tree ============
-- ===================================
-- ===================================

local function picker_resolve(text)
	local answers = {
		["m/cmd"] = { type = "command" },
		["m/sw:toggle"] = { type = "check" },
		["m/dup"] = { type = "command" },
		["m/grey"] = { type = "command" },
	}
	if answers[text] then return answers[text] end
	if text == "m/sw" then return nil, "mode_required" end
	if text == "m/lone" then return nil, "mode_required" end
	if text == "m/list" then return nil, "value_required" end
	return nil, "not_bindable"
end

helpers.describe("menu item ref: picker tree", function()

	helpers.it("mirrors the menu with rows, switches, choices and submenus", function()
		local tree = {
			{ title = "-", tag = "m/sep=1" },
			5,
			{ title = "Cmd", tag = "m/cmd", menu = { { title = "Hidden", tag = "m/h=1" } } },
			{ title = "Switch", tag = "m/sw", tooltip = "ignored while live" },
			{ title = "Lone", tag = "m/lone" },
			{ title = "Dup", tag = "m/dup" },
			{ title = "Dup again", tag = "m/dup" },
			{ title = "Grey", tag = "m/grey", disabled = true, tooltip = "Why" },
			{ title = "Choices", tag = "m/list", menu = {
				{ title = "One", tag = "m/list=1" },
				{ title = "-" },
			} },
			{ title = "Sub", menu = { { title = "Deep", tag = "m/cmd2=9", disabled = true, tooltip = 4 } } },
			{ title = "Plain" },
			{ title = "EmptySub", menu = { { title = "Nothing" } } },
			{ title = "Unbindable", tag = "m/no", menu = { { title = "Child", tag = "m/x=1" } } },
			"junk",
		}
		local nodes = Ref.picker_tree(tree, tag_of, picker_resolve)
		helpers.assert_eq(nodes, {
			{ label = "Cmd", value = "m/cmd", disabled = false, type = "command" },
			{ label = "Switch", value = "m/sw", disabled = false, type = "check" },
			{ label = "Lone", value = "m/lone", disabled = false, type = "switch" },
			{ label = "Grey", value = "m/grey", disabled = true, type = "command", hint = "Why" },
			{ label = "Choices", children = { { label = "One", value = "m/list=1", disabled = false, type = "choice" } } },
			{ label = "Sub", children = { { label = "Deep", value = "m/cmd2=9", disabled = true, type = "choice" } } },
			{ label = "Unbindable", children = { { label = "Child", value = "m/x=1", disabled = false, type = "choice" } } },
		})
	end)

	helpers.it("reads a submenu shared by two rows twice but never a cycle", function()
		local shared = { { title = "C", tag = "m/cmd" } }
		local twice = { { title = "A", menu = { { title = "V", tag = "m/a=1" } } } }
		local common = { { title = "V", tag = "n/v=1" } }
		local nodes = Ref.picker_tree({ { title = "A", menu = common }, { title = "B", menu = common } }, tag_of, picker_resolve)
		helpers.assert_eq(#nodes, 2)
		helpers.assert_eq(nodes[1].children[1].value, "n/v=1")
		helpers.assert_eq(nodes[2].children[1].value, "n/v=1")
		local cycle = {}
		cycle[1] = { title = "loop", menu = cycle }
		cycle[2] = { title = "Cmd", tag = "m/cmd" }
		nodes = Ref.picker_tree(cycle, tag_of, picker_resolve)
		helpers.assert_eq(#nodes, 1)
		helpers.assert_eq(nodes[1].value, "m/cmd")
		helpers.assert_eq(Ref.picker_tree(shared, tag_of, picker_resolve)[1].value, "m/cmd")
		helpers.assert_eq(#Ref.picker_tree(twice, tag_of, picker_resolve), 1)
		helpers.assert_eq(Ref.picker_tree(nil, tag_of, picker_resolve), {})
	end)

	helpers.it("flattens to labelled rows in tray order", function()
		local nodes = {
			{ label = "A", value = "m/a", type = "command", disabled = false, hint = "h" },
			{ label = "B", children = {
				{ label = "C", children = { { label = "D", value = "m/d", type = "check", disabled = true } } },
				{ label = "E", value = "m/e", type = "choice", disabled = false },
			} },
		}
		helpers.assert_eq(Ref.flatten(nodes), {
			{ value = "m/a", label = "A", type = "command", disabled = false },
			{ value = "m/d", label = "B › C › D", type = "check", disabled = true },
			{ value = "m/e", label = "B › E", type = "choice", disabled = false },
		})
	end)
end)

-- ===================================
-- ===================================
-- ======= 5/ Execution ==============
-- ===================================
-- ===================================

--- Ports recording logger lines and notices in order.
local function harness(resolved, code, tree)
	local seen = {}
	local logger = {}
	for _, level in ipairs({ "start", "success", "warn", "error" }) do
		logger[level] = function(log, fmt, ...) seen[#seen + 1] = { level, log, string.format(fmt, ...) } end
	end
	local asked = {}
	local ports = {
		logger = logger, log = "menu",
		resolve = function(text) asked[#asked + 1] = text; return resolved, code end,
		tag_of = tag_of,
		tree = function() return tree end,
		translate = function(key)
			local texts = {
				["menu_command.error.unknown_item"] = "No item {1} ({2})",
				["menu_command.notice.refused"] = "{1} refused: {2}",
			}
			return texts[key] or ("T:" .. key)
		end,
		notify = function(text) seen[#seen + 1] = { "notify", text } end,
	}
	return ports, seen, asked
end

local function resolved_item(item)
	return { available = true, key = "m/r", ref = { menu_key = "m", row = "r" }, type = "command", item = item or {} }
end

helpers.describe("menu item ref: execute", function()
	helpers.it("raises when the manifest cannot be read", function()
		local ports, seen = harness(nil, "manifest")
		local ok, err = pcall(function() Ref.execute("m/r", ports) end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, ": menu_item_ref: the menu manifest cannot be read")
		helpers.assert_contains(err, "test_item_ref_run_mut.lua")
		helpers.assert_eq(seen, { { "start", "menu", "Menu command 'm/r'." } })
	end)

	helpers.it("reports a refused reference with the filled template", function()
		local ports, seen, asked = harness(nil, "unknown_item")
		helpers.assert_eq(Ref.execute("m/r", ports), false)
		helpers.assert_eq(asked, { "m/r" })
		helpers.assert_eq(seen, {
			{ "start", "menu", "Menu command 'm/r'." },
			{ "error", "menu", "Menu command 'm/r' refused: unknown_item." },
			{ "notify", "No item m/r ()" },
		})
	end)

	helpers.it("names a refused row by its translated title and reason", function()
		local item = { i18n = "row.title" }
		local ports, seen = harness(resolved_item(item), nil, { { tag = "m/r", disabled = true, tooltip = "Why" } })
		helpers.assert_eq(Ref.execute("m/r", ports), false)
		helpers.assert_eq(seen, {
			{ "start", "menu", "Menu command 'm/r'." },
			{ "warn", "menu", "Menu command 'm/r' refused (greyed row)." },
			{ "notify", "T:row.title refused: Why" },
		})
	end)

	helpers.it("translates a refusal key and falls back to the reference as label", function()
		local ports, seen = harness(resolved_item(), nil, {})
		helpers.assert_eq(Ref.execute("m/r", ports), false)
		helpers.assert_eq(seen[2], { "warn", "menu", "Menu command 'm/r' refused (menu_command.refused.not_shown)." })
		helpers.assert_eq(seen[3], { "notify", "m/r refused: T:menu_command.refused.not_shown" })
	end)

	helpers.it("logs a run and an already shown state", function()
		local ran = 0
		local ports, seen = harness(resolved_item(), nil, { { tag = "m/r", fn = function() ran = ran + 1 end } })
		helpers.assert_eq(Ref.execute("m/r", ports), true)
		helpers.assert_eq(ran, 1)
		helpers.assert_eq(seen, {
			{ "start", "menu", "Menu command 'm/r'." },
			{ "success", "menu", "Menu command 'm/r': ran." },
		})
		local shown = resolved_item()
		shown.type, shown.mode = "check", "on"
		ports, seen = harness(shown, nil, { { tag = "m/r", checked = true, fn = function() ran = ran + 1 end } })
		helpers.assert_eq(Ref.execute("m/r", ports), true)
		helpers.assert_eq(ran, 1)
		helpers.assert_eq(seen[2], { "success", "menu", "Menu command 'm/r': the row already shows the asked state." })
	end)
end)
