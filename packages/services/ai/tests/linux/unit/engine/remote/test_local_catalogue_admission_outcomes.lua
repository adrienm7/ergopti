--- tests/unit/ai/engine/remote/test_local_catalogue_admission_outcomes.lua

--- ==============================================================================
--- MODULE: Local Server Catalogue Admission
--- DESCRIPTION:
--- A source whose read or close did not acknowledge publishes nothing, a local
--- server never takes an id a cloud or an already registered provider holds, and
--- a refused fingerprint is said.
--- ==============================================================================

local helpers = require("tests.helpers")

local CATALOGUE = "ai.engine.local_servers.catalogue"
local READER, LOGGER = "core.fs.engine.regular_file_reader", "core.logger.engine.shim"

--- Loads the catalogue over `fakes`, then restores every module.
local function with_catalogue(fakes, body)
	local saved = {}
	local names = { CATALOGUE }
	for name in pairs(fakes) do names[#names + 1] = name end
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	for name, fake in pairs(fakes) do package.loaded[name] = fake end
	local ok, err = pcall(function() body(helpers.load_module(CATALOGUE)) end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	assert(ok, err)
end

--- A logger keeping every error line.
local function recording()
	local lines = {}
	local logger = { warn = function() end, info = function() end, debug = function() end,
		error = function(_, format, ...) lines[#lines + 1] = string.format(format, ...) end }
	return logger, lines
end

--- A reader of the real packaged files, `change` rewriting each file handle.
local function reader(change)
	local real = require(READER)
	return { open_source = function(path)
		local file = assert(real.open_source(path))
		local handle = {
			read = function(_, how) return file:read(how) end,
			close = function() return file:close() end,
		}
		change(handle, path)
		return handle
	end }
end

local function first_local_id()
	local order
	with_catalogue({}, function(catalogue) order = catalogue.load() end)
	return assert(order[1], "the packaged catalogue names a server")
end

helpers.describe("Local server catalogue sources", function()
	for label, change in pairs({
		["a read that raises"] = function(handle) handle.read = function() error("refused") end end,
		["a read that answers no text"] = function(handle)
			local read = handle.read
			handle.read = function(...) read(...); return 5 end
		end,
		["a close that raises"] = function(handle)
			local close = handle.close
			handle.close = function() close(); error("refused") end
		end,
		["a close that is not acknowledged"] = function(handle)
			local close = handle.close
			handle.close = function() close(); return false end
		end,
	}) do
		helpers.it("publishes nothing after " .. label, function()
			local logger = recording()
			with_catalogue({ [READER] = reader(change), [LOGGER] = logger }, function(catalogue)
				local order, _, published = catalogue.load()
				helpers.assert_eq(published, false)
				helpers.assert_eq(#order, 0)
			end)
		end)
	end
end)

helpers.describe("Local server identities", function()
	helpers.it("leaves out a server whose id a registered provider holds", function()
		local id = first_local_id()
		local logger = recording()
		with_catalogue({ [LOGGER] = logger }, function(catalogue)
			local order, servers = catalogue.load({ [id] = true })
			for _, listed in ipairs(order) do helpers.assert_not_nil(servers[listed]); assert(listed ~= id, id) end
			helpers.assert_nil(servers[id])
		end)
	end)

	helpers.it("leaves out a server whose id a cloud provider holds", function()
		local id = first_local_id()
		local logger = recording()
		local claim = reader(function(handle, path)
			if path:find("api_providers.json", 1, true) then
				local read = handle.read
				handle.read = function(...) read(...); return '{"providers":{"' .. id .. '":{}}}' end
			end
		end)
		with_catalogue({ [READER] = claim, [LOGGER] = logger }, function(catalogue)
			local _, servers = catalogue.load()
			helpers.assert_nil(servers[id])
		end)
	end)

	helpers.it("says which row it does not fingerprint", function()
		local logger, lines = recording()
		local fingerprints = { parse = function() return {}, { "a refused row" } end }
		with_catalogue({ [LOGGER] = logger, ["ai.engine.local_servers.fingerprint"] = fingerprints },
			function(catalogue)
				catalogue.load()
				helpers.assert_eq(lines, { "local_servers.json: a refused row; that row is not fingerprinted." })
			end)
	end)
end)
