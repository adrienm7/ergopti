--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_child_numbers.lua

--- ==============================================================================
--- MODULE: Descriptors And Process Numbers Of The Persistent sqlite3 Child
--- DESCRIPTION:
--- The kernel hands a number out again as soon as it is given back. The child
--- must therefore close and wait for its own numbers once: a second time could
--- close a file the daemon has just opened, or collect another process of its.
--- ==============================================================================

local helpers = require("tests.helpers")
local Host = require("tests.support.metrics.engine.storage.child_host")
local Kernel = require("tests.support.metrics.engine.storage.child_kernel")

if not rawget(_G, "jit") then return end

local RUN = Host.RUN

helpers.describe("sqlite child: numbers the kernel hands out again", function()
	helpers.it("leaves alone a file opened while it was closing", function()
		local calls = {}
		Kernel.with(calls, function(child, dir, db)
			local program = Host.stand_in(dir, "stays", Host.ANSWER_TOKENS
				.. 'echo "${line#.print }";; esac; done; exec sleep 30')
			helpers.assert_eq(child.run(program, db, "SELECT 1;", RUN).status, "ok")
			local file
			calls.waitpid = function(real, ...)
				-- The lowest free number: the one the child's input has just given back
				file = file or assert(io.open(dir .. "/notes", "w"))
				return real(...)
			end
			calls.clock_gettime = Kernel.clock(0, 0, 50e6)
			helpers.assert_eq(child.close(50), true)
			helpers.assert_true(file:write("kept") and file:flush(), "a file of the daemon's was closed")
			file:close()
		end)
	end)

	helpers.it("waits once for a child that died between two calls", function()
		local calls = {}
		Kernel.with(calls, function(child, _, db)
			helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
			local pid, collected, others = child.pid(), 0, {}
			assert(require("luv").kill(pid, 9))
			for _ = 1, 500 do
				if not Host.alive(pid) then break end
				require("luv").sleep(10)
			end
			calls.waitpid = function(real, waited_for, status, options)
				local answer = real(waited_for, status, options)
				if waited_for == pid and collected == 0 then
					collected = collected + 1
				else
					others[#others + 1] = waited_for
				end
				return answer
			end
			helpers.assert_eq(child.run("sqlite3", db, "SELECT 2;", RUN).output, "2\n")
			helpers.assert_eq({ collected, others }, { 1, {} })
		end)
	end)

	helpers.it("gives descriptor 0 back like any other, in a daemon started without an input", function()
		local ffi = require("ffi")
		pcall(ffi.cdef, "int dup(int fd); int dup2(int fd, int target); int close(int fd);")
		Host.with_child(function(child, _, db)
			local saved = ffi.C.dup(0)
			assert(saved > 0)
			ffi.C.close(0)
			local ok, reason = pcall(function()
				helpers.assert_eq(child.run("sqlite3", db, "SELECT 1;", RUN).status, "ok")
				helpers.assert_eq(child.close(RUN), true)
				helpers.assert_eq(ffi.C.close(0), -1, "descriptor 0 was still open")
			end)
			ffi.C.dup2(saved, 0)
			ffi.C.close(saved)
			if not ok then error(reason, 0) end
		end)
	end)

	helpers.it("names the caller when the arguments cannot be run", function()
		Host.with_child(function(child)
			local _, reason = pcall(function() child.run("sqlite3", "", "SELECT 1;", RUN) end)
			helpers.assert_true(tostring(reason):find("test_sqlite_child_numbers%.lua:%d+: sqlite child: invalid run arguments$") ~= nil,
				tostring(reason))
		end)
	end)
end)
