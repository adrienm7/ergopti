--- tests/support/hotstrings/worlds/damaged_file_world.lua

--- ==============================================================================
--- MODULE: Damaged File World (macOS test support)
--- DESCRIPTION:
--- The real registry over real files on disk, with every log line it writes and
--- every notification it sends kept for the tests of damaged hotstring files.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"hotstrings.engine.expander.registry",
	"hotstrings.engine.expander.registry_groups",
	"hotstrings.engine.expander.registry_index",
	"hotstrings.engine.expander.terminators",
	"hotstrings.engine.expander.state",
	"hotstrings.engine.expander.utils",
	"hotstrings.engine.catalogue.readable_source",
	"hotstrings.engine.catalogue.damaged_files",
	"core.text.engine.toml.reader",
	"core.timing.engine.timings",
	"core.ui.engine.notifications",
	"core.i18n.engine.i18n",
	"hotstrings.engine.catalogue.config",
	"settings.engine.paths",
}

local M = {}

--- One entry of a hotstring file.
function M.row(trigger) return '"' .. trigger .. '" = { output = "y" }' end

--- A personal-style file whose one section holds the given lines.
function M.source(...)
	return table.concat({ "[_meta]", 'sections_order = ["a"]', "[[a]]", table.concat({ ... }, "\n"), "" }, "\n")
end

function M.write(path, content)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(content))
	assert(handle:close())
end

--- @param callback function callback(registry, state, logged_lines, sent_notices)
function M.with_registry(callback)
	return helpers.with_fresh_modules(OWNED, function()
		package.loaded["hotstrings.engine.catalogue.config"] = { get_user_override = function() return nil end }
		package.loaded["settings.engine.paths"] = { get_config_dir = function() return "/virtual/config/" end }
		local State = helpers.load_with_stubs("hotstrings.engine.expander.state")
		package.loaded["core.timing.engine.timings"] = { sec = function() return 0.01 end, count = function() return 1 end }
		local sent = {}
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(text) sent[#sent + 1] = text; return true end,
		}
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key .. "|{1}|{2}" end }
		local Logger = require("core.logger.engine.logger")
		local lines, warn, fail = {}, Logger.warn, Logger.error
		local function keep(_, format, ...) lines[#lines + 1] = string.format(format, ...) end
		Logger.warn, Logger.error = keep, keep
		local ok, problem = pcall(function()
			local Registry = require("hotstrings.engine.expander.registry")
			local state = State.new({ trigger_char = "★", expansion_delay = 0.4 }, {})
			helpers.assert_eq(Registry.init(state), true)
			callback(Registry, state, lines, sent)
		end)
		Logger.warn, Logger.error = warn, fail
		if not ok then error(problem, 0) end
	end)
end

return M
