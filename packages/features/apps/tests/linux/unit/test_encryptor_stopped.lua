--- tests/unit/apps/test_encryptor_stopped.lua

--- ==============================================================================
--- MODULE: Linux Encryptor Stopped Halfway
--- DESCRIPTION:
--- A conversion ends with its program: at log-out, or when the program is killed.
--- What it had written so far must go then too. While decrypting that is the clear
--- text of the user's file, beside it, and the password in the private folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("apps.encryptor_core")
local World = require("tests.support.apps.encryptor_fixture")

local quote, scratch = World.quote, World.scratch

--- Kills a decryption once its clear text is on the disk; returns what is left.
local function left_by(signal, dir)
	helpers.assert_true((Core.convert(World.cheap_format(), "encrypt", dir .. "/plain", dir .. "/sealed", "pw", "openssl")))
	local private, started = dir .. "/private", dir .. "/started"
	assert(os.execute(helpers.program("mkdir") .. " " .. quote(private)))
	-- The real program, then a wait: the conversion is stopped while it runs.
	local openssl = World.program(dir, "openssl", quote(World.openssl_path()) .. " \"$@\" || exit\n"
		.. helpers.program("ls") .. " -A " .. quote(dir) .. " " .. quote(private) .. " > " .. quote(started .. ".part") .. "\n"
		.. helpers.program("mv") .. " " .. quote(started .. ".part") .. " " .. quote(started) .. "\nsleep 0.3")
	local source = string.format([[
		local format = require("apps.encryptor_core").load_format()
		format.iterations = 1000
		require("apps.encryptor_core").convert(format, "decrypt", %q, %q, "pw", %q)
	]], dir .. "/sealed", dir .. "/clear", openssl)
	local script = dir .. "/.child.lua"
	World.write(script, "package.path = " .. string.format("%q", package.path) .. "\n" .. World.programs_source() .. source)
	local list = helpers.program("ls") .. " -A " .. quote(dir) .. " " .. quote(private)
	local during = World.output_of("TMPDIR=" .. quote(private) .. " " .. World.interpreter() .. " " .. quote(script) .. " >/dev/null 2>&1 & "
		.. "turn=0; while [ ! -e " .. quote(started) .. " ] && [ $turn -lt 200 ]; do turn=$((turn+1)); sleep 0.05; done; "
		.. "kill -" .. signal .. " $!; wait $! 2>/dev/null; cat " .. quote(started) .. "; rm " .. quote(started) .. "; "
		.. "turn=0; while " .. list .. " | grep -q '^\\.clear\\.\\|^tmp\\.' && [ $turn -lt 60 ]; do turn=$((turn+1)); sleep 0.05; done")
	helpers.assert_contains(during, "\n.clear.", "the clear stage was there")
	helpers.assert_contains(during, "\ntmp.", "the private folder was there")
	return World.output_of(helpers.program("ls") .. " -A " .. quote(private)), World.listing(dir)
end

helpers.describe("Linux Encryptor stopped halfway (encryptor-stopped)", function()
	local probe = os.execute("command -v openssl >/dev/null 2>&1")
	if probe ~= true and probe ~= 0 then return end

	helpers.it("converts nothing, and keeps no folder, without what would erase it", function()
		scratch(function(dir)
			local popen, private = io.popen, nil
			io.popen = function(command, mode)
				if mode == "w" then return nil, "Cannot allocate memory" end
				local pipe = popen(command, mode)
				if not command:find("umask 077", 1, true) then return pipe end
				private = pipe:read("*l")
				pipe:close()
				return { read = function() return private .. "\n" end, close = function() return true end }
			end
			local ran, ok, reason = pcall(Core.convert, World.cheap_format(), "encrypt", dir .. "/plain", dir .. "/out", "pw", "openssl")
			io.popen = popen
			helpers.assert_eq({ ran, ok, reason }, { true, false, "private_folder_not_created" })
			helpers.assert_eq(World.listing(dir), "plain\n")
			helpers.assert_eq(World.output_of("test -e " .. quote(private) .. " && echo left"), "")
		end)
	end)

	for _, signal in ipairs({ "TERM", "HUP", "KILL" }) do
		helpers.it("leaves neither clear text nor password when " .. signal .. " ends it", function()
			scratch(function(dir)
				local private, beside = left_by(signal, dir)
				helpers.assert_eq(private, "", "the private folder is gone")
				helpers.assert_eq(beside, ".child.lua\n.openssl\nplain\nprivate\nsealed\n")
			end)
		end)
	end
end)
