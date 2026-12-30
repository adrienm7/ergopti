--- tests/lua/keyboard/tap_hold_engine_fixture.lua

--- ==============================================================================
--- MODULE: Tap-Hold Test Fixtures
--- DESCRIPTION:
--- What several tap-hold tests share: the evdev values, the one-line spelling of
--- the engine's output rows, a module with fields replaced for one body, and
--- whole-file reading and writing.
--- ==============================================================================

local M = { UP = 0, DOWN = 1, REPEAT = 2 }

local MARKS = { [M.UP] = "^", [M.DOWN] = "v", [M.REPEAT] = "r" }

--- "42v 30v" for the engine's rows, "pass" when the event stays the user's own.
function M.spell(rows)
	if rows == nil then return "pass" end
	local out = {}
	for _, row in ipairs(rows) do out[#out + 1] = row.code .. MARKS[row.value] end
	return table.concat(out, " ")
end

--- Feeds one event to the engine and spells what it answers.
function M.send(engine, code, value, at)
	return M.spell((engine:process(code, value, at)))
end

--- Runs `body` with fields of `module` replaced, and puts them back.
function M.with(module, replaced, body)
	local kept = {}
	for name, value in pairs(replaced) do kept[name], module[name] = module[name], value end
	local ok, err = pcall(body)
	for name in pairs(replaced) do module[name] = kept[name] end
	if not ok then error(err, 0) end
end

--- The file's text, or nil when there is no file.
function M.read(path)
	local handle = io.open(path, "r")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

function M.write(path, text)
	local handle = assert(io.open(path, "w"))
	handle:write(text)
	handle:close()
end

--- Opens a shared editor through a window port and checks a session was made.
function M.opens_in_window(helpers, Editor, ports)
	local opened
	local window = { open = function(_, make) opened = make(); return true end }
	helpers.assert_eq(Editor.open(window, function() return ports() end), true)
	helpers.assert_true(opened.session ~= nil)
end

return M
