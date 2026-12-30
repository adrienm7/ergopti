--- tests/unit/core/fs/adapters/file_system/test_unread_source.lua

--- ==============================================================================
--- MODULE: Unread Source Overwrite
--- DESCRIPTION:
--- The conditional writes compared the state of the source before and at
--- publication. A file refused twice by the system was "error" both times, so it
--- counted as unchanged and its bytes were replaced unseen (unread-source-overwrite).
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

helpers.describe("conditional writes (unread-source-overwrite)", function()
	for _, operation in ipairs({ "write_if_unchanged", "write_private_if_unchanged" }) do
		helpers.it(operation .. " keeps a store that could not be read", function()
			World.with(function(world, fs)
				world.file("/w/store", "the user's rules")
				world.before.open = function(path, mode)
					if path == "/w/store" and mode:sub(1, 1) == "r" then return world.reply(nil, "Input/output error", 5) end
				end
				local content, status = fs.read_with_status("/w/store")
				helpers.assert_eq({ content, status }, { nil, "error" })
				local committed, detail = fs[operation]("/w/store", "new", { status = status, content = content })
				helpers.assert_eq(committed, false)
				helpers.assert_type(detail, "string")
				helpers.assert_eq(world.bytes("/w/store"), "the user's rules")
			end)
		end)

		helpers.it(operation .. " refuses a source that names no proven state", function()
			World.with(function(world, fs)
				world.file("/w/store", "old")
				for _, source in ipairs({ {}, { status = "ok" }, { status = "error", content = "old" } }) do
					helpers.assert_eq(fs[operation]("/w/store", "new", source), false)
				end
				helpers.assert_eq({ world.bytes("/w/store"), world.names("/w") }, { "old", "cwd,home,store" }, "no stage is left")
				helpers.assert_eq(fs[operation]("/w/store", "new", { status = "ok", content = "old" }), true)
				helpers.assert_eq(world.bytes("/w/store"), "new")
			end)
		end)
	end
end)

return true
