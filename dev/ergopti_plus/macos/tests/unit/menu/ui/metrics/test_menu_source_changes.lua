--- tests/unit/menu/ui/metrics/test_menu_source_changes.lua

--- ==============================================================================
--- MODULE: Metrics Submenu, Rows It Is Built From
--- DESCRIPTION:
--- The submenu is not drawn from a declaration that changed while it was being
--- built, grays the options of a hidden readout, and shows the notices of the
--- statistics vault and of a missing macOS permission.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_menu = require("tests.support.metrics.metrics_menu_fixture")

local function copy(source)
	local result = {}
	for key, value in pairs(source) do result[key] = value end
	return result
end

--- Where the manifest declares the Metrics parent row.
local function parent_index(root)
	for index, row in ipairs(root.top_level) do
		if row.id == "metrics" then return index end
	end
	error("the manifest declares no Metrics parent")
end

--- Replaces one field and returns how to put it back.
local function replace(owner, key, value)
	local before = owner[key]
	owner[key] = value
	return function() owner[key] = before end
end

-- Each change touches one part of the declaration.
local CHANGES = {
	root = function(renderer, root) return replace(renderer, "get_root", function() return copy(root) end) end,
	top_level = function(_, root) return replace(root, "top_level", copy(root.top_level)) end,
	children = function(_, root) return replace(root, "metrics_menu", copy(root.metrics_menu)) end,
	parent = function(_, root)
		local index = parent_index(root)
		return replace(root.top_level, index, copy(root.top_level[index]))
	end,
	title = function(_, root)
		return replace(root.top_level[parent_index(root)], "i18n", "menu.metrics.enable")
	end,
}

--- Rebuilds the menu with one change made right after a renderer step.
local function rebuilt_with(world, step, change)
	local renderer = require("menu.engine.manifest_menu")
	local real, undo = renderer[step], nil
	renderer[step] = function(...)
		local result = real(...)
		if undo == nil then undo = change(renderer, renderer.get_root()) end
		return result
	end
	local ok, item = pcall(world.rebuild)
	renderer[step] = real
	helpers.assert_true(undo ~= nil, "the change was made")
	undo()
	helpers.assert_eq(ok, true, tostring(item))
	return item
end

helpers.describe("Metrics submenu: a declaration that changes during the build", function()
	for name, change in pairs(CHANGES) do
		helpers.it("is not drawn when its " .. name .. " changed", function()
			with_menu({}, function(world)
				for _, step in ipairs({ "build", "group_row" }) do
					helpers.assert_nil(rebuilt_with(world, step, change), step)
					helpers.assert_type(world.rebuild(), "table", "the next build is whole again")
				end
			end)
		end)
	end

	helpers.it("gives no title to rows whose declaration was replaced", function()
		with_menu({}, function(world)
			local titled = 0
			local renderer = require("menu.engine.manifest_menu")
			local undo = replace(renderer, "group_row", function() titled = titled + 1 end)
			for _, change in pairs(CHANGES) do rebuilt_with(world, "build", change) end
			undo()
			helpers.assert_eq(titled, 0)
		end)
	end)

	helpers.it("is not drawn from rows that are no rows", function()
		with_menu({}, function(world)
			require("menu.engine.manifest_menu").build = function() return { "text" } end
			helpers.assert_nil(world.rebuild())
		end)
	end)

	helpers.it("is drawn when declared for macOS alone, and not when macOS is left out", function()
		with_menu({}, function(world)
			local root = require("menu.engine.manifest_menu").get_root()
			local parent, drawn = root.top_level[parent_index(root)], {}
			for _, platform in ipairs({ "hs", "ahk" }) do
				local undo = replace(parent, "platforms", { platform })
				drawn[platform] = world.rebuild() ~= nil
				undo()
			end
			helpers.assert_eq(drawn, { hs = true, ahk = false })
		end)
	end)
end)

helpers.describe("Metrics submenu: what the rows show", function()
	helpers.it("grays the menu bar colors while the menu bar readout is hidden", function()
		for _, shown in ipairs({ true, false }) do
			with_menu({ state = { keystats_menubar_wpm = shown } }, function(world)
				helpers.assert_eq(world.row("menu.metrics.colors_by_source", 1).disabled == true, not shown)
			end)
		end
	end)

	helpers.it("shows the vault's notice, whose click reaches the vault", function()
		with_menu({}, function(world)
			local clicked = 0
			package.loaded["metrics.adapters.transfer_host"].notice_rows = function(template)
				local getters = {}
				for _, name in ipairs({ "code", "recovery", "clear", "former" }) do
					getters["vault_notice_is_" .. name] = function() return name == "code" end
				end
				return template({ vault_notice = function() clicked = clicked + 1 end }, getters)
			end
			world.rebuild()
			world.row("menu.metrics.vault_notice_code").fn()
			helpers.assert_eq(clicked, 1)
		end)
	end)

	helpers.it("marks the title while macOS still withholds the permission", function()
		with_menu({}, function(world)
			local gate = require("keyboard.adapters.event_tap_gate")
			local dot, marked = require("menu.ui.title_status").dot("warming"), {}
			for name, open in pairs({ granted = true, missing = false }) do
				local undo = replace(gate, "is_open", function() return open end)
				local ok, item = pcall(world.rebuild)
				undo()
				helpers.assert_eq(ok, true, tostring(item))
				marked[name] = (item.title or item.label):sub(-#dot) == dot
			end
			helpers.assert_eq(marked, { granted = false, missing = true })
		end)
	end)

	helpers.it("draws with the caller's own context", function()
		with_menu({ ctx = { section_label = "marker" } }, function(world)
			local renderer, seen = require("menu.engine.manifest_menu"), nil
			local build = renderer.build
			renderer.build = function(id, label, handlers, extra, ctx, ...)
				if id == "metrics_menu" then seen = ctx end
				return build(id, label, handlers, extra, ctx, ...)
			end
			world.rebuild()
			helpers.assert_eq(seen.section_label, "marker")
			helpers.assert_true(rawequal(seen.state, world.state))
		end)
	end)
end)
