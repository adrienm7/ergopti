--- tests/support/core/fs/toml_cache_files.lua

--- ==============================================================================
--- MODULE: TOML Cache Files
--- DESCRIPTION:
--- A fresh, initialised TOML cache over a private folder and one real source
--- file, whose metadata a test may change through `source.attributes`.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULE = "core.fs.adapters.toml_cache"
local LOGGER = "core.logger.engine.logger"

--- Runs one scenario, then removes every file it left.
--- @param scenario function Receives the cache and the source { path, attributes }.
--- @param options table|nil { restarts = n }: the scenario runs once per start, over the same folder.
function M.with(scenario, options)
	local lfs = require("lfs")
	local dir, path = os.tmpname(), os.tmpname()
	assert(os.remove(dir))
	assert(lfs.mkdir(dir))
	local file = assert(io.open(path, "wb"))
	file:write("[a]\n")
	file:close()
	local previous = rawget(_G, "hs")
	local ok, err = xpcall(function()
		for start = 1, options and options.restarts or 1 do
			helpers.with_fresh_modules({ MODULE, LOGGER }, function()
				package.loaded[LOGGER] = helpers.make_logger_stub()
				local source = { path = path, attributes = lfs.attributes }
				_G.hs = { fs = { mkdir = lfs.mkdir, attributes = function(asked, ...)
					if asked == path then return source.attributes(asked, ...) end
					return lfs.attributes(asked, ...)
				end } }
				local cache = require(MODULE)
				cache.init(dir)
				scenario(cache, source, start)
			end)
		end
	end, debug.traceback)
	_G.hs = previous
	for name in lfs.dir(dir) do if name ~= "." and name ~= ".." then os.remove(dir .. "/" .. name) end end
	lfs.rmdir(dir)
	os.remove(path)
	if not ok then error(err, 0) end
end

return M
