--- tests/unit/hotstrings/engine/catalogue/test_studio_ports.lua

--- ==============================================================================
--- MODULE: Studio Hotstrings Ports (macOS)
--- DESCRIPTION:
--- Replays the shared Studio hotstrings contract through the macOS ports: the
--- expander's group and section gates, the main personal file and the adopted
--- personal files, the shared terminator catalogue and the cascade bound.
--- ==============================================================================

local helpers = require("tests.helpers")
local StudioPorts = require("hotstrings.engine.catalogue.studio_ports")
local Reader = require("core.text.engine.toml_codec.reader")

--- The macOS deps over the contract's fakes.
--- @param fakes table
--- @return table deps
local function deps(fakes)
	local texts, main, adopted = {}, nil, {}
	for _, source in ipairs(fakes.personal) do
		texts[source.path] = source.text
		if source.group == "personal" then main = source.path
		else adopted[#adopted + 1] = { owner = source.group, path = source.path } end
	end
	return {
		keymap = {
			PERSONAL_GROUP_NAME = "personal",
			is_group_enabled = function() return true end,
			is_section_enabled = function(group, section) return fakes.enabled[group .. "." .. section] == true end,
			get_terminator_defs = function() return fakes.terminators.defs end,
			is_terminator_enabled = function(key) return fakes.terminators.enabled[key] == true end,
			is_terminator_consume = function(key) return fakes.terminators.consume[key] == true end,
			get_cascade_max_arrows = function() return fakes.cascade end,
		},
		personal = { adoptions = function() return adopted end },
		paths = { get = function(name) return name == "PersonalTomlPath" and (main or "/absent.toml") or nil end },
		exists = function(path) return texts[path] ~= nil end,
		reader = {
			parse = function(path)
				if texts[path] == false then return {}, false end
				return fakes.parse_text(texts[path])
			end,
		},
	}
end

require("tests.lua.hotstrings.studio_hotstrings_contract").run(helpers, function(sections, fakes)
	local ok, answer_or_code, detail
	StudioPorts.read(sections, function(a, b, c) ok, answer_or_code, detail = a, b, c end, deps(fakes))
	return ok, answer_or_code, detail
end, Reader.parse_text)
