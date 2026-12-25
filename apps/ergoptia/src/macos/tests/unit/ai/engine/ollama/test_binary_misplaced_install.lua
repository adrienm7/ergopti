--- tests/unit/ai/engine/ollama/test_binary_misplaced_install.lua

--- ==============================================================================
--- MODULE: Ollama Resolver outside its Install
--- DESCRIPTION:
--- The resolver finds the driver from its own file path. Loaded from anywhere
--- else, or without the native filesystem, it selects nothing and never asks
--- the metadata owner about a driver it could not name.
--- ==============================================================================

local helpers = require("tests.helpers")

local BINARY = "ai.engine.ollama.binary"
local HINT = "ai.adapters.managed_ollama_hint"

--- Loads the resolver, its metadata owner recording what it is asked.
--- @param scenario function Receives (Binary, asked).
local function with_binary(scenario)
	helpers.with_stub_scope({ BINARY, HINT }, function()
		local asked = {}
		package.loaded[HINT] = { get = function(_, driver)
			asked[#asked + 1] = driver or "no driver"
			return { candidate = "/Users/u/runtime/ollama", budgets = {} }
		end }
		scenario(helpers.load_with_stubs(BINARY, { fs = { attributes = function()
			return { mode = "file", permissions = "rwxr-xr-x" }
		end } }), asked)
	end)
end

--- Runs a call while the calling chunk claims another file path.
--- @param call function
--- @return boolean ok, any result
local function from_elsewhere(call)
	local getinfo = debug.getinfo
	debug.getinfo = function() return { source = "@/elsewhere/binary.lua" } end
	local ok, result = pcall(call)
	debug.getinfo = getinfo
	return ok, result
end

helpers.describe("Ollama resolver outside its install", function()
	helpers.it("asks for no metadata when it cannot name the driver", function()
		with_binary(function(Binary, asked)
			local ok, candidate = from_elsewhere(Binary.native_candidate)
			helpers.assert_eq(ok, true)
			helpers.assert_nil(candidate)
			helpers.assert_eq(#asked, 0)
		end)
	end)

	helpers.it("says why it cannot read the pinned version", function()
		with_binary(function(Binary)
			local ok, err = from_elsewhere(Binary.pinned_version)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "driver root unavailable")
		end)
	end)

	helpers.it("selects nothing without the native filesystem", function()
		with_binary(function(Binary)
			helpers.assert_eq((Binary.native_candidate()), "/Users/u/runtime/ollama")
			local filesystem = hs.fs
			hs.fs = nil
			local ok, candidate = pcall(Binary.native_candidate)
			hs.fs = filesystem
			helpers.assert_eq(ok, true)
			helpers.assert_nil(candidate)
		end)
	end)
end)
