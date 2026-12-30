--- _shared/tests/lua/menu_renderer/renderer_mut_row_faults.lua

--- ==============================================================================
--- MODULE: Renderer Mutation Fault Data
--- DESCRIPTION:
--- The malformed rows and platform declarations that several renderer contracts
--- feed to the reader under test.
--- ==============================================================================

local M = {}

--- A new list of the native rows every row reader refuses.
--- @param noop function A callback, for the rows that carry one.
--- @param extra table The refused rows of one contract only.
--- @return table rows
function M.rows(noop, extra)
	local rows = { "text", 5, setmetatable({ title = "A" }, {}), {}, { title = "" }, { title = 5 },
		{ title = "A", label = "A" }, { title = "A", tooltip = 5 }, { title = "A", tooltip = false },
		{ title = "A", joins_reload = false }, { title = "A", joins_reload = 1 },
		{ title = "A", bypasses_reload = false }, { title = "A", bypasses_reload = 1 },
		{ title = "A", radio = true }, { title = "A", radio = false, checked = true },
		{ title = "A", fn = "text" }, { title = "A", menu = "text" },
		{ title = "A", fn = noop, menu = {} }, { title = "A", checked = 1 }, { title = "A", disabled = 1 },
		{ title = "A", image = 5 }, { title = "A", image = false },
		{ title = "-", fn = noop }, { title = "-", menu = {} }, { title = "-", checked = false },
		{ title = "-", disabled = false }, { title = "-", image = "x" },
		{ title = "A", menu = { { title = "" } } } }
	for _, row in ipairs(extra) do rows[#rows + 1] = row end
	return rows
end

--- A new list of the platform declarations every composition row refuses.
--- @param NONE any The fixture's « remove this key » mark.
--- @param extra table The refused changes of one row type only.
--- @return table changes
function M.platform_changes(NONE, extra)
	local changes = {
		{ unavailable = "grey" }, { unavailable = "hide", platforms = NONE }, { platforms = { "hs" } },
		{ platforms = {} }, { platforms = 5 }, { platforms = setmetatable({ "linux" }, {}) },
		{ platforms = { "linux", "beos" }, unavailable = NONE }, { platforms = { "linux", "linux" } },
		{ platforms = { "linux", "hs", "ahk" } }, { platforms = { "linux", x = "hs" } },
		{ platforms = { [1] = "linux", [3] = "hs" } },
	}
	for _, change in ipairs(extra) do changes[#changes + 1] = change end
	return changes
end

--- The count policy of the captions that show a number.
M.COUNT_POLICY = { value_getter = "n", present_getter = "p", format = "%s (%s)", maximum = 9,
	visibility = { ahk = "available", hs = "available", linux = "always" },
	style = { ahk = "space", hs = "space", linux = "decimal" } }

return M
