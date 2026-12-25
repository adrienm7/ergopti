--- tests/unit/ai/ui/menu/root/test_download_row.lua

--- ==============================================================================
--- MODULE: AI Menu Download Row
--- DESCRIPTION:
--- The shortcut to a running download: it is drawn only while a task runs, brings
--- its window to the front, and is refused as a whole when the renderer or the
--- declaration it was read from changes while the row is being drawn.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

local FRAME = "llm_download_shortcut_frame"
local COMMAND = "llm_download_shortcut"

--- Creates a menu with one running download.
--- @param callback function Receives the world.
local function with_download(callback)
	with_root({}, function(world)
		world.deps.active_tasks.download = true
		world.forget()
		callback(world)
	end)
end

--- Installs a small well-formed renderer whose parts a case may damage.
--- @return table parts { renderer, root, source, declaration, platforms, rows, items, seen }.
local function install_renderer()
	local parts = { seen = {}, renderer = {} }
	parts.platforms = { "hs" }
	parts.declaration = { type = "command", id = COMMAND, order = 2, native = true, platforms = parts.platforms }
	parts.source = { parts.declaration }
	parts.root = { [FRAME] = parts.source }
	--- Runs the damage a case planned for one stage, once.
	local function stage(name)
		parts.seen[#parts.seen + 1] = name
		local damage = parts["at_" .. name]
		parts["at_" .. name] = nil
		if damage then damage(parts) end
	end
	parts.renderer.get_root = function() stage("root"); return parts.root end
	parts.renderer.get_array = function(key) stage("array"); return parts.root[key] end
	parts.renderer.template_rows = function(key, commands, getters, children)
		parts.template_call = { key, getters, children }
		parts.rows = { { label = "Show", action = commands[COMMAND], disabled = parts.disabled } }
		stage("template")
		return parts.rows
	end
	parts.renderer.render_rows = function(rows, key)
		parts.render_call = { rows, key }
		parts.items = { { title = rows[1].label, fn = rows[1].action, disabled = rows[1].disabled or nil } }
		stage("render")
		return parts.items
	end
	package.loaded["menu.engine.manifest_menu"] = parts.renderer
	return parts
end

--- Whether a stage ran.
local function ran(parts, name)
	for _, seen in ipairs(parts.seen) do if seen == name then return true end end
	return false
end





-- ==========================
-- ==========================
-- ======= 1/ The Row =======
-- ==========================
-- ==========================

helpers.describe("AI menu download row", function()
	helpers.it("is drawn only while a download or an install runs", function()
		with_root({}, function(world)
			helpers.assert_eq(world.handler.build_download_item(), nil)
			for _, task in ipairs({ "download", "download_tail", "install" }) do
				world.deps.active_tasks = { [task] = true }
				local item = world.handler.build_download_item()
				helpers.assert_eq(item.title, "menu.llm.show_download_window")
				helpers.assert_type(item.fn, "function")
				helpers.assert_eq(item.disabled, nil)
			end
			world.deps.active_tasks = { other = true }
			helpers.assert_eq(world.handler.build_download_item(), nil)
			world.deps.active_tasks = nil
			helpers.assert_eq(world.handler.build_download_item(), nil)
		end)
	end)

	helpers.it("brings the download window to the front", function()
		with_download(function(world)
			package.loaded["updater.ui.download_window"] = { focus = world.port("window.focus"),
				is_active = function() return false end }
			local item = world.handler.build_download_item()
			package.loaded["updater.ui.download_window"] = nil
			item.fn()
			helpers.assert_eq(world.count("window.focus"), 1)
			world.answers["window.focus"] = function() error("closed", 0) end
			item.fn()
			helpers.assert_eq(world.count("window.focus"), 2)
			helpers.assert_eq(world.count("notify"), 0)
		end)
	end)

	helpers.it("says that the download goes on when its window was closed", function()
		with_download(function(world)
			local active = false
			package.loaded["updater.ui.download_window"] = { is_active = function() return active end }
			local item = world.handler.build_download_item()
			item.fn()
			helpers.assert_eq(world.calls("notify"), { { "menu.llm.download_window_lost",
				"menu.llm.download_window_lost_body", "info", n = 3 } })
			world.answers["notify"] = function() error("no center", 0) end
			item.fn()
			helpers.assert_eq(world.count("notify"), 2)
			active = true
			item.fn()
			helpers.assert_eq(world.count("notify"), 2)
		end)
	end)

	helpers.it("does nothing without a download window", function()
		with_download(function(world)
			world.handler.build_download_item().fn()
			package.loaded["updater.ui.download_window"] = {}
			world.handler.build_download_item().fn()
			helpers.assert_eq(world.count("notify"), 0)
		end)
	end)

	helpers.it("returns the renderer's own item over the declared command", function()
		with_download(function(world)
			for _, disabled in ipairs({ false, true }) do
				local parts = install_renderer()
				parts.disabled = disabled
				local item = world.handler.build_download_item()
				helpers.assert_true(rawequal(item, parts.items[1]))
				helpers.assert_eq(item.disabled, disabled or nil)
				helpers.assert_eq(parts.template_call, { FRAME, {}, {} })
				helpers.assert_true(rawequal(parts.render_call[1], parts.rows))
				helpers.assert_eq(parts.render_call[2], FRAME)
			end
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Unusable Renderers =======
-- =====================================
-- =====================================

--- Asserts that a damaged part refuses the row before a stage.
--- @param world table
--- @param name string Case name.
--- @param damage function Receives the installed parts.
--- @param never string|nil Stage that must not run.
local function refuses(world, name, damage, never)
	local parts = install_renderer()
	damage(parts)
	helpers.assert_eq(world.handler.build_download_item(), nil, name)
	if never then helpers.assert_eq(ran(parts, never), false, name .. " reached " .. never) end
end

local PROXY = {}

helpers.describe("AI menu download row: unusable renderer", function()
	helpers.it("draws nothing without a plain renderer that owns its four readers", function()
		with_download(function(world)
			refuses(world, "text renderer", function()
				package.loaded["menu.engine.manifest_menu"] = "renderer"
			end)
			refuses(world, "proxied renderer", function(parts) setmetatable(parts.renderer, PROXY) end, "root")
			for _, name in ipairs({ "template_rows", "render_rows", "get_root", "get_array" }) do
				refuses(world, "no " .. name, function(parts) parts.renderer[name] = nil end, "root")
			end
		end)
	end)

	helpers.it("draws nothing from a declaration that is not one plain row", function()
		local cases = {
			["proxied root"] = function(parts) setmetatable(parts.root, PROXY) end,
			["text source"] = function(parts) parts.root[FRAME] = "row" end,
			["proxied source"] = function(parts) setmetatable(parts.source, PROXY) end,
			["another source"] = function(parts)
				parts.renderer.get_array = function() return { parts.declaration } end
			end,
			["empty source"] = function(parts) parts.source[1] = nil end,
			["keyed source"] = function(parts) parts.source[1], parts.source.row = nil, parts.declaration end,
			["two rows"] = function(parts) parts.source[2] = {} end,
			["text row"] = function(parts) parts.source[1] = "row" end,
			["proxied row"] = function(parts) setmetatable(parts.declaration, PROXY) end,
			["no platforms"] = function(parts) parts.declaration.platforms = nil end,
			["proxied platforms"] = function(parts) setmetatable(parts.platforms, PROXY) end,
			["numbered field"] = function(parts) parts.declaration[1] = "text" end,
			["table field"] = function(parts) parts.declaration.children = {} end,
			["table platform"] = function(parts) parts.platforms[2] = {} end,
		}
		with_download(function(world)
			for name, damage in pairs(cases) do refuses(world, name, damage, "template") end
			refuses(world, "text root", function(parts)
				parts.renderer.get_array = function() return parts.source end
				parts.renderer.get_root = function() return "root" end
			end, "template")
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Withdrawn Parts =======
-- ==================================
-- ==================================

-- Each one withdraws the renderer that is drawing the row
local WITHDRAWN = {
	["replaced renderer"] = function(parts)
		local copy = {}
		for name, member in pairs(parts.renderer) do copy[name] = member end
		package.loaded["menu.engine.manifest_menu"] = copy
	end,
	["proxied renderer"] = function(parts) setmetatable(parts.renderer, PROXY) end,
}
for _, name in ipairs({ "template_rows", "render_rows", "get_root", "get_array" }) do
	WITHDRAWN["replaced " .. name] = function(parts)
		local owner = parts.renderer[name]
		parts.renderer[name] = function(...) return owner(...) end
	end
end

-- Each one changes the declaration that the row was read from
local CHANGED = {
	["replaced root"] = function(parts) parts.root = { [FRAME] = parts.source } end,
	["replaced source"] = function(parts) parts.root[FRAME] = { parts.declaration } end,
	["replaced row"] = function(parts)
		local copy = {}
		for field, value in pairs(parts.declaration) do copy[field] = value end
		parts.source[1] = copy
	end,
	["added row"] = function(parts) parts.source[2] = {} end,
	["proxied root"] = function(parts) setmetatable(parts.root, PROXY) end,
	["proxied source"] = function(parts) setmetatable(parts.source, PROXY) end,
	["proxied row"] = function(parts) setmetatable(parts.declaration, PROXY) end,
	["proxied platforms"] = function(parts) setmetatable(parts.platforms, PROXY) end,
	["changed value"] = function(parts) parts.declaration.id = "other" end,
	["added field"] = function(parts) parts.declaration.extra = true end,
	["replaced platforms"] = function(parts) parts.declaration.platforms = { "hs" } end,
	["changed platform"] = function(parts) parts.platforms[1] = "ahk" end,
	["added platform"] = function(parts) parts.platforms[2] = "linux" end,
}

helpers.describe("AI menu download row: withdrawn while drawing", function()
	helpers.it("draws nothing once the renderer is withdrawn, at any stage", function()
		with_download(function(world)
			for name, damage in pairs(WITHDRAWN) do
				refuses(world, name .. " in the root", function(parts) parts.at_root = damage end, "template")
				refuses(world, name .. " in the source", function(parts) parts.at_array = damage end, "template")
				refuses(world, name .. " in the template", function(parts) parts.at_template = damage end, "render")
				refuses(world, name .. " in the drawing", function(parts) parts.at_render = damage end)
			end
		end)
	end)

	helpers.it("reads nothing more from a renderer the template withdrew", function()
		with_download(function(world)
			for name, damage in pairs(WITHDRAWN) do
				local parts = install_renderer()
				parts.at_template = damage
				world.handler.build_download_item()
				helpers.assert_eq(parts.seen, { "root", "array", "template" }, name)
			end
		end)
	end)

	helpers.it("draws nothing when the renderer is withdrawn by its own later reads", function()
		with_download(function(world)
			for name, damage in pairs(WITHDRAWN) do
				for _, reader in ipairs({ "root", "array" }) do
					refuses(world, name .. " in the later " .. reader, function(parts)
						parts.at_template = function() parts["at_" .. reader] = damage end
					end, "render")
				end
			end
		end)
	end)

	helpers.it("draws nothing once the declaration changed, at any stage", function()
		with_download(function(world)
			for name, damage in pairs(CHANGED) do
				refuses(world, name .. " in the template", function(parts) parts.at_template = damage end, "render")
				refuses(world, name .. " in the drawing", function(parts) parts.at_render = damage end)
			end
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 4/ Malformed Rows =======
-- =================================
-- =================================

helpers.describe("AI menu download row: malformed output", function()
	helpers.it("draws nothing from template rows that are not one complete command", function()
		local cases = {
			["no rows"] = function(parts) parts.rows = nil end,
			["proxied rows"] = function(parts) setmetatable(parts.rows, PROXY) end,
			["empty rows"] = function(parts) parts.rows = {} end,
			["two rows"] = function(parts) parts.rows[2] = {} end,
			["text row"] = function(parts) parts.rows[1] = "row" end,
			["proxied row"] = function(parts) setmetatable(parts.rows[1], PROXY) end,
			["no action"] = function(parts) parts.rows[1].action = nil end,
			["no label"] = function(parts) parts.rows[1].label = nil end,
			["numeric label"] = function(parts) parts.rows[1].label = 5 end,
			["empty label"] = function(parts) parts.rows[1].label = "" end,
		}
		with_download(function(world)
			for name, damage in pairs(cases) do
				refuses(world, name, function(parts) parts.at_template = damage end, "render")
			end
		end)
	end)

	helpers.it("draws nothing from an item that is not the row it was given", function()
		local cases = {
			["no items"] = function(parts) parts.items = nil end,
			["proxied items"] = function(parts) setmetatable(parts.items, PROXY) end,
			["empty items"] = function(parts) parts.items = {} end,
			["two items"] = function(parts) parts.items[2] = {} end,
			["text item"] = function(parts) parts.items[1] = "item" end,
			["proxied item"] = function(parts) setmetatable(parts.items[1], PROXY) end,
			["other title"] = function(parts) parts.items[1].title = "Hide" end,
			["other action"] = function(parts) parts.items[1].fn = function() end end,
			["greyed item"] = function(parts) parts.items[1].disabled = true end,
			["extra field"] = function(parts) parts.items[1].checked = true end,
		}
		with_download(function(world)
			for name, damage in pairs(cases) do
				refuses(world, name, function(parts) parts.at_render = damage end)
			end
			refuses(world, "live item of a greyed row", function(parts)
				parts.disabled = true
				parts.at_render = function() parts.items[1].disabled = nil end
			end)
		end)
	end)
end)
