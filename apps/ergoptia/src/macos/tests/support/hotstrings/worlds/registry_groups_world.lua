--- tests/support/hotstrings/worlds/registry_groups_world.lua

--- ==============================================================================
--- MODULE: Registry Groups World (macOS test support)
--- DESCRIPTION:
--- The real registry and group owner over TOML documents held in memory, with a
--- scripted user-override file and settings store, and every registry log line.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local OWNED = {
	"hotstrings.engine.expander.registry", "hotstrings.engine.expander.registry_groups",
	"hotstrings.engine.expander.registry_index", "hotstrings.engine.expander.terminators",
	"hotstrings.engine.expander.state", "hotstrings.engine.expander.utils",
	"core.text.engine.toml.reader", "hotstrings.engine.catalogue.config",
	"core.fs.adapters.storage", "hotstrings.engine.expander.language_filter", "settings.engine.paths", "core.logger.engine.logger", "core.lifecycle.engine.init_guard",
	"core.text.engine.toml_codec.writer", "hotstrings.engine.catalogue.readable_source",
	"hotstrings.engine.catalogue.damaged_files",
}

M.STAR = "\u{2605}"

local function recording_logger(w)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success" }) do
		logger[level] = function(log, message, ...)
			if log ~= "keymap.registry" then return end
			w.lines[#w.lines + 1] = level .. " " .. string.format(message, ...)
		end
	end
	return logger
end

local function helpers_of(w)
	--- Counts the log lines holding `fragment`.
	function w.logged(fragment)
		local count = 0
		for _, line in ipairs(w.lines) do
			if line:find(fragment, 1, true) then count = count + 1 end
		end
		return count
	end
	--- The live mappings by trigger.
	function w.live()
		local out = {}
		for _, mapping in ipairs(w.state.mappings) do out[mapping.trigger] = mapping end
		return out
	end
	--- Stores a TOML document: `sections` maps a name to its entries.
	function w.file(path, order, sections, meta)
		w.files[path] = { sections_order = order, sections = sections, meta = meta }
	end
end

--- Runs `body(world)` over a fresh registry.
--- @param options table|nil { uninitialized = boolean }
--- @param body function
function M.with(options, body)
	options = options or {}
	local w = { files = {}, lines = {}, overrides = {}, parsed = {}, config_dir = "/users/me/config" }
	helpers.provide_timings()
	helpers.with_fresh_modules(OWNED, function()
		package.loaded["core.logger.engine.logger"] = recording_logger(w)
		package.loaded["core.text.engine.toml.reader"] = { parse = function(path)
			w.parsed[#w.parsed + 1] = path
			local data = w.files[path]
			if data == "throw" then error("unreadable disk") end
			return data, data ~= nil and data ~= "partial"
		end }
		package.loaded["hotstrings.engine.catalogue.config"] = {
			get_user_override = function(group, section)
				return w.overrides[group .. "/" .. tostring(section)]
			end,
		}
		-- A document held in memory is a file that exists and cannot be read as text.
		local writer = require("core.text.engine.toml_codec.writer")
		local read_classified = writer.read_classified
		package.loaded["core.text.engine.toml_codec.writer"] = setmetatable({ read_classified = function(path, ...)
			if w.files[path] ~= nil then return nil, "error", "held in memory" end
			return read_classified(path, ...)
		end }, { __index = writer })
		package.loaded["settings.engine.paths"] = { get_config_dir = function() return w.config_dir end }
		local State = helpers.load_with_stubs("hotstrings.engine.expander.state")
		local Registry = require("hotstrings.engine.expander.registry")
		w.registry = Registry
		w.groups = require("hotstrings.engine.expander.registry_groups")
		w.state = State.new({ trigger_char = M.STAR, expansion_delay = 0.4 }, {})
		helpers_of(w)
		if not options.uninitialized then assert(Registry.init(w.state) == true) end
		body(w)
	end)
end

--- Declares a case over a fresh registry holding one programmatic rule, in the
--- group "owner".
function M.rule_case(name, body)
	helpers.it(name, function()
		M.with(nil, function(world)
			world.groups.register_lua_group("owner", "Owner", {})
			world.groups.set_group_context("owner")
			world.registry.add("original", "Original", { is_case_sensitive = true })
			world.groups.set_group_context(nil)
			world.registry.sort_mappings()
			body(world, world.groups)
		end)
	end)
end

return M
