--- tests/unit/gestures/engine/actions/apple_shortcuts/test_cli_listing.lua

--- ==============================================================================
--- MODULE: Library Listed by the Command-Line Tool (macOS)
--- DESCRIPTION:
--- What `shortcuts list` prints, read as rows and as the reply the owner checks,
--- and the blocking listing of the editor, its shell line run for real.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local FIRST = "11111111-1111-1111-1111-111111111111"
local SECOND = "22222222-2222-2222-2222-222222222222"
local MAX_BYTES = 65536
local OWNED = { "shortcuts.adapters.apple_shortcuts_cli", "shortcuts.adapters.apple_shortcuts_native",
	"core.process.adapters.shell_runner" }

--- Loads the transport over one answer of the tool.
--- @param body function fn(Cli, world) world = { identity, output, commands }.
local function with_cli(body)
	helpers.with_fresh_modules(OWNED, function()
		local world = { identity = { executable = "/usr/bin/shortcuts", token = "CLI" }, commands = {} }
		package.loaded["shortcuts.adapters.apple_shortcuts_native"] = { cli_identity = function() return world.identity end }
		package.loaded["core.process.adapters.shell_runner"] = { exec_checked = function(command)
			world.commands[#world.commands + 1] = command
			return world.output
		end }
		body(require("shortcuts.adapters.apple_shortcuts_cli"), world)
	end)
end

--- A library of `count` rows.
local function library(count)
	local rows = {}
	for index = 1, count do
		rows[index] = { id = string.format("%08d-1111-1111-1111-111111111111", index), name = "Shortcut " .. index }
	end
	return rows
end

helpers.describe("the lines of the listing (macOS)", function()
	helpers.it("each name one shortcut and its identifier", function()
		with_cli(function(Cli)
			helpers.assert_eq(Cli.parse_list("Resize (" .. FIRST .. ")\nA (b) (" .. SECOND .. ")\n"),
				{ { id = FIRST, name = "Resize" }, { id = SECOND, name = "A (b)" } })
			helpers.assert_eq(Cli.parse_list(""), {}, "an empty library is a library")
		end)
	end)

	helpers.it("refuse the whole library when one cannot be read", function()
		with_cli(function(Cli)
			local good = "Resize (" .. FIRST .. ")\n"
			for label, line in pairs({ ["no identifier"] = "Translate", ["no name"] = " (" .. SECOND .. ")",
				["short identifier"] = "Translate (2222)", ["same identifier"] = "Translate (" .. FIRST .. ")",
				["text after it"] = "Translate (" .. SECOND .. ") !" }) do
				helpers.assert_nil(Cli.parse_list(good .. line .. "\n"), label)
			end
			helpers.assert_nil(Cli.parse_list(nil))
			helpers.assert_nil(Cli.parse_list(5))
		end)
	end)
end)

helpers.describe("the reply made of a listing (macOS)", function()
	local function reply(Cli, request, rows) return Json.decode_lossless(Cli.reply(request, rows)) end

	helpers.it("holds the library, cut at the owner's choices", function()
		with_cli(function(Cli)
			local request = { nonce = 9, operation = "discover" }
			helpers.assert_eq(reply(Cli, request, { { id = FIRST, name = "Resize" } }), { version = 1, nonce = 9,
				operation = "discover", status = "observed", truncated = false,
				rows = { { id = FIRST, name = "Resize", accepts_input = true } } })
			for count, truncated in pairs({ [64] = false, [65] = true }) do
				local data = reply(Cli, request, library(count))
				helpers.assert_eq({ #data.rows, data.truncated, data.rows[64].name }, { 64, truncated, "Shortcut 64" })
			end
			helpers.assert_eq(Json.is_array(reply(Cli, request, {}).rows), true, "an empty library stays a list")
		end)
	end)

	helpers.it("holds only the shortcut to revalidate, or says it is missing", function()
		with_cli(function(Cli)
			local rows = { { id = FIRST, name = "Resize" }, { id = SECOND, name = "Translate" } }
			helpers.assert_eq(reply(Cli, { nonce = 2, operation = "revalidate", id = SECOND }, rows), { version = 1,
				nonce = 2, operation = "revalidate", status = "observed", truncated = false,
				rows = { { id = SECOND, name = "Translate", accepts_input = true } } })
			helpers.assert_eq(reply(Cli, { nonce = 3, operation = "revalidate", id = SECOND }, { rows[1] }), { version = 1,
				nonce = 3, operation = "revalidate", status = "refused", reason = "missing" })
		end)
	end)
end)

helpers.describe("the listing of the editor (macOS)", function()
	helpers.it("answers the rows of the tool, stopped at the owner's deadline", function()
		with_cli(function(Cli, world)
			world.output = "Resize (" .. FIRST .. ")\n"
			helpers.assert_eq(Cli.list_blocking(), { { id = FIRST, name = "Resize" } })
			helpers.assert_eq(world.commands, { Cli.bounded_list_command(20) })
		end)
	end)

	helpers.it("says why it has no rows", function()
		with_cli(function(Cli, world)
			local function refused(expected)
				local rows, reason = Cli.list_blocking()
				helpers.assert_nil(rows, expected)
				helpers.assert_eq(reason, expected)
			end
			refused("query_refused")
			world.output = "Resize"
			refused("invalid_reply")
			world.output = string.rep("x", MAX_BYTES + 1)
			refused("catalogue_limit")
			world.identity = nil
			refused("identity_refused")
			helpers.assert_eq(#world.commands, 3, "a replaced tool is not run")
		end)
	end)

	helpers.it("accepts a listing of exactly the limit", function()
		with_cli(function(Cli, world)
			local tail = " (" .. FIRST .. ")\n"
			world.output = string.rep("n", MAX_BYTES - #tail) .. tail
			helpers.assert_eq(#Cli.list_blocking(), 1)
		end)
	end)

	--- Runs the shell line of the editor over a stand-in for the tool.
	--- @param prefix string Shell text that sets the user's environment first.
	local function run_line(tool, prefix)
		local output
		with_cli(function(Cli)
			Cli.SHORTCUTS_BIN = tool
			local pipe = assert(io.popen(prefix .. "( " .. Cli.bounded_list_command(5) .. " ); echo status=$?", "r"))
			output = pipe:read("*a")
			pipe:close()
		end)
		return output
	end

	helpers.it("keeps the output and the exit code of the tool", function()
		helpers.assert_eq(run_line("/bin/echo", ""), "list --show-identifiers\nstatus=0\n")
		helpers.assert_eq(run_line("/bin/sh -c 'exit 3'", ""), "status=3\n")
	end)

	-- Regression: the watcher called a bare `sleep`. One the PATH of the user did
	-- not find, or replaced, ended at once and the listing was killed with it.
	helpers.it("waits for the tool whatever the PATH of the user", function()
		helpers.assert_eq(run_line("/bin/sh -c '/bin/sleep 0.3; echo listed'", "PATH=/nonexistent; "), "listed\nstatus=0\n")
	end)
end)
