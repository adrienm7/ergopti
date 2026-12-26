--- tests/unit/gestures/engine/actions/apple_shortcuts/test_native_identity.lua

--- ==============================================================================
--- MODULE: Identity of the Shortcuts Tool and of the Signed Helper (macOS)
--- DESCRIPTION:
--- The fingerprint both transports compare before and after each call, the files
--- it is refused for, and what makes the signed helper available.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.gestures.apple_shortcuts_native_fixture")

local CLI, HELPER = Fixture.CLI, Fixture.HELPER

helpers.describe("the fingerprint of the Shortcuts tool (macOS)", function()
	local function token_of(changes)
		local token
		Fixture.with(function(f)
			f.files[CLI] = Fixture.file(changes)
			local identity = f.native.cli_identity()
			if identity then
				helpers.assert_eq(identity.executable, CLI)
				token = identity.token
			end
		end)
		return token
	end

	helpers.it("holds the path, the permissions and every number exactly", function()
		helpers.assert_eq(token_of(), "/usr/bin/shortcuts\nr-xr-xr-x\n1\n12\n0\n0\n40\n4\n5")
		helpers.assert_eq(token_of({ modification = 1700000000.5, change = 4.0 }),
			"/usr/bin/shortcuts\nr-xr-xr-x\n1\n12\n0\n0\n40\n1700000000.5\n4")
		helpers.assert_eq(token_of({ modification = 0.1, change = 0.1 + 2 ^ -56 }):match("0%.1%d*\n0%.1%d*$"),
			"0.10000000000000001\n0.10000000000000002", "two neighbouring times differ")
		helpers.assert_true(token_of({ ino = 9007199254740993 }):find("\n9007199254740993\n", 1, true) ~= nil)
		helpers.assert_true(token_of({ size = 9007199254740991.0 }):find("\n9007199254740991\n", 1, true) ~= nil)
	end)

	helpers.it("is refused for a number that cannot be exact", function()
		for label, size in pairs({ negative = -1, ["a string"] = "40", ["not a number"] = 0 / 0,
			["above the exact floats"] = 2.0 ^ 53 }) do
			helpers.assert_nil(token_of({ size = size }), label)
		end
		for _, field in ipairs({ "dev", "ino", "uid", "gid", "size", "modification", "change" }) do
			helpers.assert_nil(token_of({ [field] = false }), field .. " unknown")
		end
	end)

	helpers.it("is refused for anything but an executable plain file", function()
		helpers.assert_nil(token_of({ mode = "link" }))
		helpers.assert_nil(token_of({ permissions = "rw-r--r--" }))
		helpers.assert_nil(token_of({ permissions = false }))
		helpers.assert_true(token_of({ permissions = "x" }) ~= nil)
		Fixture.with(function(f)
			f.files[CLI] = nil
			helpers.assert_nil(f.native.cli_identity())
		end)
	end)
end)

helpers.describe("a Shortcuts tool that changes while it is read (macOS)", function()
	helpers.it("is refused when the file system raises", function()
		Fixture.with(function(f)
			hs.fs.symlinkAttributes = function() error("volume gone") end
			helpers.assert_nil(f.native.cli_identity())
		end)
	end)

	helpers.it("is refused when the path is redirected, before or while it is read", function()
		for redirected_at = 1, 2 do
			Fixture.with(function(f)
				local calls = 0
				hs.fs.pathToAbsolute = function(path)
					calls = calls + 1
					return calls == redirected_at and "/opt/homebrew/bin/shortcuts" or path
				end
				helpers.assert_nil(f.native.cli_identity(), "answer " .. redirected_at)
			end)
		end
	end)

	helpers.it("is refused when the file changes while it is read", function()
		for label, changes in pairs({ mode = { mode = "link" }, permissions = { permissions = "rwxrwxrwx" },
			ino = { ino = 99 }, change = { change = 6 } }) do
			Fixture.with(function(f)
				hs.fs.attributes = function() return Fixture.file(changes) end
				helpers.assert_nil(f.native.cli_identity(), label .. " through the path")
			end)
			Fixture.with(function(f)
				local calls = 0
				hs.fs.symlinkAttributes = function()
					calls = calls + 1
					return Fixture.file(calls == 2 and changes or nil)
				end
				helpers.assert_nil(f.native.cli_identity(), label .. " of the file itself")
			end)
		end
		Fixture.with(function(f)
			hs.fs.attributes = function() return nil end
			helpers.assert_nil(f.native.cli_identity(), "gone")
		end)
	end)
end)

helpers.describe("the signed query helper (macOS)", function()
	helpers.it("is available beside the app's own launcher only", function()
		Fixture.with(function(f)
			helpers.assert_eq(f.native.available(), true)
			for label, launcher in pairs({
				failure = function() error(Fixture.LAUNCHER, 0) end, nothing = function() return nil end,
				number = function() return 5 end, other = function() return "/owned/Hammerspoon" end,
				longer = function() return "/owned/Not" .. Fixture.APP end,
			}) do
				f.launcher = launcher
				helpers.assert_eq(f.native.available(), false, label)
			end
			f.launcher = function() return Fixture.LAUNCHER end
			f.files[HELPER] = nil
			helpers.assert_eq(f.native.available(), false, "no helper")
		end)
	end)

	helpers.it("needs the native task and Base64 modules", function()
		for label, remove in pairs({
			["base64"] = function() hs.base64 = nil end, ["base64.decode"] = function() hs.base64.decode = nil end,
			["task"] = function() hs.task = nil end, ["task.new"] = function() hs.task.new = nil end,
		}) do
			Fixture.with(function(f)
				remove()
				helpers.assert_eq(f.native.available(), false, label)
				local owner, reason = f.native.create()
				helpers.assert_nil(owner, label)
				helpers.assert_eq(reason, "ports_unavailable", label)
			end)
		end
	end)
end)

helpers.describe("the routes of the signed query helper (macOS)", function()
	helpers.it("lets the picker read the library, never run a shortcut", function()
		Fixture.with(function(f)
			local outcome, task = f.discover()
			helpers.assert_eq(outcome.accepted, true)
			f.wires.WIRE = f.packet("discover")
			task.emit("Q1 HELD\nQ1 DATA WIRE\nQ1 RETIRED 0\n")
			task.exit(0)
			local accepted, reason = outcome.owner.invoke(outcome.value.choices[1].key, "gesture",
				function() return true end, function() end)
			helpers.assert_eq({ accepted, reason }, { false, "invocation_unqualified" })
		end)
	end)

	helpers.it("recognizes the stored route of a chosen shortcut", function()
		Fixture.with(function(f)
			helpers.assert_eq(f.native.is_chosen_program(CLI, { "run", Fixture.ID }), true)
			helpers.assert_eq(f.native.is_chosen_program("/bin/echo", { "run", Fixture.ID }), false)
			helpers.assert_eq(f.native.is_chosen_program(CLI, { "list" }), false)
			helpers.assert_eq(f.native.is_chosen_program(CLI, "run"), false)
		end)
	end)

	helpers.it("revalidates only that route, with the tool and the helper in place", function()
		Fixture.with(function(f)
			local function refused(label, executable, arguments)
				helpers.assert_nil(f.native.revalidate_program(executable, arguments, function() end,
					function() return true end), label)
				helpers.assert_eq(#f.tasks, 0, label)
			end
			refused("another tool", "/bin/echo", { "run", Fixture.ID })
			refused("a relative tool", "shortcuts", { "run", Fixture.ID })
			refused("another command", CLI, { "view", Fixture.ID })
			refused("a third argument", CLI, { "run", Fixture.ID, "--input-path" })
			refused("a name", CLI, { "run", "Resize" })
			f.files[HELPER] = nil
			refused("no helper", CLI, { "run", Fixture.ID })
			f.files[HELPER], f.files[CLI] = Fixture.file(), nil
			refused("no tool", CLI, { "run", Fixture.ID })
		end)
	end)
end)
