--- _shared/tests/lua/shortcuts/sequences_world.lua

--- ==============================================================================
--- MODULE: Shortcut Sequences Test World
--- DESCRIPTION:
--- What the tests of the shortcut sequences share on macOS and Linux: modules
--- replaced for one case and put back after it, a configuration file on disk
--- and a clock that runs the callbacks due.
--- ==============================================================================

local M = {}

--- Opens a set of module replacements.
--- @return function replace (name, value): the module name answers with value.
--- @return function restore (): every module is back as it was.
function M.replacements()
	local saved = {}
	local function replace(name, value)
		-- A fake for a module that does not exist hides a require that fails for real.
		assert(package.searchpath(name, package.path), "no module to replace: " .. name)
		saved[#saved + 1] = { name, package.loaded[name] }
		package.loaded[name] = value
	end
	local function restore()
		for index = #saved, 1, -1 do package.loaded[saved[index][1]] = saved[index][2] end
		saved = {}
	end
	return replace, restore
end

--- Writes a configuration to a temporary file.
--- @param body string
--- @return string path
function M.config_file(body)
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	file:write(body)
	file:close()
	return path
end

--- Moves a world's clock, running every queued callback due by then, in order.
--- @param world table { now = number, queue = array of { at, fn } }.
--- @param to number
function M.advance(world, to)
	world.now = to
	local ran = true
	while ran do
		ran = false
		for index, item in ipairs(world.queue) do
			if item.at <= to then
				table.remove(world.queue, index)
				item.fn()
				ran = true
				break
			end
		end
	end
end

return M
