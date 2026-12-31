--- tests/unit/menu/engine/test_personal_info_source_admission_mut.lua

--- ==============================================================================
--- MODULE: Personal Information Editor Source Behaviour
--- DESCRIPTION:
--- Each admission condition of the single editor declaration and each change
--- that makes the retained predicate answer false.
--- ==============================================================================

local helpers = require("tests.helpers")
local Source = require("menu.engine.frames.personal_info_source")
local COMMAND = require("settings._generated.keys").COMMAND

local FACADE = "menu.engine.manifest_menu"
local KEY = "personal_info_editor_frame"

local function world()
	local platforms = { "hs", "linux" }
	local declaration = { type = "command", id = COMMAND.PERSONAL_INFO_EDITOR_OPEN, i18n = "k",
		platforms = platforms, unavailable = "hide" }
	local source = { declaration }
	local root = { [KEY] = source }
	local w = { platforms = platforms, declaration = declaration, source = source, root = root, asked = {} }
	w.renderer = {
		template_rows = function() end,
		get_root = function() if w.on_root then w.on_root() end; return w.root end,
		get_array = function(name)
			w.asked[#w.asked + 1] = name
			if w.on_array then w.on_array() end
			if name == KEY then return w.source end
		end,
	}
	return w
end

--- Runs body with `renderer` registered as the facade.
local function registered(renderer, body)
	local saved = package.loaded[FACADE]
	package.loaded[FACADE] = renderer
	local ok, err = pcall(body)
	package.loaded[FACADE] = saved
	if not ok then error(err, 0) end
end

helpers.describe("personal info source: admission", function()
	helpers.it("answers a live predicate and the renderer template", function()
		local w = world()
		registered(w.renderer, function()
			local current, template = Source.read(w.renderer)
			helpers.assert_eq(current(), true)
			helpers.assert_true(template == w.renderer.template_rows)
			helpers.assert_eq(w.asked[1], KEY)
		end)
	end)

	helpers.it("refuses a renderer that is not the registered facade", function()
		local w = world()
		registered(world().renderer, function() helpers.assert_nil(Source.read(w.renderer)) end)
		registered(nil, function() helpers.assert_nil(Source.read(w.renderer)) end)
		registered(nil, function() helpers.assert_nil(Source.read(nil)) end)
		local meta = setmetatable(world().renderer, {})
		registered(meta, function() helpers.assert_nil(Source.read(meta)) end)
		registered("x", function() helpers.assert_nil(Source.read("x")) end)
	end)

	helpers.it("refuses a renderer without its three owners", function()
		for _, name in ipairs({ "template_rows", "get_root", "get_array" }) do
			local w = world()
			w.renderer[name] = true
			registered(w.renderer, function() helpers.assert_nil(Source.read(w.renderer), name) end)
		end
	end)

	helpers.it("refuses every malformed declaration", function()
		local bad = {
			root_text = function(w) w.root = "x" end,
			root_number = function(w) w.root = 5 end,
			source_number = function(w) w.source = 5; w.root[KEY] = 5 end,
			declaration_number = function(w) w.source[1] = 5 end,
			platforms_number = function(w) w.declaration.platforms = 5 end,
			root_meta = function(w) setmetatable(w.root, {}) end,
			source_text = function(w) w.source = "x" end,
			source_meta = function(w) setmetatable(w.source, {}) end,
			source_other = function(w) w.root[KEY] = { w.declaration } end,
			source_empty = function(w) w.source[1] = nil end,
			source_two = function(w) w.source[2] = w.declaration end,
			source_key = function(w) w.source.extra = 1 end,
			declaration_text = function(w) w.source[1] = "x" end,
			declaration_meta = function(w) setmetatable(w.declaration, {}) end,
			type = function(w) w.declaration.type = "check" end,
			id = function(w) w.declaration.id = "other" end,
			i18n_number = function(w) w.declaration.i18n = 3 end,
			i18n_empty = function(w) w.declaration.i18n = "" end,
			unavailable = function(w) w.declaration.unavailable = "grey" end,
			extra_field = function(w) w.declaration.label = "x" end,
			missing_platforms = function(w) w.declaration.platforms = nil end,
			platforms_meta = function(w) setmetatable(w.platforms, {}) end,
			platforms_first = function(w) w.platforms[1] = "linux" end,
			platforms_second = function(w) w.platforms[2] = "hs" end,
			platforms_third = function(w) w.platforms[3] = "ahk" end,
			platforms_key = function(w) w.platforms.x = "ahk" end,
		}
		for name, mutate in pairs(bad) do
			local w = world()
			mutate(w)
			registered(w.renderer, function() helpers.assert_nil(Source.read(w.renderer), name) end)
		end
	end)

	helpers.it("refuses a root or array that changes between two reads", function()
		for _, field in ipairs({ "root", "source" }) do
			local w = world()
			registered(w.renderer, function()
				local reads = 0
				w[field == "root" and "on_root" or "on_array"] = function()
					reads = reads + 1
					if reads == 2 then w[field] = field == "root" and { [KEY] = w.source } or { w.declaration } end
				end
				helpers.assert_nil(Source.read(w.renderer), field)
			end)
		end
	end)
end)

helpers.describe("personal info source: admission", function()
	helpers.it("refuses when the facade moves while the owners are read", function()
		for _, hook in ipairs({ "on_root", "on_array" }) do
			local w = world()
			registered(w.renderer, function()
				w[hook] = function() w.renderer.template_rows = function() end end
				helpers.assert_nil(Source.read(w.renderer), hook)
			end)
		end
	end)
end)

helpers.describe("personal info source: currency", function()

	helpers.it("calls no owner once the facade moved", function()
		local w = world()
		registered(w.renderer, function()
			local current = Source.read(w.renderer)
			local roots = 0
			w.on_root = function() roots = roots + 1 end
			local asked = #w.asked
			w.renderer.template_rows = function() end
			helpers.assert_eq(current(), false)
			helpers.assert_eq({ roots, #w.asked }, { 0, asked })
		end)
	end)

	helpers.it("turns false on each later change", function()
		local moves = {
			unregistered = function() package.loaded[FACADE] = {} end,
			template = function(w) w.renderer.template_rows = function() end end,
			get_root = function(w) local root = w.root; w.renderer.get_root = function() return root end end,
			get_array = function(w) local source = w.source; w.renderer.get_array = function() return source end end,
			renderer_meta = function(w) setmetatable(w.renderer, {}) end,
			root = function(w) w.root = { [KEY] = w.source } end,
			array = function(w) w.source = { w.declaration } end,
			root_meta = function(w) setmetatable(w.root, {}) end,
			root_field = function(w) w.root[KEY] = {} end,
			source_meta = function(w) setmetatable(w.source, {}) end,
			declaration = function(w)
				local copy = {}
				for k, v in pairs(w.declaration) do copy[k] = v end
				w.source[1] = copy
			end,
			source_extra = function(w) w.source[2] = {} end,
			declaration_meta = function(w) setmetatable(w.declaration, {}) end,
			platforms_meta = function(w) setmetatable(w.platforms, {}) end,
			value = function(w) w.declaration.i18n = "z" end,
			added = function(w) w.declaration.more = 1 end,
			removed = function(w) w.declaration.i18n = nil end,
			platform_extra = function(w) w.platforms[3] = "ahk" end,
			platform_first = function(w) w.platforms[1] = "ahk" end,
			platform_second = function(w) w.platforms[2] = "ahk" end,
			during_read = function(w) w.on_array = function() w.renderer.template_rows = function() end end end,
		}
		for name, move in pairs(moves) do
			local w = world()
			registered(w.renderer, function()
				local current = Source.read(w.renderer)
				helpers.assert_eq(current(), true, name)
				move(w)
				helpers.assert_eq(current(), false, name)
			end)
		end
	end)
end)
