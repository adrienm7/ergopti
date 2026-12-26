--- tests/unit/hotstrings/ui/test_submenu_dynamic.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu Dynamic Category Test (Linux driver)
--- DESCRIPTION:
--- The dynamic-hotstrings category: its count and tick, the personal-information
--- editor, one switch per rule family, the personal script rows and the bulk
--- rows, and every state in which a click is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local Owners = require("tests.support.hotstrings.submenu_owners")

local find, at = World.find, World.at

local FAILURE = { "dialog.bulk_toggle.save_failed", "common.error_title" }
local CATEGORY, EDITOR = "category.dynamic_hotstrings", "menu.shortcuts.edit_personal_info"

--- Two declared rule families parted by a separator.
local function families(world)
	world.dynamic.families = { { separator = true }, { id = "date", section = "date", label = "Date", enabled = true },
		{ separator = true }, { separator = true },
		{ id = "phone_prefixes", section = "phoneprefixes", label = "Phone", enabled = false, count = 2 },
		{ separator = true } }
	world.dynamic.rules = { date = true, phoneprefixes = false }
end

--- The dynamic category row, or nil.
local function category(world) return (find(world.rows(), CATEGORY)) end





-- ================================
-- ================================
-- ======= 1/ What it shows =======
-- ================================
-- ================================

helpers.describe("dynamic hotstrings category (linux)", function()
	helpers.it("shows the editor, each family between rules, the script and the bulk rows", function()
		World.run(families, function(world)
			local row = category(world)
			helpers.assert_eq(row.title, CATEGORY .. " (3)")
			helpers.assert_eq(row.checked, true)
			helpers.assert_eq(World.titles(row.menu), { "menu.hotstrings.scope_enable_all",
				"menu.hotstrings.scope_disable_all", "-", EDITOR, "-", "Date", "-", "Phone (2)",
				"menu.hotstrings.user_code.title" })
			helpers.assert_eq(at(row.menu, "Date").checked, true)
			helpers.assert_eq(at(row.menu, "Phone").checked, false)
			helpers.assert_nil(at(row.menu, "Date").disabled)
			helpers.assert_eq(World.titles(at(row.menu, "menu.hotstrings.user_code.title").menu), { "native script" })
			helpers.assert_true(rawequal(Owners.calls(world, "programmatic_build")[1][1], world.ctx))
		end)
	end)

	helpers.it("grays the families and is unchecked while switched off", function()
		World.run(function(world)
			families(world)
			world.dynamic.on, world.dynamic.user_code, world.dynamic.user_count = false, true, 4
		end, function(world)
			local row = category(world)
			helpers.assert_eq(row.title, CATEGORY .. " (3)")
			helpers.assert_eq(row.checked, false)
			helpers.assert_eq(at(row.menu, "Date").disabled, true)
		end)
	end)

	helpers.it("adds the personal script's hotstrings while it runs", function()
		for _, case in ipairs({ { true, "7" }, { false, "3" }, { "missing", "3" } }) do
			World.run(function(world)
				world.dynamic.user_count = 4
				world.dynamic.user_code = case[1] == true
				if case[1] == "missing" then
					world.ctx.dyn_hotstrings.user_code_is_enabled = nil
				end
			end, function(world)
				helpers.assert_eq(category(world).title, CATEGORY .. " (" .. case[2] .. ")")
			end)
		end
	end)

	helpers.it("is unchecked when nothing in it fires", function()
		for _, strip in ipairs({ function(world) world.dynamic.count = 0 end,
			function(world) world.ctx.dyn_hotstrings.active_count = nil end }) do
			World.run(strip, function(world)
				helpers.assert_eq(category(world).title, CATEGORY .. " (0)")
				helpers.assert_eq(category(world).checked, false)
			end)
		end
	end)

	helpers.it("is ticked by a single hotstring, and needs no rule for separators alone", function()
		World.run(function(world)
			world.dynamic.count = 1
			world.dynamic.families = { { separator = true }, { separator = true } }
			local template = world.renderer.template_rows
			world.renderer.template_rows = function(key, ...)
				if key == "hotstrings_parameter_boundary" then return nil end
				return template(key, ...)
			end
		end, function(world)
			helpers.assert_eq(category(world).checked, true)
		end)
	end)
end)

helpers.describe("dynamic hotstrings without rule families (linux)", function()
	helpers.it("draws no family rows for a manager that lists none", function()
		World.run(function(world) world.ctx.dyn_hotstrings.rule_families = nil end, function(world)
			helpers.assert_eq(World.titles(category(world).menu), { "menu.hotstrings.scope_enable_all",
				"menu.hotstrings.scope_disable_all", "-", EDITOR, "menu.hotstrings.user_code.title" })
		end)
	end)

	helpers.it("is left out, and says why, without a manager", function()
		for _, manager in ipairs({ false, "text", {} }) do
			World.run(function(world) world.ctx.dyn_hotstrings = manager or nil end, function(world)
				helpers.assert_nil(category(world))
				helpers.assert_contains(table.concat(World.logged(world, "error"), "\n"),
					"No dynamic-hotstrings manager in the menu context — its category is not shown.")
			end)
		end
	end)

	helpers.it("is left out when the declared rule between families is unusable", function()
		for _, case in ipairs({ { rows = "none" }, { rows = setmetatable({ { separator = true } }, {}) },
			{ rows = {} }, { rows = { { separator = true }, { separator = true } } }, { rows = { true } },
			{ rows = { setmetatable({ separator = true }, {}) } }, { rows = { { separator = "yes" } } },
			{ rows = { { separator = true }, extra = true }, quiet = true },
			{ rows = { { separator = true, label = "x" } }, quiet = true } }) do
			World.run(function(world)
				families(world)
				local template = world.renderer.template_rows
				world.renderer.template_rows = function(key, ...)
					if key == "hotstrings_parameter_boundary" then
						if case.rows == "none" then return nil end
						return case.rows
					end
					return template(key, ...)
				end
			end, function(world)
				helpers.assert_nil(category(world), World.text(world.rows()))
				if not case.quiet then
					helpers.assert_contains(table.concat(World.logged(world, "error"), "\n"),
						"Declared dynamic hotstring section boundary unavailable.")
				end
			end)
		end
	end)
end)





-- =================================
-- =================================
-- ======= 2/ The editor row =======
-- =================================
-- =================================

--- Alters what the renderer answers for the editor frame.
local function editor_frame(alter)
	return function(world)
		local template = world.renderer.template_rows
		world.renderer.template_rows = function(key, ...)
			local rows = template(key, ...)
			if key == "personal_info_editor_frame" then return alter(rows, world) end
			return rows
		end
	end
end

--- The dynamic category's rows.
local function inside(world) return category(world).menu end

helpers.describe("personal-information editor row (linux)", function()
	helpers.it("opens the editor window", function()
		World.run(nil, function(world)
			at(inside(world), EDITOR).fn()
			helpers.assert_eq(world.shown, { "personal_info_editor" })
		end)
	end)

	helpers.it("says it cannot open without a webview manager", function()
		for _, webview in ipairs({ false, "text", { show = 1 } }) do
			World.run(function(world) world.ctx.webview = webview or nil end, function(world)
				local row = at(inside(world), EDITOR)
				world.logs = {}
				row.fn()
				helpers.assert_eq(World.logged(world, "error"),
					{ "Personal-info editor cannot open: webview manager is unavailable." })
			end)
		end
	end)

	helpers.it("refuses a click once its declaration is withdrawn", function()
		World.run(nil, function(world)
			local row = at(inside(world), EDITOR)
			local root = world.renderer.get_root()
			root.personal_info_editor_frame = { root.personal_info_editor_frame[1] }
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(world.shown, {})
		end)
	end)

	helpers.it("is left out when its declaration cannot be read", function()
		World.run(function(world)
			world.manifest = function(root) root.personal_info_editor_frame = {} end
		end, function(world)
			helpers.assert_nil((find(inside(world), EDITOR)))
			helpers.assert_true(category(world) ~= nil)
		end)
	end)

	helpers.it("offers only one plain, usable editor row", function()
		local function copy(row, changes)
			local out = {}
			for key, value in pairs(row) do out[key] = value end
			for key, value in pairs(changes) do out[key] = value end
			return out
		end
		local cases = {
			function() return "text" end,
			function(rows) return setmetatable(rows, {}) end,
			function(rows) return { rows[1], rows[1] } end,
			function() return {} end,
			function() return { true } end,
			function(rows) return { setmetatable(copy(rows[1], {}), {}) } end,
			function(rows) return { copy(rows[1], { label = 4 }) } end,
			function(rows) return { copy(rows[1], { label = "" }) } end,
			function(rows) return { copy(rows[1], { action = "no" }) } end,
			function(rows) return { copy(rows[1], { disabled = false }) } end,
			function(rows) return { copy(rows[1], { checked = false }) } end,
			function(rows, world)
				world.renderer.get_root().personal_info_editor_frame = {}
				return rows
			end,
		}
		for index, alter in ipairs(cases) do
			World.run(editor_frame(alter), function(world)
				local rows = inside(world)
				helpers.assert_nil((find(rows, EDITOR)), "case " .. index)
				helpers.assert_eq(World.titles(rows)[3], "-", "the category stays: " .. World.text(rows))
				helpers.assert_eq(World.logged(world, "warn"), {}, "no unusable row is handed over: " .. index)
			end)
		end
	end)
end)





-- =================================
-- =================================
-- ======= 3/ What it writes =======
-- =================================
-- =================================

--- Draws the family rows, runs `meanwhile`, then clicks one.
local function click(world, title, meanwhile)
	local row = at(inside(world), title)
	if meanwhile then meanwhile(world, world.ctx.dyn_hotstrings) end
	return row.fn()
end

helpers.describe("rule family switches (linux)", function()
	helpers.it("writes the other state of a family and repaints", function()
		World.run(families, function(world)
			helpers.assert_eq(click(world, "Date"), true)
			helpers.assert_eq(Owners.calls(world, "set_rule_enabled"), { { "date", false } })
			helpers.assert_eq(#Owners.calls(world, "reload"), 0, "a date family needs no reload")
			helpers.assert_eq(world.changes, 1)
			helpers.assert_eq(click(world, "Phone"), true)
			helpers.assert_eq(Owners.calls(world, "set_rule_enabled")[2], { "phoneprefixes", true })
			helpers.assert_eq(#Owners.calls(world, "reload"), 1, "a prefix family is read again")
		end)
	end)

	helpers.it("reads the driver's own section name where one is declared", function()
		World.run(function(world)
			world.dynamic.families = { { id = "text_expansion_personal_information", section = "personal_info",
				label = "Info", enabled = true } }
			world.dynamic.rules = { personal_info = true }
		end, function(world)
			helpers.assert_eq(click(world, "Info"), true)
			helpers.assert_eq(Owners.calls(world, "set_rule_enabled"), { { "personal_info", false } })
		end)
	end)

	helpers.it("writes a prefix family without a reload reader or a repaint listener", function()
		World.run(function(world)
			families(world)
			world.config.reload = nil
			world.ctx.on_menu_changed = nil
		end, function(world)
			helpers.assert_eq(click(world, "Phone"), true)
		end)
	end)
end)

helpers.describe("refused rule family switches (linux)", function()
	local refusals = {
		["a replaced manager"] = function(world) world.ctx.dyn_hotstrings = Owners.dynamic(world) end,
		["a manager without its switch"] = function(_, dyn) dyn.is_enabled = nil end,
		["a manager without its families"] = function(_, dyn) dyn.rule_families = nil end,
		["a manager without its rule reader"] = function(_, dyn) dyn.is_rule_enabled = nil end,
		["a manager without its rule writer"] = function(_, dyn) dyn.set_rule_enabled = nil end,
		["a family the manifest no longer declares"] = function(world)
			world.renderer.get_dynamic_hotstring_families = function() return {} end
		end,
		["a family declared under another section"] = function(world)
			world.renderer.get_dynamic_hotstring_families = function() return { { id = "date", section = "other" } } end
		end,
		["a family declared twice"] = function(world)
			world.renderer.get_dynamic_hotstring_families = function()
				return { { id = "date", section = "date" }, { id = "date", section = "date" } }
			end
		end,
		["a family listed twice"] = function(world)
			table.insert(world.dynamic.families, { id = "date", section = "date", enabled = true })
		end,
		["a family listed no more"] = function(world) world.dynamic.families = {} end,
		["a family listed under another section"] = function(world)
			world.dynamic.families = { { id = "date", section = "other", enabled = true } }
		end,
		["a family without a state"] = function(world) world.dynamic.families[2].enabled = nil end,
		["dynamic hotstrings switched off"] = function(world) world.dynamic.on = false end,
		["a rule without a state"] = function(world) world.dynamic.rules.date = nil end,
		["a rule changed since the menu"] = function(world) world.dynamic.rules.date = false end,
		["a manager replaced while being read"] = function(world, dyn)
			dyn.is_rule_enabled = function()
				world.ctx.dyn_hotstrings = Owners.dynamic(world)
				return true
			end
		end,
		["a refused write"] = function(world) world.answers.set_rule_enabled = false end,
	}
	for name, meanwhile in pairs(refusals) do
		helpers.it("refuses " .. name, function()
			World.run(families, function(world)
				helpers.assert_eq(click(world, "Date", meanwhile), false)
				local written = Owners.calls(world, "set_rule_enabled")
				helpers.assert_eq(#written, name == "a refused write" and 1 or 0)
				helpers.assert_eq(world.errors, { FAILURE })
				helpers.assert_eq(World.logged(world, "error"),
					{ "Dynamic hotstring family refused (owner-not-committed)." })
				helpers.assert_eq(world.changes, 0)
			end)
		end)
	end

	helpers.it("reports a failing owner", function()
		World.run(function(world) families(world); world.answers.set_rule_enabled = "raise" end, function(world)
			helpers.assert_eq(click(world, "Date"), false)
			helpers.assert_eq(World.logged(world, "error"), { "Dynamic hotstring family refused (owner-error)." })
		end)
	end)
end)

helpers.describe("dynamic bulk rows (linux)", function()
	for title, enabled in pairs({ ["menu.hotstrings.scope_enable_all"] = true,
		["menu.hotstrings.scope_disable_all"] = false }) do
		helpers.it("writes the whole category " .. (enabled and "on" or "off"), function()
			World.run(nil, function(world)
				helpers.assert_eq(at(inside(world), title).fn(), true)
				local call = Owners.calls(world, "set_scope_enabled")[1]
				helpers.assert_eq(call[1], enabled)
				helpers.assert_true(rawequal(call[2], world.config))
				helpers.assert_eq(world.changes, 1)
			end)
			World.run(function(world) world.ctx.on_menu_changed = nil end, function(world)
				helpers.assert_eq(at(inside(world), title).fn(), true)
			end)
			for answer, reason in pairs({ [false] = "owner-not-committed", raise = "owner-error" }) do
				World.run(function(world) world.answers.set_scope_enabled = answer end, function(world)
					helpers.assert_eq(at(inside(world), title).fn(), false)
					helpers.assert_eq(world.errors, { FAILURE })
					helpers.assert_eq(World.logged(world, "error"), { "Dynamic hotstring scope refused (" .. reason .. ")." })
					helpers.assert_eq(world.changes, 0)
				end)
			end
		end)
	end
end)
