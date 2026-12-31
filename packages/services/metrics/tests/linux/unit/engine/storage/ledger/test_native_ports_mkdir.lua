--- tests/unit/metrics/engine/storage/ledger/test_native_ports_mkdir.lua

--- ==============================================================================
--- MODULE: What Making The Ledger's Folder Answers
--- DESCRIPTION:
--- The exporter writes into the folder only when it was made: a command that
--- failed, or one that left no folder behind, is a refusal, and a refusal stays
--- quiet on the daemon's error output.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("metrics.engine.ledger")
local Real = require("tests.support.metrics.engine.storage.real_store")

--- Runs body over the ports and a folder, with os.execute replaced.
local function executing(replacement, body)
	local dir, execute = Real.temp_dir(), os.execute
	local ports = Ledger.native_ports()
	os.execute = function(command) return replacement(execute, command, dir) end
	local ok, failure = pcall(body, ports, dir)
	os.execute = execute
	Real.remove(dir)
	if not ok then error(failure, 0) end
end

helpers.describe("ledger file ports: making a folder", function()
	helpers.it("ledger-mkdir: a command that claims success without a folder is a refusal", function()
		executing(function() return 0 end, function(ports, dir)
			helpers.assert_eq(ports.mkdir(dir .. "/never"), false)
		end)
	end)

	helpers.it("ledger-mkdir: a failed command is a refusal even over an existing folder", function()
		executing(function() return 256 end, function(ports, dir)
			helpers.assert_eq(ports.mkdir(dir), false)
		end)
	end)

	helpers.it("ledger-mkdir: a folder that was made is one, however the runtime says success", function()
		-- LuaJIT answers 0, a Lua built with the 5.2 calls answers true.
		for _, success in ipairs({ 0, true }) do
			executing(function(execute, command)
				execute(command)
				return success
			end, function(ports, dir)
				helpers.assert_eq(ports.mkdir(dir .. "/new/below"), true, tostring(success))
			end)
		end
	end)

	helpers.it("ledger-mkdir: a refused folder writes nothing on the error output", function()
		local said
		executing(function(execute, command, dir)
			local status = execute("{ " .. command .. "; } 2>'" .. dir .. "/errors'")
			local handle = assert(io.open(dir .. "/errors", "rb"))
			said = handle:read("*a")
			handle:close()
			return status
		end, function(ports, dir)
			assert(io.open(dir .. "/file", "wb")):close()
			helpers.assert_eq(ports.mkdir(dir .. "/file/below"), false)
			helpers.assert_eq(said, "")
		end)
	end)
end)
