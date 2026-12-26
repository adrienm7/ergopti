--- tests/support/hotstrings/editor_bridge_world.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Bridge World
--- DESCRIPTION:
--- Loads the personal hotstring editor bridge over a private folder holding a
--- real personal file, a page whose liveness a case can change at any question,
--- and recording stand-ins for the preferences, the engine catalogues and the
--- logger.
---
--- FEATURES & RATIONALE:
--- 1. The genuine TOML writer and reader run, behind copies a case may rewire.
--- 2. Every question the bridge asks the page goes through a hook, so a case can
---    close or replace the page in the middle of a check.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Recorder = require("tests.support.hotstrings.log_recorder")
local Files = require("tests.support.hotstrings.files")

local M = {}

M.APP = "hotstring_editor"
M.EPOCH = 51
M.SOURCE = '[_meta]\nsections_order = ["english"]\n[english]\n"old" = { output = "original" }\n'

local BRIDGE = "hotstrings.ui.hotstring_editor.bridge"
local SWAPPED = { BRIDGE, "hotstrings.ui.hotstring_editor.request_ports", "core.text.engine.toml_codec.writer",
	"core.text.engine.toml.reader", "core.text.engine.toml_codec", "core.text.engine.json",
	"core.ui.ui.webview_manager", "core.fs.adapters.storage", "gestures.engine.manager", "shortcuts.engine.workflows",
	"hotstrings.engine.catalogue.import_sources", "hotstrings.engine.priority", "hotstrings.engine.magic_key",
	"core.i18n.engine.i18n", "core.logger.engine.shim", "apps.ui.chooser", "clipboard.adapters.clipboard",
	"metrics.engine.transfer.host" }

local function copy(source)
	local out = {}
	for key, value in pairs(source) do out[key] = value end
	return out
end

--- A valid entry of the page's model.
--- @param overrides table|nil Fields to replace.
--- @return table
function M.entry(overrides)
	local entry = { trigger = "abc", output = "alphabet", is_word = true, auto_expand = false,
		is_case_sensitive = false, final_result = false, is_case_sensitive_strict = false }
	for key, value in pairs(overrides or {}) do entry[key] = value end
	return entry
end

--- A valid model of one section.
--- @param entries table|nil
--- @return table
function M.model(entries)
	return { sections_order = { "english" },
		sections = { english = { description = "English", entries = entries or { M.entry() } } } }
end

local function install_page(world)
	local page = { epoch = M.EPOCH, live = true, scripts = {} }
	world.page = page
	local manager = {
		current_epoch = function(app)
			if page.on_current_epoch then return page.on_current_epoch(app) end
			return page.epoch
		end,
		page_current = function(app, epoch)
			if page.on_page_current then return page.on_page_current(app, epoch) end
			return page.live and app == M.APP and epoch == page.epoch
		end,
		eval_js = function(app, script)
			page.scripts[#page.scripts + 1] = { app = app, script = script }
			if page.on_eval then return page.on_eval(script) end
			return true
		end,
	}
	world.manager = manager
	package.loaded["core.ui.ui.webview_manager"] = manager
end

local function install_doubles(world)
	world.stored, world.writes, world.enabled, world.reloads = {}, {}, {}, 0
	package.loaded["core.fs.adapters.storage"] = {
		get = function(key, default)
			if world.stored[key] == nil then return default end
			return world.stored[key]
		end,
		set = function(key, value)
			if world.refuse_storage then return false end
			world.stored[key] = value
			return true
		end,
	}
	package.loaded["gestures.engine.manager"] = { get_hotstring_action_choices = function()
		return { { value = "select_all" } }
	end }
	package.loaded["shortcuts.engine.workflows"] = { choices = function() return world.workflows end }
	package.loaded["hotstrings.engine.catalogue.import_sources"] = { detected = function()
		return Json.array({ "tool" })
	end }
	world.priority = { source_priority = function(category)
		world.priority_category = category
		return 42
	end }
	package.loaded["hotstrings.engine.priority"] = world.priority
	package.loaded["hotstrings.engine.magic_key"] = {
		get = function() return "K" end, marker = function() return "M" end }
	world.i18n = { get = function(key) return "T:" .. key end }
	package.loaded["core.i18n.engine.i18n"] = world.i18n
end

local function install_codecs(world)
	local real_writer = require("core.text.engine.toml_codec.writer")
	world.writer = copy(real_writer)
	world.writer.write = function(path, data, ...)
		world.writes[#world.writes + 1] = data
		if world.on_write then return world.on_write(real_writer.write, path, data, ...) end
		return real_writer.write(path, data, ...)
	end
	-- The driver's reader forwards to the shared one through a metatable.
	local real_reader = require("core.text.engine.toml.reader")
	world.reader = { parse = real_reader.parse, parse_text = real_reader.parse_text }
	world.codec = copy(require("core.text.engine.toml_codec"))
	package.loaded["core.text.engine.toml_codec.writer"] = world.writer
	package.loaded["core.text.engine.toml.reader"] = world.reader
	package.loaded["core.text.engine.toml_codec"] = world.codec
end

local function install_logger(world)
	local logger, said = Recorder.recorder()
	local debugs = {}
	logger.debug = function(source, format, ...) debugs[#debugs + 1] = "debug " .. source .. " " .. format:format(...) end
	package.loaded["core.logger.engine.shim"] = logger
	world.said = function() return said() .. "\n" .. table.concat(debugs, "\n") end
end

local function facade(world)
	world.state = { config = {
		get_config_dir = function(...)
			assert(select("#", ...) == 0, "the config module's functions take no receiver")
			return world.dir
		end,
		reload = function() world.reloads = world.reloads + 1 end,
		enable_new_sections = function(category, names)
			world.enabled[#world.enabled + 1] = { category = category, names = names }
			return true
		end,
	} }
	world.context = { app_name = M.APP, epoch = M.EPOCH }
	function world.put(content) Files.write(world.path, content) end
	function world.read() return Files.read(world.path) end
	function world.ready(context) return world.bridge.push_init(world.state, context or world.context) end
	function world.send(action, data, context)
		return world.bridge.on_message({ action = action, data = data }, world.state, context or world.context)
	end
	function world.save(model, context) return world.send("save", model or M.model(), context) end
	--- Decodes the argument of the last initData call.
	function world.payload()
		for index = #world.page.scripts, 1, -1 do
			local encoded = world.page.scripts[index].script:match("window%.initData%((.*)%)$")
			if encoded then return Json.decode(encoded) end
		end
		return nil
	end
	--- Whether the last logged lines hold a plain text.
	function world.logged(text) return world.said():find(text, 1, true) ~= nil end
end

--- Loads the bridge in a fresh world, runs `body(world)`, then restores.
--- @param body function
function M.with(body)
	local saved = {}
	for _, name in ipairs(SWAPPED) do saved[name] = package.loaded[name] end
	local world = {}
	world.dir = os.tmpname()
	os.remove(world.dir)
	local Shell = require("core.process.adapters.shell_runner")
	assert(Shell.run("/usr/bin/env mkdir " .. Shell.quote(world.dir)))
	world.path = world.dir .. "/personal.toml"
	local ok, problem = xpcall(function()
		install_logger(world)
		package.loaded["hotstrings.ui.hotstring_editor.request_ports"] = nil
		install_page(world)
		install_doubles(world)
		install_codecs(world)
		facade(world)
		world.put(M.SOURCE)
		world.bridge = helpers.load_module(BRIDGE)
		body(world)
	end, debug.traceback)
	for _, name in ipairs(SWAPPED) do package.loaded[name] = saved[name] end
	Shell.run("/usr/bin/env rm -rf " .. Shell.quote(world.dir))
	if not ok then error(problem, 0) end
end

return M
