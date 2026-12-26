--- tests/unit/core/network/engine/test_openssl_command.lua

--- ==============================================================================
--- MODULE: OpenSSL Command Receipts
--- DESCRIPTION:
--- Runs ordinary POSIX programs through the command owner to prove exact bytes
--- and exit statuses with a real shell, then scripts the shell's output to prove
--- that only this call's own terminal frame is a receipt.
--- ==============================================================================

local helpers = require("tests.helpers")
local Command = require("core.network.engine.openssl_command")
local Shell = require("core.process.adapters.shell_runner")

local eq = helpers.assert_eq
-- The runner poisons PATH: like production, a case names a program by its trusted path.
local CAT = require("core.process.engine.system_commands").path("cat")
local MISSING = "missing OpenSSL exit receipt"

--- Runs one command with a shell whose output is scripted.
--- @param answer function fn(command, prefix) -> stdout
--- @param ... any Arguments of Command.exec.
--- @return string|nil output
--- @return string|nil reason
local function scripted(answer, ...)
	Shell._set_runner(function(command)
		return answer(command, command:match("ERGOPTI_OPENSSL_EXIT_STATUS_[%w_]+="))
	end)
	local ok, output, reason = pcall(Command.exec, ...)
	Shell._reset_runner()
	if not ok then error(output, 0) end
	return output, reason
end

helpers.describe("OpenSSL command receipts", function()
	helpers.it("answers the exact stdout of a zero exit only", function()
		for _, case in ipairs({ { "printf 'abc'", "abc" }, { "printf 'a\\n\\n'", "a\n\n" }, { "true", "" }, { "false; true", "" } }) do
			local output, reason = Command.exec(case[1])
			eq(output, case[2])
			eq(reason, nil)
		end
		for _, status in ipairs({ 1, 7, 255 }) do
			local output, reason = Command.exec("printf useful; (exit " .. status .. ")")
			eq(output, nil)
			eq(reason, "OpenSSL exited with status " .. status)
		end
		local output, reason = Command.exec("printf useful; exit 0")
		eq(output, nil, "a shell that never reached the receipt proves nothing")
		eq(reason, MISSING)
	end)
	helpers.it("hands stdin over byte for byte, whatever the text looks like", function()
		for _, text in ipairs({ "", "\n", "abc", "abc\n", "a\n\n\n", "$(false) `false` '\"\\ $HOME", "ERGOPTI_STDIN\nERGOPTI_STDIN_X\n",
			"ERGOPTI_OPENSSL_EXIT_STATUS_1=0\n", ("line\n"):rep(5000) }) do
			local output, reason = Command.exec(CAT, text)
			eq(output, text)
			eq(reason, nil)
		end
	end)
	helpers.it("ends the text on a line of its own, which the text does not hold", function()
		for _, text in ipairs({ "", "abc", "abc\n", "ERGOPTI_STDIN" }) do
			scripted(function(command)
				local token = command:match("4<<'([%w_]+)'")
				eq(command:sub(-#text - #token - 3), "\n" .. text .. "\n" .. token .. "\n")
				eq(("\n" .. text .. "\n"):find("\n" .. token .. "\n", 1, true), nil)
				return ""
			end, CAT, text)
		end
	end)
	helpers.it("leaves the text on stdin only, under no other descriptor", function()
		-- The process that runs the tests may itself hold a fourth descriptor: only the text's own counts.
		eq(Command.exec("{ read -r text; [ /proc/$$/fd/4 -ef /proc/$$/fd/0 ] && printf open || printf closed; }", "secret\n"), "closed")
	end)
	helpers.it("supervises every program of a pipeline that reads stdin or asks for it", function()
		local output, reason = Command.exec("false | " .. CAT, "text")
		eq(output, nil)
		eq(reason, "OpenSSL exited with status 1")
		output, reason = Command.exec("false | " .. CAT, nil, { pipefail = true })
		eq(output, nil)
		eq(reason, "OpenSSL exited with status 1")
		eq(Command.exec("printf abc | " .. CAT, nil, { pipefail = true }), "abc")
		for _, options in ipairs({ {}, { pipefail = false } }) do
			eq(Command.exec("false | " .. CAT, nil, options), "", "a pipeline is supervised only when asked")
		end
		eq(Command.exec("false | " .. CAT), "")
	end)
end)

helpers.describe("OpenSSL command refusals and frames", function()
	helpers.it("runs nothing for a command, an input or options it cannot frame", function()
		for _, case in ipairs({
			{ "invalid OpenSSL command", nil }, { "invalid OpenSSL command", 7 }, { "invalid OpenSSL command", "" },
			{ "invalid OpenSSL command", "tr\0ue" }, { "invalid OpenSSL command", "\0" },
			{ "invalid OpenSSL textual stdin", "true", 7 }, { "invalid OpenSSL textual stdin", "true", false },
			{ "invalid OpenSSL textual stdin", "true", "a\0b" }, { "invalid OpenSSL textual stdin", "true", "\0" },
			{ "invalid OpenSSL command options", "true", nil, 7 }, { "invalid OpenSSL command options", "true", nil, false },
			{ "invalid OpenSSL command options", "true", nil, { pipefail = 1 } },
			{ "invalid OpenSSL command options", "true", "text", { pipefail = "yes" } },
		}) do
			local ran = 0
			local output, reason = scripted(function() ran = ran + 1; return "" end, case[2], case[3], case[4])
			eq(output, nil)
			eq(reason, case[1])
			eq(ran, 0)
		end
	end)
	helpers.it("refuses to run unsupervised when bash is absent", function()
		helpers.with_available_programs(function(name) return name ~= "bash" end, function()
			for _, case in ipairs({ { "missing OpenSSL input supervisor", "text" }, { "missing OpenSSL pipeline supervisor", nil, { pipefail = true } } }) do
				local ran = 0
				local output, reason = scripted(function() ran = ran + 1; return "" end, CAT, case[2], case[3])
				eq(output, nil)
				eq(reason, case[1])
				eq(ran, 0)
			end
			eq(Command.exec("printf abc"), "abc", "a single command needs no supervisor")
		end)
	end)
	helpers.it("reads only a complete frame that ends the output", function()
		for _, case in ipairs({ { "useful\n%s0\n", "useful" }, { "\n%s0\n", "" }, { "useful\n%s000\n", "useful" }, { "a\n%s7\nb\n%s0\n", "a\n%s7\nb" },
			{ "useful%s0\n" }, { "useful\n%s0" }, { "useful\n%s0\nmore" }, { "useful\n%s\n" }, { "useful\n%sx\n" }, { "useful\n%s-1\n" },
			{ "useful\n%s256\n" }, { "useful\n" }, { "" } }) do
			local expected
			local output, reason = scripted(function(_, prefix)
				expected = case[2] and case[2]:gsub("%%s", prefix) or nil
				return (case[1]:gsub("%%s", prefix))
			end, "openssl")
			eq(output, expected, case[1])
			eq(reason, not case[2] and MISSING or nil, case[1])
		end
		local _, reason = scripted(function(_, prefix) return "\n" .. prefix .. "255\n" end, "openssl")
		eq(reason, "OpenSSL exited with status 255")
	end)
	helpers.it("never accepts another call's frame, even when Lua reuses a table address", function()
		local original = tostring
		local prefixes = {}
		local ok, err = pcall(function()
			_G.tostring = function(value) return type(value) == "table" and "table: 0x1" or original(value) end
			for _ = 1, 3 do
				scripted(function(_, prefix) prefixes[#prefixes + 1] = prefix; return "" end, "openssl")
			end
		end)
		_G.tostring = original
		if not ok then error(err, 0) end
		assert(prefixes[1]:match("^ERGOPTI_OPENSSL_EXIT_STATUS_0x1_%d+=$"), "an address and a number, apart: " .. prefixes[1])
		assert(prefixes[1] ~= prefixes[2] and prefixes[2] ~= prefixes[3] and prefixes[1] ~= prefixes[3], "one frame per call")
		local output, reason = scripted(function() return "useful\n" .. prefixes[1] .. "0\n" end, "openssl")
		eq(output, nil)
		eq(reason, MISSING)
	end)
end)
