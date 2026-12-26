--- tests/unit/hotstrings/engine/catalogue/test_studio_ports.lua

--- ==============================================================================
--- MODULE: Studio Hotstrings Ports (Linux)
--- DESCRIPTION:
--- Replays the shared Studio hotstrings contract through the Linux ports: the
--- catalogue manager's effective gate, its « personal » and additional personal
--- categories, the shared terminator catalogue and word_reset's cascade bound.
--- ==============================================================================

local helpers = require("tests.helpers")
local StudioPorts = helpers.load_module("hotstrings.engine.catalogue.studio_ports")
local Reader = require("core.text.engine.toml_codec.reader")

--- The Linux deps over the contract's fakes.
--- @param fakes table
--- @return table deps
local function deps(fakes)
	local texts, categories = {}, {}
	for _, source in ipairs(fakes.personal) do
		texts[source.path] = source.text
		categories[source.group] = { path = source.path }
	end
	-- A catalogue category is no personal source.
	categories.magic_key = { path = "/usr/share/ergopti/magic_key.toml" }
	return {
		config = {
			is_section_enabled = function(group, section) return fakes.enabled[group .. "." .. section] == true end,
			get_categories = function() return categories end,
		},
		reader = {
			parse = function(path)
				if path == "/usr/share/ergopti/magic_key.toml" then error("a catalogue file was parsed") end
				if texts[path] == false then return {}, false end
				return fakes.parse_text(texts[path])
			end,
		},
		terminators = {
			get_terminator_defs = function() return fakes.terminators.defs end,
			is_terminator_enabled = function(key) return fakes.terminators.enabled[key] == true end,
			is_terminator_consume = function(key) return fakes.terminators.consume[key] == true end,
		},
		word_reset = { cascade_max_arrows = function() return fakes.cascade end },
	}
end

require("tests.lua.hotstrings.studio_hotstrings_contract").run(helpers, function(sections, fakes)
	local ok, answer_or_code, detail
	StudioPorts.read(sections, function(a, b, c) ok, answer_or_code, detail = a, b, c end, deps(fakes))
	return ok, answer_or_code, detail
end, Reader.parse_text)
