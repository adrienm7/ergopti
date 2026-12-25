--- tests/unit/core/fs/adapters/file_system/test_simple_operations.lua

--- ==============================================================================
--- MODULE: FileSystem Single-Call Operations
--- DESCRIPTION:
--- Exact results, native calls and diagnostics of the operations that own one
--- native call: hard_link_create_only, remove_exact, delete, exists,
--- expand_path, append. Their callers undo or keep a user's file on the literal
--- result, so only a native true may count as done.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

local returns = World.assert_returns
local pack = table.pack
local refuse, raise = World.refuse, World.raise

local function no_native_call(world)
	helpers.assert_eq(world.take_trace(), "")
end


helpers.describe("FileSystem.hard_link_create_only", function()
	helpers.it("links one absent name to the same inode and replaces nothing", function()
		World.with(function(world, fs)
			local source = world.file("/w/a", "one")
			returns(pack(fs.hard_link_create_only("/w/a", "/w/b")), true)
			helpers.assert_eq(world.nodes["/w/b"].ino, source.ino)
			helpers.assert_eq(world.take_trace(), "link /w/a /w/b")
			world.file("/w/c", "two")
			returns(pack(fs.hard_link_create_only("/w/a", "/w/c")), false, "File exists")
			helpers.assert_eq(world.bytes("/w/c"), "two")
		end)
	end)

	helpers.it("reports the most precise native refusal", function()
		for _, case in ipairs({
			{ raise("boom"), "boom" },
			{ raise(nil), "nil" },
			{ refuse(nil, "denied"), "denied" },
			{ refuse(false), "hard link refused" },
			{ refuse(nil), "hard link refused" },
			{ refuse(1), "1" },
		}) do
			World.with(function(world, fs)
				world.file("/w/a", "one")
				world.before.link = case[1]
				returns(pack(fs.hard_link_create_only("/w/a", "/w/b")), false, case[2])
			end)
		end
	end)

	helpers.it("refuses an unusable name on either side before any native call", function()
		World.with(function(world, fs)
			world.file("/w/a", "one")
			for _, case in ipairs({ { "", "/w/b" }, { 5, "/w/b" }, { "/w/a", "" }, { "/w/a", 5 } }) do
				returns(pack(fs.hard_link_create_only(case[1], case[2])), false,
					"source and destination must be non-empty strings")
			end
			no_native_call(world)
		end)
	end)

	helpers.it("reports a missing link port", function()
		for _, withdraw in ipairs({
			function(world) world.hs.fs.link = nil end,
			function(world) world.hs.fs = nil end,
			function() _G.hs = nil end,
		}) do
			World.with(function(world)
				withdraw(world)
				returns(pack(World.reload().hard_link_create_only("/w/a", "/w/b")), false, "hs.fs.link is unavailable")
			end)
		end
	end)
end)


helpers.describe("FileSystem.remove_exact and delete", function()
	helpers.it("remove the named entry, never the target of a link", function()
		World.with(function(world, fs)
			world.file("/w/target", "kept")
			for _, operation in ipairs({ "remove_exact", "delete" }) do
				world.link("/w/link", "/w/target")
				returns(pack(fs[operation]("/w/link")), true)
				helpers.assert_eq(world.take_trace(), "remove /w/link")
				helpers.assert_eq(world.names("/w"), "cwd,home,target")
			end
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("differ on an absent entry only", function()
		World.with(function(_, fs)
			returns(pack(fs.remove_exact("/w/none")), false, "/w/none: No such file or directory")
			returns(pack(fs.delete("/w/none")), true)
		end)
	end)

	helpers.it("count only a native true, with the reason kept", function()
		for _, case in ipairs({
			{ raise("boom"), "boom", "boom (errno=nil)" },
			{ raise(nil), "nil", "nil (errno=nil)" },
			{ refuse(nil, "denied", 13), "denied", "denied (errno=13)" },
			{ refuse(false), "remove refused", "false (errno=nil)" },
			{ refuse(nil), "remove refused", "nil (errno=nil)" },
			{ refuse("yes"), "yes", "yes (errno=nil)" },
		}) do
			World.with(function(world, fs)
				world.file("/w/a", "one")
				world.before.remove = case[1]
				returns(pack(fs.remove_exact("/w/a")), false, case[2])
				helpers.assert_eq(world.log, {}, "remove_exact leaves the diagnostic to its caller")
				returns(pack(fs.delete("/w/a")), false)
				helpers.assert_eq(#world.log, 1)
				helpers.assert_eq({ world.log[1].level, world.log[1].scope }, { "error", "core.fs.adapters.file_system" })
				helpers.assert_contains(world.log[1].text, case[3])
				helpers.assert_eq(world.bytes("/w/a"), "one")
			end)
		end
	end)

	helpers.it("refuse an unusable path before any native call", function()
		World.with(function(world, fs)
			for index, path in ipairs({ "", 5, false }) do
				returns(pack(fs.remove_exact(path)), false, "path must be a non-empty string")
				helpers.assert_eq(#world.log, index - 1)
				returns(pack(fs.delete(path)), false)
				helpers.assert_eq(world.log[index].level, "error")
			end
			no_native_call(world)
		end)
	end)
end)


helpers.describe("FileSystem.exists", function()
	helpers.it("answers from the followed attributes without a command", function()
		World.with(function(world, fs)
			world.file("/w/file", "")
			world.link("/w/dangling", "/w/none")
			returns(pack(fs.exists("/w/file")), true)
			returns(pack(fs.exists("/w")), true)
			returns(pack(fs.exists("/w/none")), false)
			returns(pack(fs.exists("/w/dangling")), false)
			for _, path in ipairs({ "", 5, {} }) do returns(pack(fs.exists(path)), false) end
			world.before.attributes = raise("boom")
			returns(pack(fs.exists("/w/file")), false)
			helpers.assert_eq(world.commands, {})
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("asks test(1) when hs.fs cannot stat, and logs only an unusable answer", function()
		for _, withdraw in ipairs({
			function(world) world.hs.fs.attributes = nil end,
			function(world) world.hs.fs = nil end,
		}) do
			World.with(function(world, fs)
				world.file("/w/it's", "")
				withdraw(world)
				returns(pack(fs.exists("/w/it's")), true)
				returns(pack(fs.exists("/w/none")), false)
				helpers.assert_eq(world.commands, { "/bin/test -e '/w/it'\\''s'", "/bin/test -e '/w/none'" })
				helpers.assert_eq(world.log, {})
				for index, answer in ipairs({
					refuse("", nil, "exit", 2), refuse("", nil, "signal", 0), refuse("", nil, "signal", 1),
					refuse("", nil, "exit", nil), raise("boom"),
				}) do
					world.before.execute = answer
					returns(pack(fs.exists("/w/it's")), false)
					helpers.assert_eq(#world.log, index)
					helpers.assert_eq(world.log[index].level, "error")
				end
				-- A raised probe has no answer to quote, whatever pcall handed back.
				helpers.assert_contains(world.log[5].text, "type=false, rc=false")
				helpers.assert_contains(world.log[1].text, "type=exit, rc=2")
			end)
		end
	end)

	helpers.it("runs no command for a path a shell would cut, or without a shell", function()
		World.with(function(world, fs)
			world.hs.fs.attributes = nil
			returns(pack(fs.exists("\0")), false)
			returns(pack(fs.exists("/w\0/x")), false)
			helpers.assert_eq(world.commands, {})
			helpers.assert_eq(world.levels(), "error,error")
			world.hs.execute = nil
			returns(pack(fs.exists("/w")), false)
			helpers.assert_eq(world.levels(), "error,error,error")
			_G.hs = nil
			returns(pack(World.reload().exists("/w")), false)
			helpers.assert_eq(world.levels(), "error,error,error,error")
		end)
	end)
end)


helpers.describe("FileSystem.expand_path", function()
	helpers.it("prefers the native spelling and substitutes HOME for a path not created yet", function()
		World.with(function(world, fs)
			world.file(World.HOME .. "/real", "")
			world.link("/w/link", World.HOME .. "/real")
			for _, case in ipairs({
				{ "/w/link", "/w/home/real" }, { "~/real", "/w/home/real" }, { "~/none", "/w/home/none" },
				{ "~", "/w/home" }, { "/w/~none", "/w/~none" }, { "none~", "none~" },
			}) do
				returns(pack(fs.expand_path(case[1])), case[2])
			end
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("falls back when the native answer is unusable", function()
		for _, answer in ipairs({ raise("/raised"), refuse(""), refuse(5), refuse(nil) }) do
			World.with(function(world, fs)
				world.before.pathToAbsolute = answer
				returns(pack(fs.expand_path("~/a")), "/w/home/a")
				returns(pack(fs.expand_path("/w/a")), "/w/a")
			end)
		end
		for _, withdraw in ipairs({
			function(world) world.hs.fs.pathToAbsolute = nil end,
			function(world) world.hs.fs = nil end,
			function() _G.hs = nil end,
		}) do
			World.with(function(world)
				withdraw(world)
				returns(pack(World.reload().expand_path("~/a")), "/w/home/a")
			end)
		end
	end)

	helpers.it("drops the tilde when HOME is unknown", function()
		World.with(function(world, fs)
			world.home = false
			returns(pack(fs.expand_path("~/none")), "/none")
		end)
	end)

	helpers.it("logs an unusable path and hands it back, nil as an empty string", function()
		World.with(function(world, fs)
			returns(pack(fs.expand_path("")), "")
			returns(pack(fs.expand_path(5)), 5)
			returns(pack(fs.expand_path(nil)), "")
			helpers.assert_eq(world.levels(), "error,error,error")
		end)
	end)
end)


helpers.describe("FileSystem.append", function()
	helpers.it("adds after the existing bytes and creates an absent file", function()
		World.with(function(world, fs)
			world.file("/w/a", "one")
			returns(pack(fs.append("/w/a", "+two")), true)
			returns(pack(fs.append("/w/new", "first")), true)
			returns(pack(fs.append("/w/new", 5)), true)
			helpers.assert_eq({ world.bytes("/w/a"), world.bytes("/w/new") }, { "one+two", "first" })
			helpers.assert_eq(world.take_trace(), "open a /w/a\nwrite 4 /w/a\nopen a /w/new\nwrite 5 /w/new\n"
				.. "open a /w/new\nwrite 0 /w/new")
			helpers.assert_eq(world.log, {})
		end)
	end)

	-- `reports` counts the diagnostics: a failed write and a failed close are two.
	local REFUSALS = {
		{ "an empty path", path = "", reports = 1, text = "path must be a non-empty string" },
		{ "a path that is no string", path = 5, reports = 1, text = "path must be a non-empty string" },
		{ "an uninspectable destination", attributes = refuse(nil, "denied", 13), reports = 1 },
		{ "a FIFO", attributes = refuse({ mode = "named pipe" }), reports = 1 },
		{ "a refused open", open = refuse(nil, "denied"), opened = true, reports = 1 },
		{ "a raised open", open = raise("boom"), opened = true, reports = 1 },
		{ "a refused write", write = refuse(nil, "full"), opened = true, reports = 1 },
		{ "a raised write", write = raise("full"), opened = true, reports = 1 },
		{ "a write answering another value", write = refuse(true), opened = true, reports = 1 },
		{ "a refused close", close = refuse(nil, "full"), opened = true, reports = 1 },
		{ "a raised close", close = raise("full"), opened = true, reports = 1 },
		{ "a refused write and close", write = refuse(nil), close = refuse(false), opened = true, reports = 2 },
	}
	--- Refuses one append, for an owner of the diagnostics or for the log.
	local function assert_append_refused(case, owner)
		World.with(function(world, fs)
			world.file("/w/a", "one")
			for _, operation in ipairs({ "attributes", "open", "write", "close" }) do
				world.before[operation] = case[operation]
			end
			local opens = world.count_calls("open")
			local categories, expected = {}, {}
			for index = 1, case.reports do expected[index] = owner and "append" or "error" end
			local on_error = owner and function(category) categories[#categories + 1] = category end or nil
			returns(pack(fs.append_reporting(case.path or "/w/a", "x", on_error)), false)
			helpers.assert_eq({ categories, world.levels() }, owner and { expected, "" } or { {}, table.concat(expected, ",") })
			helpers.assert_eq(opens.calls, case.opened and 1 or 0)
			if case.text and not owner then helpers.assert_contains(world.log[1].text, case.text) end
		end)
	end

	for _, case in ipairs(REFUSALS) do
		helpers.it("refuses " .. case[1] .. " and tells its owner alone", function()
			assert_append_refused(case, true)
			assert_append_refused(case, false)
		end)
	end
end)

return true
