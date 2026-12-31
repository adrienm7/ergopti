--- tests/unit/apps/test_encryptor_handles.lua

--- ==============================================================================
--- MODULE: Linux Encryptor Handles And Answers
--- DESCRIPTION:
--- The Encryptor converts a whole drop of files in one process: it gives back
--- every handle it opens, refuses when the shell's answer cannot be read, and
--- keeps its stage beside the file when the path is a relative one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("apps.encryptor_core")
local World = require("tests.support.apps.encryptor_fixture")

local quote, read, scratch = World.quote, World.read, World.scratch

--- The number of descriptors this interpreter holds open.
local function open_descriptors()
	-- Counted in this process: a child could look before popen closed this side's copy of its pipe.
	local uv = require("luv")
	local listing = assert(uv.fs_scandir("/proc/self/fd"))
	local count = 0
	while uv.fs_scandir_next(listing) do count = count + 1 end
	return count
end

--- Runs the body with the collector stopped, so only an explicit close frees a handle.
local function descriptors_left_by(body)
	collectgarbage("collect")
	collectgarbage("stop")
	local ok, before, after = pcall(function()
		local held = open_descriptors()
		body()
		return held, open_descriptors()
	end)
	collectgarbage("restart")
	if not ok then error(before, 0) end
	return after - before
end

--- Runs the body while the answer of the Nth templated mktemp cannot be read.
local function with_unreadable_stage(failing, body)
	local popen, calls = io.popen, 0
	io.popen = function(command, mode)
		local pipe = popen(command, mode)
		if not command:find(".XXXXXX", 1, true) then return pipe end
		calls = calls + 1
		if calls ~= failing then return pipe end
		return {
			read = function() pipe:read("*a") return nil, "Input/output error" end,
			close = function() return pipe:close() end,
		}
	end
	local ok, err = pcall(body)
	io.popen = popen
	if not ok then error(err, 0) end
end

helpers.describe("Linux Encryptor handles and answers (encryptor-handles)", function()
	local probe = os.execute("command -v openssl >/dev/null 2>&1")
	if probe ~= true and probe ~= 0 then return end

	helpers.it("closes every handle it opens, for the format and both conversions", function()
		scratch(function(dir)
			local format = World.cheap_format()
			local results = {}
			local left = descriptors_left_by(function()
				Core.load_format()
				results[1] = Core.convert(format, "encrypt", dir .. "/plain", dir .. "/sealed", "pw", "openssl")
				results[2] = Core.convert(format, "decrypt", dir .. "/sealed", dir .. "/again", "pw", "openssl")
			end)
			helpers.assert_eq(results[1], true)
			helpers.assert_eq(results[2], true)
			helpers.assert_eq(left, 0)
		end)
	end)

	helpers.it("refuses a conversion whose stage name cannot be read", function()
		for _, failing in ipairs({ 1, 2 }) do
			scratch(function(dir)
				local ok, reason
				with_unreadable_stage(failing, function()
					ok, reason = Core.convert(World.cheap_format(), "encrypt", dir .. "/plain", dir .. "/out", "pw", "openssl")
				end)
				helpers.assert_eq(ok, false, "stage " .. failing)
				helpers.assert_eq(reason, "open_failed", "stage " .. failing)
				helpers.assert_eq(read(dir .. "/out"), nil)
			end)
		end
	end)

	helpers.it("converts beside the file when both paths are relative", function()
		scratch(function(dir)
			assert(os.execute(helpers.program("mkdir") .. " " .. quote(dir .. "/mutated")))
			World.write(dir .. "/mutated/plain", "secret")
			local paths = {}
			for _, name in ipairs({ "mktemp", "cat", "head", "tail", "chmod", "mv" }) do
				paths[#paths + 1] = string.format("%s = %q", name, helpers.program(name))
			end
			local source = "local paths = { " .. table.concat(paths, ", ") .. " }\n"
				.. "require('core.process.engine.system_commands').path = function(n) return paths[n] end\n"
				.. "local Core = require('apps.encryptor_core')\n"
				.. "local f = Core.load_format() f.iterations = 1000\n"
				.. "print(Core.convert(f, 'encrypt', 'mutated/plain', 'mutated/out', 'pw', 'openssl'))\n"
			local printed = World.child_output(source, "cd " .. quote(dir) .. " && ")
			helpers.assert_eq(printed, "true\tnil\nstatus 0\n")
			helpers.assert_eq(read(dir .. "/mutated/out") ~= nil, true)
		end)
	end)
end)
