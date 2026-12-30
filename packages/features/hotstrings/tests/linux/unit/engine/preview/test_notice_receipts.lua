--- tests/unit/hotstrings/engine/preview/test_notice_receipts.lua

--- ==============================================================================
--- MODULE: Receipt Of A Notice Already Shown (Linux)
--- DESCRIPTION:
--- When the writer has named the reason of a refused change itself, the switch of
--- a preview and of the repeat key says so, and the menu shows no second notice
--- that would blame something else.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")

local PREVIEW = "hotstrings.engine.preview_settings"
local REPEAT = "hotstrings.engine.repeat_key"

--- Loads one module afresh, runs the body on it and puts the loaded one back.
local function fresh(name, body)
	local previous = package.loaded[name]
	package.loaded[name] = nil
	local ok, problem = pcall(function() body(require(name)) end)
	package.loaded[name] = previous
	if not ok then error(problem, 0) end
end

helpers.describe("a refused switch", function()
	for case, noticed in pairs({ ["was named by the writer"] = true, ["was not"] = false }) do
		helpers.it("of a preview says whether its reason " .. case, function()
			Seams.with_modules({ ["hotstrings.engine.matcher.preferences"] = {
				get = function() return true end,
				set_with_notice = function(_, _, told) if noticed then told() end; return false end,
			} }, function()
				fresh(PREVIEW, function(settings)
					helpers.assert_eq({ settings.toggle_with_notice("star") }, { false, noticed })
				end)
			end)
		end)

		helpers.it("of the repeat key says whether its reason " .. case, function()
			local Writer = require("core.text.engine.toml_codec.writer")
			local read, write = Writer.read_classified, Writer.batch_write
			Writer.read_classified = function() return "", "ok" end
			Writer.batch_write = function(_, _, _, _, _, _, told) if noticed then told() end; return false, "case twin" end
			local ok, problem = pcall(fresh, REPEAT, function(owner)
				helpers.assert_eq({ owner.toggle_with_notice() }, { false, noticed })
			end)
			Writer.read_classified, Writer.batch_write = read, write
			assert(ok, problem)
		end)
	end
end)
