--- tests/unit/shortcuts/keyboard/test_star_key_source_reason.lua

--- ==============================================================================
--- MODULE: Reason of the ★ Key Source
--- DESCRIPTION:
--- The source of the ★ key names a reason only when it is unavailable.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Reads the source over a native capture reporting `rows`.
--- @param rows table|nil
--- @param deps table|nil The daemon's collaborators.
--- @return table source
local function source_over(rows, deps)
	local names = { "layouts.adapters.xkb_capture", "shortcuts.engine.star_key_source" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	package.loaded["layouts.adapters.xkb_capture"] = {
		source_generation = function() return 4 end,
		direct_sources = function() return rows end,
	}
	package.loaded["shortcuts.engine.star_key_source"] = nil
	local ran, source = pcall(function()
		local Source = require("shortcuts.engine.star_key_source")
		if deps then Source.init(deps) end
		return Source.source()
	end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ran then error(source, 0) end
	return source
end

local ROWS = { { code = 46, text = "★", direct = true, dead = false } }

helpers.describe("★ key source: status and reason", function()
	helpers.it("a ready source has no reason (lua-success-errors)", function()
		local source = source_over(ROWS)
		helpers.assert_eq(source.status, "ready")
		helpers.assert_eq(source.reason, nil)
		helpers.assert_eq(#source.candidates, 1)
	end)

	helpers.it("a source without native rows says so (lua-success-errors)", function()
		local source = source_over(nil)
		helpers.assert_eq(source.status, "unavailable")
		helpers.assert_eq(source.reason, "direct-source-unavailable")
	end)

	helpers.it("an unqualified keyboard is named before the rest (lua-success-errors)", function()
		local source = source_over(ROWS, { input_source_receipt = function() return { generation = 1, ready = false } end })
		helpers.assert_eq(source.status, "unavailable")
		helpers.assert_eq(source.reason, "physical-origin-unqualified")
	end)
end)
