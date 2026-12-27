--- tests/unit/shortcuts/engine/keep_awake/test_w3_auto_click_reset_holders.lua

--- ==============================================================================
--- MODULE: Auto-Clicker Reset and Its Earlier Library
--- DESCRIPTION:
--- A library handed out before a reset of the anti-sleep owner keeps no
--- subscriber and no cached document.
--- ==============================================================================

local helpers = require("tests.helpers")

local SUBJECT = "shortcuts.engine.actions.auto_click"
local REPLACED = { SUBJECT, "core.logger.engine.shim", "settings.engine.paths", "core.fs.adapters.file_system" }

local CONFIG = "/tmp/ergopti_reset_config"

--- Loads a fresh owner whose presets document lives in memory.
local function with(body)
	helpers.with_stub_scope(REPLACED, function()
		local files = {}
		local quiet = {}
		for _, level in ipairs({ "debug", "info", "warn", "error" }) do quiet[level] = function() end end
		package.loaded["core.logger.engine.shim"] = quiet
		package.loaded["settings.engine.paths"] = {
			get_config_dir = function() return CONFIG end,
			ensure_dir = function() return true end,
		}
		package.loaded["core.fs.adapters.file_system"] = {
			exists = function(path) return files[path] ~= nil end,
			read = function(path)
				if path:sub(1, #CONFIG) == CONFIG then return files[path] end
				local handle = io.open(path, "r")
				if not handle then return nil end
				local text = handle:read("*a")
				handle:close()
				return text
			end,
			write = function(path, text)
				files[path] = text
				return true
			end,
		}
		package.loaded[SUBJECT] = nil
		body(require(SUBJECT), files)
	end)
end

helpers.describe("anti-sleep owner reset", function()
	helpers.it("leaves an earlier library without subscribers or cached document", function()
		with(function(Mode, files)
			local earlier = Mode.library()
			local changes = 0
			earlier.on_change(function() changes = changes + 1 end)
			Mode.edit("set_active", "vscode")
			helpers.assert_eq(changes, 1)
			Mode._reset()
			for path in pairs(files) do files[path] = nil end
			helpers.assert_eq(earlier.document().active, "simple")
			earlier.changed()
			helpers.assert_eq(changes, 1)
		end)
	end)
end)
