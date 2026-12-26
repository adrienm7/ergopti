--- tests/support/hotstrings/magic_key_world.lua

--- ==============================================================================
--- MODULE: Magic Key World
--- DESCRIPTION:
--- The magic key owner over a chosen configuration, keymap and stored choice,
--- with the shared rules and registry it reads.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logs = require("tests.support.hotstrings.log_recorder")
local RealFiles = require("core.fs.adapters.file_system")

local M = {}

local NAMES = { "core.fs.adapters.file_system", "core.text.engine.toml_codec.writer", "settings.engine.paths",
	"layouts.engine.registry.emulation", "layouts.adapters.keyboard_layout",
	"hotstrings.engine.matcher.preferences", "menu.engine.manifest_reader", "core.logger.engine.shim",
	"settings.engine.migration.outdated" }

--- The doubles of one case.
local function doubles(w, logger)
	local manifest = require("menu.engine.manifest_reader")
	local writer = require("core.text.engine.toml_codec.writer")
	return {
		["core.logger.engine.shim"] = logger,
		["menu.engine.manifest_reader"] = setmetatable({
			default_for = function(path)
				if path == "hotstrings.trigger_char" then return w.manifest end
				return manifest.default_for(path)
			end,
		}, { __index = manifest }),
		["core.fs.adapters.file_system"] = setmetatable({
			read = function(path)
				if path:find("magic_key.json", 1, true) then
					w.rule_reads = w.rule_reads + 1
					if w.case.rules == false then return nil end
				end
				if path:find("physical_keys.json", 1, true) then
					if w.case.keys == false then return nil end
					if w.case.keys then return w.case.keys end
				end
				return RealFiles.read(path)
			end,
		}, { __index = RealFiles }),
		["core.text.engine.toml_codec.writer"] = setmetatable({
			read_classified = function() return w.case.content or "", w.case.status or "ok", w.case.detail end,
		}, { __index = writer }),
		["settings.engine.paths"] = { config = function(name) return "/config/" .. name end },
		["layouts.engine.registry.emulation"] = { configured_base = function(config)
			w.config = config
			return w.case.emulated
		end },
		["layouts.adapters.keyboard_layout"] = {
			base_symbol = function(code)
				w.asked[#w.asked + 1] = code
				if w.case.silent then return nil end
				-- The key an AZERTY puts « ù » on (KEY_APOSTROPHE), beside its « m ».
				local text = ({ [40] = "ù", [39] = "m", [16] = "a", [17] = "z", [30] = "q" })[code]
				return text and { text = text, dead = w.case.dead } or nil
			end,
		},
		["hotstrings.engine.matcher.preferences"] = {
			is_explicit = function() return w.stored ~= nil end,
			get = function() return w.stored or w.manifest end,
			set = function(_, value)
				if w.case.refuse then return false end
				w.stored = value ~= w.manifest and value or nil
				return true
			end,
		},
	}
end

--- Runs body(magic, world, said) over a fresh owner.
--- @param case table { status, detail, keys, rules, emulated, dead, silent, manifest, stored, refuse }
--- @param body function
function M.run(case, body)
	local logger, said = Logs.recorder()
	local w = { case = case, asked = {}, rule_reads = 0, stored = case.stored,
		manifest = case.manifest or require("menu.engine.manifest_reader").default_for("hotstrings.trigger_char") }
	local made = doubles(w, logger)
	local saved = {}
	for _, name in ipairs(NAMES) do saved[name] = package.loaded[name] end
	for _, name in ipairs(NAMES) do package.loaded[name] = made[name] end
	local ok, problem = pcall(function()
		body(helpers.fresh_module("hotstrings.engine.magic_key"), w, said)
	end)
	for _, name in ipairs(NAMES) do package.loaded[name] = saved[name] end
	if not ok then error(problem, 0) end
end

return M
