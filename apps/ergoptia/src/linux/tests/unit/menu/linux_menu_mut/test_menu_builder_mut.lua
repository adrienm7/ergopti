--- tests/unit/menu/linux_menu_mut/test_menu_builder_mut.lua

--- ==============================================================================
--- MODULE: Tray Root Assembly And Header Admission (Linux)
--- DESCRIPTION:
--- The tray root over a recording manifest renderer: which section builds which
--- declared row, what the header admits and at which read a withdrawn renderer
--- stops the build.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")
local Fixture = require("tests.support.menu.menu_builder_mut_fixture")
local ABSENT = Fixture.ABSENT
local LOG = Fixture.LOG
local SECTIONS = Fixture.SECTIONS
local new_world = Fixture.new_world
local with_root = Fixture.with_root
local labels = Fixture.labels
local build = Fixture.build

helpers.describe("tray root: assembly", function()
	helpers.it("builds status, header, the declared rows, then Quit last (menu-mut)", function()
		local world = new_world()
		world.status_rows = { { label = "problem one" }, { label = "problem two" } }
		local ctx = { paused = false }
		local rows, lines = build(world, ctx)
		helpers.assert_eq(labels(rows), "problem one,problem two,v3.4.5,hotstrings,---,debug,quit")
		helpers.assert_eq(world.rendered_key, "top_level")
		helpers.assert_eq(world.header_menu, "linux_tray_active_header")
		helpers.assert_eq(#world.builds, 3)
		for _, call in ipairs(world.builds) do helpers.assert_true(rawequal(call.ctx, ctx), call.id) end
		helpers.assert_eq(#lines, 0)
		helpers.assert_eq(rows[3].disabled, true)
		helpers.assert_true(rawequal(rows[5].of, world.root.top_level[2]))
	end)

	helpers.it("hands each declared row to its own section (menu-mut)", function()
		for id in pairs(SECTIONS) do
			local world = new_world()
			world.root.top_level = { { id = id }, { id = "quit" } }
			local rows = build(world)
			helpers.assert_eq(labels(rows), id == "quit" and "v3.4.5,quit" or "v3.4.5," .. id .. ",quit", id)
		end
	end)

	helpers.it("skips other platforms' rows and boundaries, and non rows (menu-mut)", function()
		local world = new_world()
		world.root.top_level = {
			"not a row", { id = "about", platforms = { "hs", "ahk" } }, { id = "---", platforms = { "hs" } },
			{ id = "language", platforms = { "hs", "linux" } }, { id = "---" }, { id = "quit" },
		}
		local rows, lines = build(world)
		helpers.assert_eq(#lines, 0, "a non row is not an unbuildable row")
		helpers.assert_eq(labels(rows), "v3.4.5,language,---,quit")
		helpers.assert_eq(#world.builds, 2)
	end)

	helpers.it("greys a declared disabled row with its reason instead of building it (menu-mut)", function()
		local world = new_world()
		world.translations = { ["k.agent"] = "Agent FR" }
		world.root.top_level = { { id = "agent", disabled = true, i18n = "k.agent", reason_key = "why" }, { id = "quit" } }
		local rows = build(world)
		helpers.assert_eq(labels(rows), "v3.4.5,Agent FR,quit")
		helpers.assert_eq(rows[2].disabled, true)
		helpers.assert_eq(rows[2].disabled_reason_key, "why")
		helpers.assert_eq(#world.builds, 1)
	end)

	helpers.it("logs a declared row nothing builds and a root without Quit (menu-mut)", function()
		local world = new_world()
		world.root.top_level = { { id = "ghost" } }
		local rows, lines = build(world)
		helpers.assert_eq(labels(rows), "v3.4.5")
		helpers.assert_eq(lines[1], "error|" .. LOG .. "|No builder for top-level row 'ghost' — the entry is missing.")
		helpers.assert_eq(lines[2], "error|" .. LOG .. "|The manifest declares no quit row for this driver — "
			.. "the tray cannot be closed.")
		helpers.assert_eq(#lines, 2)
	end)
end)


helpers.describe("tray root: assembly", function()
	helpers.it("builds nothing for an empty or unrecognised top level (menu-mut)", function()
		local world = new_world()
		world.root.top_level = {}
		local rows, lines = build(world)
		helpers.assert_eq(#rows, 0)
		helpers.assert_eq(lines[1],
			"error|" .. LOG .. "|The manifest declares no top-level row — the tray would be empty.")
		local sources = {
			function(w) return function() return true end, { (table.unpack or unpack)(w.root.top_level) } end,
			function(w) return "no receiver", w.root.top_level end,
		}
		for _, factory in ipairs(sources) do
			world = new_world()
			world.factory = factory
			rows, lines = build(world)
			helpers.assert_eq(#rows, 0)
			helpers.assert_eq(lines[1], "error|" .. LOG .. "|The canonical top-level boundary source is unavailable.")
			helpers.assert_eq(#world.builds, 0)
		end
		world = new_world()
		world.arrays = { linux_tray_active_header = world.root.linux_tray_active_header,
			linux_tray_paused_header = world.root.linux_tray_paused_header, top_level = "no rows" }
		world.factory = function() return function() return true end, "no rows" end
		rows, lines = build(world)
		helpers.assert_eq(#rows, 0)
		helpers.assert_eq(lines[1], "error|" .. LOG .. "|The canonical top-level boundary source is unavailable.")
	end)

	helpers.it("builds nothing once a boundary is refused or the source turns stale (menu-mut)", function()
		local world = new_world()
		world.no_boundary = true
		helpers.assert_eq(#build(world), 0)
		helpers.assert_eq(world.builds[#world.builds].id, "hotstrings")
		world = new_world()
		world.stale = true
		helpers.assert_eq(#build(world), 0)
		helpers.assert_eq(#world.builds, 0)
		for _, id in ipairs({ "hotstrings", "quit", "debug" }) do
			world = new_world()
			world.on = { ["build:" .. id] = function(w) w.stale = true end }
			helpers.assert_eq(#build(world), 0, id)
			helpers.assert_eq(world.builds[#world.builds].id, id)
		end
		world = new_world()
		world.on = { render = function(w) w.stale = true end }
		helpers.assert_eq(#build(world), 0)
	end)

	helpers.it("treats a missing context as an empty one and exposes the update rows (menu-mut)", function()
		local world = new_world()
		with_root(world, function(Builder)
			helpers.assert_eq(labels(Builder.build("no context")), "v3.4.5,hotstrings,---,debug,quit")
			helpers.assert_eq(type(world.builds[1].ctx), "table")
			helpers.assert_eq(Builder._about_update_rows, "update rows")
		end)
	end)
end)


helpers.describe("tray root: assembly", function()
	helpers.it("translates a key or keeps it when nothing translates it (menu-mut)", function()
		local world = new_world()
		world.translations = { known = "Connu", same = "same" }
		with_root(world, function()
			helpers.assert_eq(i18n_safe("known"), "Connu")
			helpers.assert_eq(i18n_safe("same"), "same")
			helpers.assert_eq(i18n_safe("unknown"), "unknown")
			local preload = package.preload["core.i18n.engine.i18n"]
			for _, broken in ipairs({ false, "text", {} }) do
				package.preload["core.i18n.engine.i18n"] = function()
					if broken == false then error("boot order") end
					return broken
				end
				local ok, err = pcall(doubles.with_modules, { ["core.i18n.engine.i18n"] = ABSENT }, function()
					helpers.assert_eq(i18n_safe("known"), "known")
				end)
				package.preload["core.i18n.engine.i18n"] = preload
				helpers.assert_true(ok, tostring(err))
			end
		end)
	end)
end)


helpers.describe("tray root: the header", function()
	helpers.it("shows a release as vX and any other build as its token (menu-mut)", function()
		for _, case in ipairs({ { "0.0.0-dev.12", "v0.0.0-dev.12" }, { "local", "local" }, { "v2", "v2" },
			{ "x1", "x1" } }) do
			helpers.assert_eq(labels(build(new_world(), { _version = case[1] })), case[2] .. ",hotstrings,---,debug,quit")
		end
	end)

	helpers.it("resumes from the paused title and logs a missing port (menu-mut)", function()
		local toggles = 0
		local world = new_world()
		with_root(world, function(Builder, _, lines)
			local rows = Builder.build({ paused = true, on_toggle_pause = function() toggles = toggles + 1 end })
			helpers.assert_eq(world.header_menu, "linux_tray_paused_header")
			helpers.assert_eq(rows[1].label, "v3.4.5 paused")
			rows[1].action()
			helpers.assert_eq(toggles, 1)
			helpers.assert_eq(#lines, 0)
			Builder.build({ paused = true })[1].action()
			helpers.assert_eq(lines[1], "error|" .. LOG .. "|Paused title row: ctx.on_toggle_pause is absent — "
				.. "the script stays paused.")
		end)
		helpers.assert_eq(labels(build(new_world(), { paused = "yes" })), "v3.4.5,hotstrings,---,debug,quit")
		helpers.assert_eq(toggles, 1)
	end)
end)


helpers.describe("tray root: the header", function()
	helpers.it("admits a resume command id and a label type only on their own header (menu-mut)", function()
		local world = new_world()
		helpers.assert_true(#build(world) > 0)
		local active, paused = "linux_tray_active_header", "linux_tray_paused_header"
		local foreign = setmetatable({}, {})
		local defects = {
			no_root = function(w) w.facade.get_root = function() w.trace[#w.trace + 1] = "root"; return nil end end,
			root_metatable = function(w) setmetatable(w.root, {}) end,
			root_metatable_at_active = function(w) w.on = { array = function() setmetatable(w.root, {}) end } end,
		}
		for _, key in ipairs({ active, paused }) do
			local function rows(w) return w.root[key] end
			local function record(w) return w.root[key][1] end
			local function arrays(w, value)
				w.arrays = setmetatable({ [key] = value }, { __index = function(_, k) return w.root[k] end })
			end
			local cases = {
				absent = function(w) w.root[key] = nil end,
				not_a_table = function(w) w.root[key] = 5 end,
				rows_metatable = function(w) setmetatable(rows(w), foreign and {}) end,
				copy = function(w) arrays(w, { record(w) }) end,
				second_row = function(w) rows(w)[2] = record(w) end,
				no_record = function(w) rows(w)[1] = nil end,
				record_text = function(w) rows(w)[1] = "row" end,
				record_metatable = function(w) setmetatable(record(w), {}) end,
				unknown_field = function(w) record(w).extra = true end,
				wrong_type = function(w) record(w).type = key == active and "command" or "label" end,
				wrong_id = function(w) record(w).id = "other" end,
				no_i18n = function(w) record(w).i18n = nil end,
				number_i18n = function(w) record(w).i18n = 4 end,
				empty_i18n = function(w) record(w).i18n = "" end,
				wrong_getter = function(w) record(w).caption_getter = "x" end,
				wrong_layout = function(w) record(w).caption_layout = "suffix" end,
				wrong_joiner = function(w) record(w).caption_joiner = " " end,
				wrong_unavailable = function(w) record(w).unavailable = "grey" end,
				no_platforms = function(w) record(w).platforms = nil end,
				platforms_text = function(w) record(w).platforms = "linux" end,
				platforms_metatable = function(w) setmetatable(record(w).platforms, {}) end,
				other_platform = function(w) record(w).platforms = { "hs" } end,
				second_platform = function(w) record(w).platforms = { "linux", "hs" } end,
			}
			for name, change in pairs(cases) do defects[key .. "." .. name] = change end
		end
		-- Each defect is refused at the read that shows it: nothing is read after.
		local READS = { no_root = "root", root_metatable = "root", root_metatable_at_active = "root array",
			root_metatable_at_paused = "root array array" }
		defects.root_metatable_at_paused = function(w)
			local reads = 0
			w.on = { array = function()
				reads = reads + 1
				if reads == 2 then setmetatable(w.root, {}) end
			end }
		end
		for name, change in pairs(defects) do
			local broken = new_world()
			change(broken)
			local result = build(broken)
			helpers.assert_eq(#result, 0, name)
			helpers.assert_eq(broken.header_menu, nil, name .. " is refused before any caption is rendered")
			helpers.assert_eq(table.concat(broken.trace, " "), READS[name] or "root array array", name)
		end
	end)
end)


helpers.describe("tray root: the header", function()
	helpers.it("drops a header whose declaration changed after it was read (menu-mut)", function()
		local active, paused = "linux_tray_active_header", "linux_tray_paused_header"
		local changes = {
			root_metatable = function(w) setmetatable(w.root, {}) end,
			other_root = function(w)
				local copy = {}
				for k, v in pairs(w.root) do copy[k] = v end
				w.facade_root = copy
				w.root = copy
			end,
		}
		for _, key in ipairs({ active, paused }) do
			local function rows(w) return w.root[key] end
			local function record(w) return w.root[key][1] end
			local function split(w)
				local held = w.root[key]
				w.arrays = setmetatable({ [key] = held }, { __index = function(_, k) return w.root[k] end })
			end
			local cases = {
				rows_moved = function(w) split(w); w.root[key] = { record(w) } end,
				array_moved = function(w) w.arrays = setmetatable({ [key] = { record(w) } },
					{ __index = function(_, k) return w.root[k] end }) end,
				rows_metatable = function(w) setmetatable(rows(w), {}) end,
				record_replaced = function(w)
					local copy = {}
					for k, v in pairs(record(w)) do copy[k] = v end
					rows(w)[1] = copy
				end,
				record_metatable = function(w) setmetatable(record(w), {}) end,
				platforms_replaced = function(w) record(w).platforms = { "linux" } end,
				platforms_metatable = function(w) setmetatable(record(w).platforms, {}) end,
				platform_changed = function(w) record(w).platforms[1] = "hs" end,
				row_added = function(w) rows(w)[2] = {} end,
				platform_added = function(w) record(w).platforms[2] = "hs" end,
				field_changed = function(w) record(w).i18n = "h.other" end,
				field_added = function(w) record(w).extra = 1 end,
			}
			for name, change in pairs(cases) do changes[key .. "." .. name] = change end
		end
		for name, change in pairs(changes) do
			local world = new_world()
			world.on = { template = change }
			helpers.assert_eq(#build(world), 0, name .. " during the caption")
			helpers.assert_eq(#world.builds, 0, name)
			local checks, after = 0, false
			for _, entry in ipairs(world.trace) do
				if after and entry == "root" then checks = checks + 1 end
				after = after or entry == "template"
			end
			helpers.assert_eq(checks, 1, name .. " is refused by the first check after the caption")
			world = new_world()
			world.on = { ["build:hotstrings"] = change }
			helpers.assert_eq(#build(world), 0, name .. " during a section")
			world = new_world()
			world.on = { render = change }
			helpers.assert_eq(#build(world), 0, name .. " during the render")
		end
	end)
end)


helpers.describe("tray root: the header", function()
	helpers.it("refuses a renderer replaced during the header reads, even put back since (menu-mut)", function()
		local world = new_world()
		local owner, arrays = world.facade.template_rows, 0
		world.on = { array = function(w)
			arrays = arrays + 1
			if arrays == 2 then w.facade.template_rows = function() return {} end end
		end }
		local ctx = setmetatable({}, { __index = function(_, key)
			if key == "_version" then world.facade.template_rows = owner end
		end })
		helpers.assert_eq(#build(world, ctx), 0)
		helpers.assert_eq(arrays, 2, "the header is given up at the read that changed it")
	end)

	helpers.it("refuses a projected header that is not exactly its row (menu-mut)", function()
		local bad = {
			raises = function() error("no caption") end,
			not_a_list = function() return "x" end,
			list_metatable = function(w) return setmetatable({ w.projected }, {}) end,
			two_rows = function(w) return { w.projected, w.projected } end,
			keyed = function(w) return { w.projected, extra = true } end,
			no_row = function() return {} end,
			row_text = function() return { "row" } end,
			row_metatable = function(w) return { setmetatable(w.projected, {}) } end,
			no_label = function(w) w.projected.label = nil; return { w.projected } end,
			number_label = function(w) w.projected.label = 3; return { w.projected } end,
			empty_label = function(w) w.projected.label = ""; return { w.projected } end,
			extra_field = function(w) w.projected.icon = "x"; return { w.projected } end,
		}
		for name, projection in pairs(bad) do
			for _, paused in ipairs({ false, true }) do
				local world = new_world()
				world.projection = projection
				helpers.assert_eq(#build(world, { paused = paused }), 0, name)
				helpers.assert_eq(#world.builds, 0, name)
			end
		end
		local shapes = {
			{ paused = false, change = function(row) row.disabled = false end },
			{ paused = false, change = function(row) row.disabled = nil end },
			{ paused = false, change = function(row) row.disabled, row.action = nil, function() end end },
			{ paused = false, change = function(row) row.action = function() end end },
			{ paused = true, change = function(row) row.action = nil end },
			{ paused = true, change = function(row) row.action = "resume" end },
			{ paused = true, change = function(row) row.disabled = true end },
		}
		for index, shape in ipairs(shapes) do
			local world = new_world()
			world.projection = function(w) shape.change(w.projected); return { w.projected } end
			helpers.assert_eq(#build(world, { paused = shape.paused }), 0, "shape " .. index)
			helpers.assert_eq(#world.builds, 0, "shape " .. index)
		end
	end)

	helpers.it("drops the tray once the admitted header row is altered (menu-mut)", function()
		local changes = {
			metatable = function(row) setmetatable(row, {}) end,
			relabelled = function(row) row.label = "other" end,
			extended = function(row) row.checked = true end,
			emptied = function(row) row.disabled = nil end,
		}
		for name, change in pairs(changes) do
			local world = new_world()
			world.on = { ["build:hotstrings"] = function(w) change(w.projected) end }
			helpers.assert_eq(#build(world), 0, name)
			world = new_world()
			world.on = { render = function(w) change(w.projected) end }
			helpers.assert_eq(#build(world), 0, name .. " during the render")
		end
	end)
end)
