--- tests/unit/ai/engine/ollama/managed/test_managed_ollama_environment_behaviour.lua

--- ==============================================================================
--- MODULE: Managed Ollama Serve Environment Behaviour
--- DESCRIPTION:
--- Decodes valid and refused declarations of the managed server's environment,
--- and reads the packaged file through fake owners: each step of the read that
--- fails is an unreadable declaration, never an empty or partial one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Environment = helpers.load_module("ai.engine.ollama.managed_ollama_environment")

-- [limits] declaration_file_bytes.
local MAX_BYTES = 65536
local PATHS, READER = "core.fs.engine.paths", "core.fs.engine.regular_file_reader"
local VALID = '{"schema_version":1,"serve_environment":{"OLLAMA_NO_CLOUD":"1"}}'

--- A declaration around the given environment object.
local function declaration(environment)
	return '{"schema_version":1,"serve_environment":' .. environment .. "}"
end

--- Asserts a refused declaration.
local function refused(data, label)
	local rows, reason = Environment.decode(data)
	helpers.assert_nil(rows, label)
	helpers.assert_eq(reason, "managed_environment_invalid", label)
end

helpers.describe("Managed Ollama environment declaration", function()
	helpers.it("answers sorted NAME=value rows", function()
		local rows = Environment.decode(declaration('{"Z_9":"","B2":"x=y z","OLLAMA_HOSTS":"h","A":"1","M":"m","C_":"c"}'))
		helpers.assert_eq(rows, { "A=1", "B2=x=y z", "C_=c", "M=m", "OLLAMA_HOSTS=h", "Z_9=" })
	end)

	helpers.it("refuses a document that is not exactly a version 1 declaration", function()
		for label, data in pairs({
			["not JSON"] = "{", ["a scalar"] = "7", ["an array"] = "[]", ["no version"] = '{"serve_environment":{"A":"1"}}',
			["another version"] = '{"schema_version":2,"serve_environment":{"A":"1"}}',
			["an unknown key"] = '{"schema_version":1,"serve_environment":{"A":"1"},"extra":1}',
			["no environment"] = '{"schema_version":1}',
			["a scalar environment"] = declaration('"A=1"'),
			["an array environment"] = declaration('["A=1"]'),
			["an empty environment"] = declaration("{}"),
		}) do
			refused(data, label)
		end
		refused(nil, "no data")
		refused(1, "data that is no text")
	end)

	helpers.it("refuses a name or value the daemon must not receive, beside a valid one", function()
		for _, entry in ipairs({ '"lower":"1"', '"1A":"1"', '"_A":"1"', '"A-B":"1"', '"":"1"',
			'"OLLAMA_HOST":"0.0.0.0"', '"OLLAMA_MODELS":"/tmp"', '"B":1', '"B":true', '"B":"a\\nb"', '"B":"a\\rb"', '"B":"a\\u0000b"' }) do
			refused(declaration('{"A":"1",' .. entry .. "}"), entry)
		end
	end)

	helpers.it("admits a declaration of the maximum size and refuses one byte more", function()
		local padded = VALID .. string.rep(" ", MAX_BYTES - #VALID)
		helpers.assert_eq(Environment.decode(padded), { "OLLAMA_NO_CLOUD=1" })
		refused(padded .. " ", "one byte past the bound")
	end)
end)

helpers.describe("Managed Ollama environment file", function()
	--- Loads through fake path and file owners.
	--- @param options table { path, open, read, close } overrides.
	--- @return table outcome { rows, reason, asked, opened, count, closed }
	local function load(options)
		local saved = { package.loaded[PATHS], package.loaded[READER] }
		local seen = { closed = 0 }
		local file = {
			read = options.read or function(_, count) seen.count = count; return VALID end,
			close = function() seen.closed = seen.closed + 1; if options.close then return options.close() end; return true end,
		}
		package.loaded[PATHS] = { shared = function(source)
			seen.asked = source
			if options.path == false then return nil end
			return "/shared/declaration.json"
		end }
		package.loaded[READER] = { open_source = function(path)
			seen.opened = path
			if options.open then return options.open() end
			return file
		end }
		local ok, rows, reason = pcall(Environment.load)
		package.loaded[PATHS], package.loaded[READER] = saved[1], saved[2]
		assert(ok, rows)
		seen.rows, seen.reason = rows, reason
		return seen
	end

	helpers.it("reads the packaged declaration, bounded one byte past its limit, and closes it", function()
		helpers.assert_eq(load({}), { rows = { "OLLAMA_NO_CLOUD=1" }, closed = 1, count = MAX_BYTES + 1,
			asked = "ai/data/managed_ollama_environment.json", opened = "/shared/declaration.json" })
	end)

	helpers.it("names every failing step unreadable, and still closes an opened file", function()
		for label, case in pairs({
			["no installed path"] = { path = false, closed = 0 },
			["an open that raises"] = { open = function() error({ read = 1 }) end, closed = 0 },
			["a refused open"] = { open = function() return nil, "refused" end, closed = 0 },
			["a read that raises"] = { read = function() error(VALID, 0) end, closed = 1 },
			["a read without data"] = { read = function() return nil end, closed = 1 },
			["a close that raises"] = { close = function() error(true, 0) end, closed = 1 },
			["an unacknowledged close"] = { close = function() return nil end, closed = 1 },
		}) do
			local outcome = load(case)
			helpers.assert_nil(outcome.rows, label)
			helpers.assert_eq(outcome.reason, "managed_environment_unreadable", label)
			helpers.assert_eq(outcome.closed, case.closed, label)
			if case.path == false then helpers.assert_nil(outcome.opened, "no path is ever opened") end
		end
	end)

	helpers.it("passes the refusal of readable but invalid data on", function()
		helpers.assert_eq(load({ read = function() return "{}" end }).reason, "managed_environment_invalid")
	end)
end)

return true
