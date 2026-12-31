-- common/layouts/engine/layout/number_row_policy.lua
-- ============================================================================
-- MODULE: Number Row Policy
-- DESCRIPTION:
-- Validates number-row intent and source-scoped capability. Native adapters
-- retain physical descriptors, emission, persistence and lifecycle ownership.
-- ============================================================================

local ConfigKeys = require("settings._generated.keys")

local M = {}

function M.mode(value)
	if value == "native" or value == "digits" or value == "symbols" then return value end
	return nil
end

local function descriptor(value)
	return type(value) == "table" and (
		(value.Kind == "text" and type(value.Text) == "string" and value.Text ~= "")
		or (value.Kind == "dead" and type(value.Action) == "string" and value.Action ~= ""
			and type(value.State) == "string" and value.State ~= ""
			and type(value.Text) == "string" and value.Text ~= "")
	)
end

--- Resolves the source level; a dead-key action retains its native machine.
function M.symbols_shift(digit, plain, shifted)
	if type(digit) ~= "string" or not digit:match("^%d$")
		or not descriptor(plain) or not descriptor(shifted) then return nil end
	local plain_digit = plain.Kind == "text" and plain.Text == digit
	local shifted_digit = shifted.Kind == "text" and shifted.Text == digit
	if plain_digit == shifted_digit then return nil end
	return plain_digit
end

-- What one level of a row key holds: "d" its own digit, "s" another character
-- or a dead key, "n" nothing.
local function level_class(digit, value)
	if not descriptor(value) then return "n" end
	return (value.Kind == "text" and value.Text == digit) and "d" or "s"
end

local AVAILABILITY = {
	sd = { digits = "", symbols = "already_symbols_first" },
	ds = { digits = "already_digits_first", symbols = "" },
	dd = { digits = "digits_on_both", symbols = "digits_on_both" },
	ss = { digits = "symbols_on_both", symbols = "symbols_on_both" },
	dn = { digits = "incomplete", symbols = "incomplete" },
	nd = { digits = "incomplete", symbols = "incomplete" },
}

--- Which ordering options can make the row's base level differ from Shift,
--- from the ten digit keys of the effective layout (keys 1 to 0, each
--- { plain = descriptor, shift = descriptor }). "" means usable; otherwise the
--- refusal reason. Keys that disagree are "mixed" and refuse both options.
function M.availability(levels)
	if type(levels) ~= "table" or #levels ~= 10 then
		error("The number-row availability needs the ten digit keys.")
	end
	local first, mixed = nil, false
	for index, key in ipairs(levels) do
		local digit = tostring(index % 10)
		local plain = type(key) == "table" and key.plain or nil
		local shift = type(key) == "table" and key.shift or nil
		local class = level_class(digit, plain) .. level_class(digit, shift)
		if first == nil then first = class elseif class ~= first then mixed = true end
	end
	if mixed then return { digits = "mixed", symbols = "mixed" } end
	local found = AVAILABILITY[first]
	if found then return { digits = found.digits, symbols = found.symbols } end
	return { digits = "no_digits", symbols = "no_digits" }
end

--- The ordering that applies on the effective layout: the stored choice, or
--- "native" while it cannot reorder this layout (it stays stored).
function M.effective(mode, availability)
	mode = M.mode(mode)
	if mode == nil or mode == "native" then return { mode = "native", reason = "" } end
	local reason = availability[mode]
	if reason == "" then return { mode = mode, reason = "" } end
	return { mode = "native", reason = reason }
end

--- Whether the three edge keys can join the ordering in effect: each must type
--- something on both levels, and not the same thing. "" when they can, else
--- "no_ordering", "edges_incomplete" or "edges_same".
function M.edges_availability(edges, ordering)
	if type(edges) ~= "table" or #edges ~= 3 then
		error("The edge-key availability needs the three edge keys.")
	end
	ordering = M.mode(ordering)
	if ordering == nil or ordering == "native" then return "no_ordering" end
	for _, key in ipairs(edges) do
		local plain = type(key) == "table" and key.plain or nil
		local shift = type(key) == "table" and key.shift or nil
		if not descriptor(plain) or not descriptor(shift) then return "edges_incomplete" end
		if plain.Kind == shift.Kind and plain.Text == shift.Text then return "edges_same" end
	end
	return ""
end

function M.capable(platform, mode, symbols)
	if not M.mode(mode) then return false end
	if mode == "native" then return platform == "ahk" or platform == "hs" or platform == "linux" end
	return platform == "ahk" and (mode == "digits" or symbols == true)
end

local function integer(value)
	return type(value) == "number" and value >= 0 and value <= 9007199254740991 and value % 1 == 0
end

function M.ready(snapshot, value)
	if type(snapshot) ~= "table" or not M.mode(snapshot.mode) or not M.mode(value)
		or type(snapshot.owner) ~= "table" or type(snapshot.native_owner) ~= "table" then return false end
	local source = snapshot.source
	if type(source) ~= "table" and not (type(source) == "string" and source ~= "")
		and not (type(source) == "number" and source ~= 0 and source % 1 == 0 and math.abs(source) <= 9007199254740991) then return false end
	for _, field in ipairs({ "generation", "lifecycle" }) do
		if not integer(snapshot[field]) then return false end
	end
	if type(snapshot.hkl) ~= "number" or snapshot.hkl == 0 or snapshot.hkl % 1 ~= 0
		or math.abs(snapshot.hkl) > 9007199254740991 then return false end
	for _, field in ipairs({ "master", "paused", "symbols", "blocked", "caps" }) do
		if type(snapshot[field]) ~= "boolean" then return false end
	end
	-- A pause admits the choice (EDD-1): the paused driver types nothing, and the
	-- resume reads the stored row. A pause that is not a boolean is refused above.
	return snapshot.master and not snapshot.blocked and M.capable(snapshot.platform, value, snapshot.symbols)
end

function M.intent(expected, current, value)
	if not M.ready(expected, value) or not M.ready(current, value) then return false end
	-- A pause or resume between the capture and the write retires the capture.
	for _, field in ipairs({ "owner", "source", "native_owner", "generation", "lifecycle", "hkl", "platform", "mode",
		"paused", "symbols", "caps" }) do
		if expected[field] ~= current[field] then return false end
	end
	return true
end

--- The rows of a driver that applies the options to the layout it types with.
--- The choice and the switch read and write through `live`; where the options cannot
--- be applied now the rows stay drawn, grayed, with the reason `live.reason_key`
--- (the stored choice is still shown, never replaced by "native").
--- @param renderer table Shared menu renderer (choice_row, check_row).
--- @param choices table The declared choices, already checked.
--- @param live table { available, reason_key, get_order(), get_edges(), set_order(value), set_edges(boolean) }
--- @return table rows Empty when the declaration or `live` is not what this expects.
function M.live_rows(renderer, choices, live)
	if type(live) ~= "table" or type(live.get_order) ~= "function" or type(live.get_edges) ~= "function"
		or type(live.set_order) ~= "function" or type(live.set_edges) ~= "function"
		or (live.available ~= true and type(live.reason_key) ~= "string") then return {} end
	local row = renderer.choice_row("number_row_policy_rows", ConfigKeys.COMMAND.NUMBER_ROW_MODE,
		{ [ConfigKeys.COMMAND.NUMBER_ROW_MODE] = function(value)
			live.set_order(value)
			return true
		end },
		{ [ConfigKeys.KEY.LAYOUT_DIRECT_ACCESS_DIGITS] = live.get_order })
	if type(row) ~= "table" or type(row.items) ~= "table" or #row.items ~= #choices then return {} end
	for index, item in ipairs(row.items) do
		if type(item) ~= "table" then return {} end
		if live.available ~= true then
			item.action = nil
			item.disabled = true
			if choices[index].value ~= "native" then item.disabled_reason_key = live.reason_key end
		end
	end
	local check = renderer.check_row("number_row_policy_rows", ConfigKeys.COMMAND.NUMBER_ROW_EDGES,
		{ number_row_edges = function()
			live.set_edges(not live.get_edges())
			return true
		end },
		{ number_row_edges_enabled = live.get_edges })
	if type(check) ~= "table" then return {} end
	if live.available ~= true then
		check.action = nil
		check.disabled = true
		check.disabled_reason_key = live.reason_key
	end
	return { row, check }
end

--- Reports actual native posture without claiming or saving a Lua preference.
--- Unknown personal fields remain entirely outside this read-only provider.
function M.native_rows(renderer, commands, live)
	if type(renderer) ~= "table" or type(renderer.choice_row) ~= "function"
		or type(renderer.get_array) ~= "function" or type(commands) ~= "table"
		or type(commands[ConfigKeys.COMMAND.NUMBER_ROW_MODE]) ~= "function"
		or type(commands[ConfigKeys.COMMAND.NUMBER_ROW_EDGES]) ~= "function" then return {} end
	local definitions = renderer.get_array("number_row_policy_rows")
	local declaration = type(definitions) == "table" and #definitions == 2 and definitions[1]
	local edges = type(definitions) == "table" and definitions[2]
	if type(edges) ~= "table" or edges.type ~= "check" or edges.path ~= ConfigKeys.KEY.LAYOUT_NUMBER_ROW_REORDER_EDGES
		or edges.id ~= ConfigKeys.COMMAND.NUMBER_ROW_EDGES then return {} end
	local choices = type(declaration) == "table" and declaration.choices
	if type(choices) ~= "table" or #choices ~= 3
		then return {} end
	for index, value in ipairs({ "native", "digits", "symbols" }) do
		if type(choices[index]) ~= "table" or choices[index].value ~= value then return {} end
	end
	if live ~= nil then return M.live_rows(renderer, choices, live) end
	local row = renderer.choice_row("number_row_policy_rows", ConfigKeys.COMMAND.NUMBER_ROW_MODE,
		commands,
		{ [ConfigKeys.KEY.LAYOUT_DIRECT_ACCESS_DIGITS] = function() return "native" end })
	if type(row) ~= "table" or type(row.items) ~= "table" or #row.items ~= #choices then return {} end
	for _, item in ipairs(row.items) do
		if type(item) ~= "table" then return {} end
	end
	for index, item in ipairs(row.items) do
		item.action = nil
		item.disabled = true
		if choices[index].value ~= "native" then
			item.disabled_reason_key = "platform_reason.number_row_override_unsupported"
		end
	end
	-- The edge keys follow the ordering, which these drivers do not apply.
	if type(renderer.check_row) ~= "function" then return {} end
	local check = renderer.check_row("number_row_policy_rows", ConfigKeys.COMMAND.NUMBER_ROW_EDGES,
		{ number_row_edges = commands[ConfigKeys.COMMAND.NUMBER_ROW_EDGES] },
		{ number_row_edges_enabled = function() return false end })
	if type(check) ~= "table" then return {} end
	check.action = nil
	check.checked = false
	check.disabled = true
	check.disabled_reason_key = "platform_reason.number_row_override_unsupported"
	return { row, check }
end

return M
