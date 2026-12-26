--- tests/unit/hotstrings/ui/test_submenu_extensions.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu Extension Test (Linux driver)
--- DESCRIPTION:
--- One submenu per installed extension: its packs and bound sections, their
--- order and names, the bulk rows and what each bound row writes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local Owners = require("tests.support.hotstrings.submenu_owners")

local find, at = World.find, World.at

local FAILURE = { "dialog.bulk_toggle.save_failed", "common.error_title" }
local ALL, NONE = "menu.hotstrings.check_all", "menu.hotstrings.uncheck_all"
local TITLE = "hotstrings of Alpha"

--- A named pack of an extension.
local function pack(description, extension)
	return { count = 1, description = description, extension = extension }
end

--- Extension "a" brings two packs and binds one section of a bundled category.
local function installed(world)
	local alpha = { id = "a", name = "Alpha" }
	world.groups = { "mine", "ext:a:second", "rolls" }
	world.categories.mine = { description = "Mine", sections_order = { "-", "bound", "free" },
		sections = { bound = { count = 4, description = "Bound", extension = alpha }, free = { count = 1, description = "Free" } } }
	world.categories["ext:a:second"] = pack("Second", alpha)
	world.categories.rolls = pack("Rolls", alpha)
end

--- The extension's submenu rows.
local function rows_of(world) return at(world.rows(), TITLE).menu end

--- The titles after the extensions header.
local function listed(world)
	local titles = World.titles(world.rows())
	local out, after = {}, false
	for _, title in ipairs(titles) do
		if after and title == "-" then break end
		if after then out[#out + 1] = title end
		if title == "§menu.extensions.header" then after = true end
	end
	return out
end





-- ================================
-- ================================
-- ======= 1/ What it shows =======
-- ================================
-- ================================

helpers.describe("extension submenus (linux)", function()
	helpers.it("lists the bulk rows, the packs in manifest order, then the bound sections", function()
		World.run(installed, function(world)
			helpers.assert_eq(listed(world), { TITLE })
			local rows = rows_of(world)
			helpers.assert_eq(World.titles(rows), { ALL, NONE, "-", "Rolls (1)", "Second (1)", "-", "Bound (4)" })
			helpers.assert_eq(at(rows, "Bound (4)").checked, true)
			helpers.assert_nil(at(rows, "Bound (4)").disabled)
		end)
	end)

	helpers.it("draws one submenu per extension, in the order they are first met", function()
		World.run(function(world)
			world.groups = { "ext:z:one", "bundled", "ext:a:two", "mine" }
			world.categories["ext:z:one"] = pack("One", { name = "Zed" })
			world.categories.bundled = pack("Bundled", { id = "y", name = "Why" })
			world.categories["ext:a:two"] = pack("Two")
			world.categories.mine = { sections_order = { "s", "t", "u" }, description = "Mine", sections = {
				s = { count = 1, description = "S", extension = { id = "w", name = "Double" } },
				t = { description = "T", extension = { id = "w" } },
				u = { description = "U", extension = { name = "no id" } } } }
		end, function(world)
			helpers.assert_eq(listed(world),
				{ "hotstrings of Zed", "hotstrings of Why", "hotstrings of a", "hotstrings of Double" })
			local bound = at(world.rows(), "hotstrings of Double").menu
			helpers.assert_eq(World.titles(bound), { ALL, NONE, "-", "S (1)", "T (0)" })
		end)
	end)

	helpers.it("takes an extension's name from any of its packs, else its id", function()
		for _, case in ipairs({ { extension = { name = "Named" }, shown = "Named" }, { extension = nil, shown = "a" },
			{ extension = "text", shown = "a" }, { extension = { name = "" }, shown = "a" },
			{ extension = { name = 4 }, shown = "a" }, { extension = {}, shown = "a" },
			{ extension = { id = "a", name = "" }, shown = "a" } }) do
			World.run(function(world)
				world.groups = { "plain", "ext:b:other", "ext:a:first", "ext:a:named" }
				world.categories.plain = { description = "Plain" }
				world.categories["ext:b:other"] = pack("Other", { name = "Other name" })
				world.categories["ext:a:first"] = pack("First")
				world.categories["ext:a:named"] = pack("Second", case.extension)
			end, function(world)
				helpers.assert_eq(listed(world), { "hotstrings of Other name", "hotstrings of " .. case.shown })
			end)
		end
		World.run(function(world)
			world.groups = { "ext:a:first" }
			world.config.get_category = nil
		end, function(world)
			helpers.assert_eq(listed(world), { "hotstrings of a" })
		end)
	end)

	helpers.it("says no extension is installed", function()
		World.run(function(world) world.groups = {} end, function(world)
			helpers.assert_eq(listed(world), { "menu.extensions.none_installed" })
		end)
		for _, strip in ipairs({
			function(world) world.renderer.status_rows = function() return nil end end,
			function(world)
				world.manifest = function(root)
					for _, row in ipairs(root.hotstrings_menu) do
						if row.id == "hotstring_extensions" or row.id == "hotstring_categories_standard" then
							row.status_rows = nil
						end
					end
				end
			end,
		}) do
			World.run(strip, function(world)
				helpers.assert_eq(listed(world), {})
				helpers.assert_true(find(world.rows(), "menu.global.reload") ~= nil)
			end)
		end
		World.run(function(world) world.renderer.status_rows = nil end, function(world)
			helpers.assert_eq(listed(world), {})
			helpers.assert_nil(table.concat(World.logged(world, "error"), "\n"):find("raised", 1, true))
			helpers.assert_true(find(world.rows(), "menu.global.reload") ~= nil)
		end)
	end)
end)

helpers.describe("extension submenu declarations (linux)", function()
	helpers.it("parts the bound sections from packs only when there are both", function()
		World.run(function(world)
			installed(world)
			world.groups = { "mine" }
		end, function(world)
			helpers.assert_eq(World.titles(rows_of(world)), { ALL, NONE, "-", "Bound (4)" })
		end)
		World.run(function(world)
			installed(world)
			world.groups = { "mine", "rolls" }
		end, function(world)
			helpers.assert_eq(World.titles(rows_of(world)), { ALL, NONE, "-", "Rolls (1)", "-", "Bound (4)" })
		end)
		World.run(function(world)
			installed(world)
			world.categories.mine.sections_order = nil
		end, function(world)
			helpers.assert_eq(World.titles(rows_of(world)), { ALL, NONE, "-", "Rolls (1)", "Second (1)" })
		end)
	end)

	helpers.it("draws no submenu when its frame is not declared, or its bulk rows", function()
		for _, key in ipairs({ "hotstring_extension_bulk_controls", "hotstring_extension_content_frame" }) do
			World.run(function(world)
				installed(world)
				world.manifest = function(root) root[key] = {} end
			end, function(world)
				helpers.assert_nil((find(world.rows(), TITLE)), key)
				helpers.assert_true(find(world.rows(), "menu.global.reload") ~= nil)
			end)
		end
	end)

	helpers.it("unchecks and grays a bound section whose category is closed", function()
		for _, strip in ipairs({ function(world) world.gates.mine = false end,
			function(world) world.config.is_group_enabled = nil end }) do
			World.run(function(world) installed(world); strip(world) end, function(world)
				local row = at(rows_of(world), "Bound (4)")
				helpers.assert_eq(row.disabled, true)
				helpers.assert_nil(row.fn)
				helpers.assert_eq(row.checked, true, "what comes back when it is switched on")
			end)
		end
	end)

	helpers.it("reads the bound tick from whichever section reader there is", function()
		World.run(function(world) installed(world); world.unchecked["mine.bound"] = true end, function(world)
			helpers.assert_eq(at(rows_of(world), "Bound (4)").checked, false)
		end)
		World.run(function(world) installed(world); world.config.is_section_checked = nil end, function(world)
			helpers.assert_eq(at(rows_of(world), "Bound (4)").checked, true)
		end)
		World.run(function(world)
			installed(world)
			world.config.is_section_checked, world.config.is_section_enabled = nil, nil
		end, function(world)
			helpers.assert_eq(at(rows_of(world), "Bound (4)").checked, false)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ What it writes =======
-- =================================
-- =================================

helpers.describe("extension writes (linux)", function()
	for title, enabled in pairs({ [ALL] = true, [NONE] = false }) do
		helpers.it("switches every gate of the extension " .. (enabled and "on" or "off"), function()
			World.run(installed, function(world)
				helpers.assert_eq(at(rows_of(world), title).fn(), true)
				helpers.assert_eq(Owners.calls(world, "set_extension_sections_enabled"),
					{ { { "rolls", "ext:a:second" }, { { group = "mine", section = "bound" } }, enabled } })
				helpers.assert_eq(world.changes, 1)
				helpers.assert_eq(world.errors, {})
			end)
			World.run(function(world) installed(world); world.ctx.on_menu_changed = nil end, function(world)
				helpers.assert_eq(at(rows_of(world), title).fn(), true)
			end)
			for answer, reason in pairs({ [false] = "owner-not-committed", raise = "owner-error",
				missing = "owner-not-committed" }) do
				World.run(function(world)
					installed(world)
					if answer == "missing" then world.config.set_extension_sections_enabled = nil
					else world.answers.set_extension_sections_enabled = answer end
				end, function(world)
					helpers.assert_eq(at(rows_of(world), title).fn(), false)
					helpers.assert_eq(world.errors, { FAILURE })
					helpers.assert_eq(World.logged(world, "error"),
						{ "Extension hotstring gate selection refused (" .. reason .. ")." })
					helpers.assert_eq(world.changes, 0)
				end)
			end
		end)
	end

	helpers.it("switches packs alone when the extension binds no section", function()
		World.run(function(world)
			installed(world)
			world.groups = { "rolls" }
		end, function(world)
			at(rows_of(world), ALL).fn()
			helpers.assert_eq(Owners.calls(world, "set_extension_sections_enabled"), { { { "rolls" }, {}, true } })
		end)
	end)
end)

helpers.describe("bound section writes (linux)", function()
	helpers.it("toggles a bound section and announces its new state", function()
		for _, state in ipairs({ true, false }) do
			World.run(function(world)
				installed(world)
				world.config.toggle_section = function(id, name)
					world.toggled = { id, name }
					world.unchecked["mine.bound"] = not state
					return true
				end
			end, function(world)
				helpers.assert_eq(at(rows_of(world), "Bound (4)").fn(), true)
				helpers.assert_eq(world.toggled, { "mine", "bound" })
				helpers.assert_eq(world.features, { { "Bound", state } })
			end)
		end
		World.run(function(world) installed(world); world.config.is_section_checked = nil end, function(world)
			helpers.assert_eq(at(rows_of(world), "Bound (4)").fn(), true)
			helpers.assert_eq(world.features, { { "Bound", false } })
		end)
	end)

	helpers.it("writes nothing once the category has closed", function()
		World.run(installed, function(world)
			local row = at(rows_of(world), "Bound (4)")
			world.gates.mine = false
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(Owners.calls(world, "toggle_section"), {})
		end)
	end)

	helpers.it("reports a refused or failing bound write", function()
		for answer, reason in pairs({ [false] = "owner-not-committed", raise = "owner-error",
			missing = "owner-not-committed" }) do
			World.run(function(world)
				installed(world)
				if answer == "missing" then world.config.toggle_section = nil
				else world.answers.toggle_section = answer end
			end, function(world)
				helpers.assert_eq(at(rows_of(world), "Bound (4)").fn(), false)
				helpers.assert_eq(world.errors, { FAILURE })
				helpers.assert_eq(World.logged(world, "error"),
					{ "Extension hotstring section toggle refused for 'mine.bound' (" .. reason .. ")." })
				helpers.assert_eq(world.features, {})
			end)
		end
	end)
end)
