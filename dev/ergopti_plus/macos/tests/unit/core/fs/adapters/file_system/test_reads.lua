--- tests/unit/core/fs/adapters/file_system/test_reads.lua

--- ==============================================================================
--- MODULE: FileSystem Classified Reads
--- DESCRIPTION:
--- Exact content, status and detail of read_with_status(), read_bounded() and
--- read(). A caller writes defaults over an "absent" file, so every lookup,
--- stream or identity doubt must come back as "error" with its reason, and the
--- bytes returned as "ok" must be the bytes of the file that was inspected.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

local returns = World.assert_returns
local pack = table.pack
local refuse, raise = World.refuse, World.raise

--- Reads twice, with and without a diagnostic owner: the result is the same,
--- the owner receives one fixed category and the log one error.
local function assert_refused(arrange, path, category, detail, max_bytes)
	for _, owner in ipairs({ true, false }) do
		World.with(function(world, fs)
			arrange(world)
			local categories = {}
			local on_error = owner and function(...) categories[#categories + 1] = pack(...) end or nil
			returns(pack(fs.read_with_status(path, on_error, max_bytes)), nil, "error", detail)
			helpers.assert_eq(categories, owner and { pack(category) } or {})
			helpers.assert_eq(world.levels(), owner and "" or "error")
			if not owner then helpers.assert_contains(world.log[1].text, detail) end
		end)
	end
end


helpers.describe("FileSystem.read_with_status results", function()
	helpers.it("returns the bytes of the file the route leads to", function()
		World.with(function(world, fs)
			world.file("/w/dir/file", "a\0b\n")
			world.file("/w/empty", "")
			world.file("/w/cwd/local", "here")
			world.link("/w/link", "/w/dir/file")
			world.link("/w/folder", "dir")
			local opened = {}
			world.before.open = function(path, mode) opened[#opened + 1] = path .. " " .. mode end
			returns(pack(fs.read_with_status("/w/dir/./file")), "a\0b\n", "ok")
			returns(pack(fs.read_with_status("/w/link")), "a\0b\n", "ok")
			returns(pack(fs.read_with_status("/w/folder/../empty")), "", "ok")
			returns(pack(fs.read_with_status("/w/folder/file")), "a\0b\n", "ok")
			returns(pack(fs.read_with_status("local")), "here", "ok")
			helpers.assert_eq(opened, { "/w/dir/file r", "/w/dir/file r", "/w/empty r", "/w/dir/file r", "local r" })
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("calls absent only a missing final entry under existing parents", function()
		World.with(function(world, fs)
			world.directory("/w/dir")
			world.link("/w/folder", "/w/dir")
			returns(pack(fs.read_with_status("/w/none")), nil, "absent", nil)
			returns(pack(fs.read_with_status("/w/folder/none")), nil, "absent", nil)
			returns(pack(fs.read_with_status("none")), nil, "absent", nil)
			returns(pack(fs.read("/w/none")), nil)
			helpers.assert_eq(world.levels(), "debug")
		end)
	end)

	local function nothing() end
	for _, case in ipairs({
		{ "a missing folder", nothing, "/w/no/file", "missing path prefix: /w/no" },
		{ "a dangling link", function(world) world.link("/w/link", "/w/none") end, "/w/link",
			"dangling final symlink resolves to: /w/none" },
		{ "a dangling second link", function(world) world.link("/w/a", "/w/b"); world.link("/w/b", "/w/none") end, "/w/a",
			"dangling final symlink resolves to: /w/none" },
		{ "a cycle", function(world) world.link("/w/a", "/w/b"); world.link("/w/b", "/w/a") end, "/w/a",
			"symlink cycle detected at /w/a" },
		{ "a link without a target", function(world) world.link("/w/a", nil) end, "/w/a",
			"symlink target is unavailable for /w/a" },
		{ "an empty link target", function(world) world.link("/w/a", "") end, "/w/a",
			"symlink target is unavailable for /w/a" },
		{ "a folder", function(world) world.directory("/w/dir") end, "/w/dir", "pathname is not a regular file: /w/dir" },
		{ "a file used as a folder", function(world) world.file("/w/a", "x") end, "/w/a/b",
			"non-directory path component: /w/a" },
		{ "the root", nothing, "/", "pathname has no final component" },
		{ "a listed entry whose lstat fails", function(world)
			world.file("/w/a", "x")
			world.before.symlinkAttributes = function(path) return path == "/w/a" and world.reply(nil) or nil end
		end, "/w/a", "cannot inspect '/w/a': parent lists 'a' but lstat failed" },
		{ "an entry it cannot inspect", function(world)
			world.before.symlinkAttributes = function(path) return path == "/w/a" and world.reply(5) or nil end
		end, "/w/a", "lstat returned an unexpected value for '/w/a'" },
	}) do
		helpers.it("keeps " .. case[1] .. " an error", function()
			assert_refused(case[2], case[3], "inspect", case[4])
		end)
	end

	helpers.it("follows 32 links and refuses the 33rd", function()
		local function chain(world)
			world.file("/w/end", "x")
			world.link("/w/l1", "/w/end")
			for index = 2, 33 do world.link("/w/l" .. index, "/w/l" .. (index - 1)) end
		end
		World.with(function(world, fs)
			chain(world)
			returns(pack(fs.read_with_status("/w/l32")), "x", "ok")
		end)
		assert_refused(chain, "/w/l33", "inspect", "symlink chain exceeds 32 hops")
	end)
end)


helpers.describe("FileSystem.read_with_status arguments", function()
	helpers.it("rejects an unusable path, diagnostic owner or limit before any lookup", function()
		World.with(function(world, fs)
			world.file("/w/a", "x")
			world.probes = 0
			for _, path in ipairs({ "", 5, false }) do
				local categories = {}
				returns(pack(fs.read_with_status(path, function(category) categories[#categories + 1] = category end)),
					nil, "error", "path must be a non-empty string")
				helpers.assert_eq(categories, { "validation" })
				returns(pack(fs.read_with_status(path)), nil, "error", "path must be a non-empty string")
			end
			helpers.assert_eq(world.log, {})
			returns(pack(fs.read_with_status("/w/a", "owner")), nil, "error", "diagnostic owner must be a function")
			helpers.assert_eq(world.levels(), "error")
			for _, limit in ipairs({ "5", 1.5, -1, math.maxinteger, 1 / 0, false }) do
				returns(pack(fs.read_with_status("/w/a", nil, limit)), nil, "error", "max_bytes must be a non-negative integer")
			end
			returns(pack(fs.read_bounded("/w/a")), nil, "error", "max_bytes is required")
			returns(pack(fs.read_bounded("/w/a", -1)), nil, "error", "max_bytes must be a non-negative integer")
			helpers.assert_eq({ world.levels(), world.probes }, { "error", 0 })
		end)
	end)

	helpers.it("survives a diagnostic owner that raises, and logs that once", function()
		World.with(function(world, fs)
			returns(pack(fs.read_with_status("/", raise("owner failed"))), nil, "error", "pathname has no final component")
			helpers.assert_eq(world.levels(), "error")
		end)
	end)
end)


helpers.describe("FileSystem bounded reads", function()
	helpers.it("accept a file up to the limit and read one byte more at most", function()
		for _, case in ipairs({
			{ "", 0, "ok" }, { "a", 0, "too_large" }, { "abc", 3, "ok" }, { "abcd", 3, "too_large" }, { "abcdef", 3, "too_large" },
			{ "abc", math.maxinteger - 1, "ok" },
		}) do
			World.with(function(world, fs)
				world.file("/w/a", case[1])
				local asked = {}
				world.before.read = function(_, count) asked[#asked + 1] = count end
				local expected = case[3] == "ok" and case[1] or nil
				returns(pack(fs.read_with_status("/w/a", nil, case[2])), expected, case[3])
				returns(pack(fs.read_bounded("/w/a", case[2])), expected, case[3])
				helpers.assert_eq(asked, { case[2] + 1, case[2] + 1 })
				helpers.assert_eq(world.log, {})
			end)
		end
	end)

	helpers.it("read everything without a limit", function()
		World.with(function(world, fs)
			world.file("/w/a", "abc")
			world.before.read = function(_, format) helpers.assert_eq(format, "*a") end
			returns(pack(fs.read("/w/a")), "abc")
			helpers.assert_eq(world.log, {})
		end)
	end)
end)


helpers.describe("FileSystem.read_with_status stream failures", function()
	for _, case in ipairs({
		{ "open", raise("boom"), "boom" }, { "open", refuse(nil, "denied"), "denied" }, { "open", refuse(nil), "open failed" },
		{ "read", raise("boom"), "boom" }, { "read", refuse(nil, "denied"), "denied" }, { "read", refuse(nil), "read failed" },
		{ "read", refuse(5), "5" }, { "read", refuse(nil, "denied"), "denied", 9 },
		{ "close", raise("boom"), "boom" }, { "close", refuse(nil, "denied"), "denied" },
		{ "close", refuse(false), "close failed" }, { "close", refuse("closed"), "closed" },
	}) do
		helpers.it("reports a failed " .. case[1] .. " as " .. case[3] .. (case[4] and ", bounded" or ""), function()
			assert_refused(function(world)
				world.file("/w/a", "abc")
				world.before[case[1]] = case[2]
			end, "/w/a", case[1], case[3], case[4])
		end)
	end

	helpers.it("reports the read before the close that also failed", function()
		assert_refused(function(world)
			world.file("/w/a", "abc")
			world.before.read, world.before.close = refuse(nil, "read reason"), refuse(nil, "close reason")
		end, "/w/a", "read", "read reason")
	end)

	helpers.it("lets read() return nothing for any failure", function()
		World.with(function(world, fs)
			world.file("/w/a", "abc")
			world.before.read = refuse(nil, "denied")
			returns(pack(fs.read("/w/a")), nil)
			helpers.assert_eq(world.levels(), "error,debug")
		end)
	end)
end)


--- Applies `change` once the stream is closed, before the final checks.
local function after_close(change)
	return function(world)
		world.file("/w/a", "abc")
		world.after.close = function() change(world, world.nodes["/w/a"]) end
	end
end


helpers.describe("FileSystem.read_with_status identity", function()
	for _, case in ipairs({
		{ "replaced by the same bytes", function(world) world.file("/w/a", "abc") end, "final regular file identity changed: /w/a" },
		{ "moved to another device", function(_, node) node.dev = 8 end, "final regular file identity changed: /w/a" },
		{ "removed", function(world) world.nodes["/w/a"] = nil end, "final regular file disappeared or changed type: /w/a" },
		{ "replaced by a folder", function(world, node) node.mode = "directory" end,
			"final regular file disappeared or changed type: /w/a" },
		{ "truncated", function(_, node) node.content = "a" end, "final regular file size changed: /w/a" },
		{ "modified", function(_, node) node.modification = 1 end, "final regular file modification changed: /w/a" },
		{ "changed in its metadata", function(_, node) node.change = 1 end, "final regular file change changed: /w/a" },
	}) do
		helpers.it("refuses a file " .. case[1] .. " while it was read", function()
			assert_refused(after_close(case[2]), "/w/a", "identity_changed", case[3])
		end)
	end

	helpers.it("refuses bytes that do not fill the inspected size", function()
		assert_refused(function(world)
			world.file("/w/a", "abc")
			world.after.read = refuse("ab")
		end, "/w/a", "identity_changed", "read byte length 2 does not match captured size 3: /w/a")
	end)

	helpers.it("refuses a final entry it can no longer inspect", function()
		assert_refused(function(world)
			world.file("/w/a", "abc")
			local probes = 0
			world.before.symlinkAttributes = function(path)
				if path ~= "/w/a" then return end
				probes = probes + 1
				-- The classification and the route proof answered, the identity probe does not.
				if probes == 3 then return world.reply(5) end
			end
		end, "/w/a", "identity_changed", "lstat returned an unexpected value for '/w/a'")
	end)

	helpers.it("refuses a link retargeted while its target was read", function()
		assert_refused(function(world)
			world.file("/w/a", "abc")
			world.file("/w/b", "abc")
			world.link("/w/link", "/w/a")
			world.after.close = function() world.nodes["/w/link"].target = "/w/b" end
		end, "/w/link", "path_changed", "symlink target changed: /w/link")
	end)

	helpers.it("refuses a link recreated with the same target", function()
		assert_refused(function(world)
			world.file("/w/a", "abc")
			world.link("/w/link", "/w/a")
			world.after.close = function() world.link("/w/link", "/w/a") end
		end, "/w/link", "path_changed", "symlink identity changed: /w/link")
	end)
end)


helpers.describe("FileSystem.read_with_status missing attributes", function()
	-- A host that omits one attribute must not make every read fail.
	helpers.it("skips an attribute the first inspection did not have", function()
		for _, case in ipairs({
			{ "dev", function(world) world.file("/w/a", "abc", {}); world.nodes["/w/a"].modification = 1; world.nodes["/w/a"].change = 1 end },
			{ "ino", function(world) world.file("/w/a", "abc", {}); world.nodes["/w/a"].modification = 1; world.nodes["/w/a"].change = 1 end },
			{ "modification", function(world) world.nodes["/w/a"].modification = 2 end },
			{ "change", function(world) world.nodes["/w/a"].change = 2 end },
			{ "size", function(world) world.nodes["/w/a"].content = "abcd" end },
		}) do
			World.with(function(world, fs)
				local node = world.file("/w/a", "abc")
				node.modification, node.change = 1, 1
				local first = true
				world.after.symlinkAttributes = function(path, result)
					if path == "/w/a" and first then
						first = false
						result[1][case[1]] = nil
					end
				end
				world.after.close = function() case[2](world) end
				returns(pack(fs.read_with_status("/w/a")), "abc", "ok")
			end)
		end
	end)
end)

helpers.describe("FileSystem.read_optional", function()
	helpers.it("takes a missing folder for a missing file, without a word", function()
		World.with(function(world, fs)
			world.file("/w/a", "abc")
			returns(pack(fs.read_optional("/w/a")), "abc", "ok", nil)
			returns(pack(fs.read_optional("/w/none")), nil, "absent", nil)
			returns(pack(fs.read_optional("/w/no/file")), nil, "absent")
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("logs every other failure once, with its step and reason", function()
		World.with(function(world, fs)
			world.file("/w/a", "abc")
			world.before.open = refuse(nil, "denied")
			returns(pack(fs.read_optional("/w/a")), nil, "error", "denied")
			helpers.assert_eq({ #world.log, world.log[1].level, world.log[1].scope }, { 1, "error", "core.fs.adapters.file_system" })
			helpers.assert_contains(world.log[1].text, "cannot read '/w/a' (open) — denied")
			returns(pack(fs.read_optional(nil)), nil, "error", "path must be a non-empty string")
		end)
	end)
end)

return true
