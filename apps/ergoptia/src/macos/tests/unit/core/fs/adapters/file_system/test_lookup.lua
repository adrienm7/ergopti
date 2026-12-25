--- tests/unit/core/fs/adapters/file_system/test_lookup.lua

--- ==============================================================================
--- MODULE: FileSystem Pathname Classification
--- DESCRIPTION:
--- Exact verdicts of path_status, classify_no_follow, directory_status,
--- followed_mode and create_secure_temp_file over a modelled tree. A caller
--- creates, skips or refuses on these words, so an unreadable entry must never
--- read as absent, and an absent one never as an error.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

local returns = World.assert_returns
local pack = table.pack
local refuse, raise = World.refuse, World.raise

--- Records the paths one native operation receives.
local function watch(world, operation)
	local paths = {}
	world.before[operation] = function(path) paths[#paths + 1] = path end
	return paths
end


helpers.describe("FileSystem.path_status", function()
	helpers.it("refuses anything that is not a non-empty string", function()
		World.with(function(world, fs)
			for _, path in ipairs({ "", 5, false, {} }) do
				returns(pack(fs.path_status(path)), "error", "path must be a non-empty string")
				returns(pack(fs.classify_no_follow(path)), nil, "error", "path must be a non-empty string")
			end
			helpers.assert_eq(world.probes, 0)
		end)
	end)

	helpers.it("returns the entry's own attributes, a link not followed", function()
		World.with(function(world, fs)
			local file = world.file("/w/dir/file", "abc")
			local link = world.link("/w/link", "/w/dir/file")
			local status, attributes = fs.path_status("/w/dir/file")
			helpers.assert_eq({ status, attributes.mode, attributes.ino, attributes.size }, { "present", "file", file.ino, 3 })
			status, attributes = fs.path_status("/w/link")
			helpers.assert_eq({ status, attributes.mode, attributes.ino, attributes.target },
				{ "present", "link", link.ino, "/w/dir/file" })
			local found, verdict, detail = fs.classify_no_follow("/w/link")
			helpers.assert_eq({ found.ino, verdict, detail }, { link.ino, "ok" })
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("proves an absence from the nearest listed parent only", function()
		World.with(function(world, fs)
			world.file("/w/dir/other", "")
			for _, case in ipairs({
				{ "/w/dir/none", { "/w/dir/none", "/w/dir" }, { "/w/dir" } },
				{ "/w/no/deep/none", { "/w/no/deep/none", "/w/no/deep", "/w/no", "/w" }, { "/w" } },
				{ "/none", { "/none" }, { "/" } },
				{ "none", { "none" }, { "." } },
				{ "C:/none", { "C:/none" }, { "C:/" } },
			}) do
				world.directory("/w/cwd/C:")
				local probed, listed = watch(world, "symlinkAttributes"), watch(world, "dir")
				returns(pack(fs.path_status(case[1])), "absent")
				helpers.assert_eq(probed, case[2], case[1])
				helpers.assert_eq(listed, case[3], case[1])
				returns(pack(fs.classify_no_follow(case[1])), nil, "absent")
			end
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("keeps every ambiguous probe an error with its reason", function()
		local prefix = "cannot inspect '/w/entry': "
		for _, case in ipairs({
			{ "attributes with an error", { symlinkAttributes = refuse({ mode = "file" }, "odd") },
				"lstat returned attributes and an error for '/w/entry': odd" },
			{ "a value that is no table", { symlinkAttributes = refuse("file") },
				"lstat returned an unexpected value for '/w/entry'" },
			{ "a listed entry", { symlinkAttributes = refuse(nil, "denied") },
				prefix .. "parent lists 'entry' but lstat failed; lstat: denied" },
			{ "a listed entry without a reason", { symlinkAttributes = refuse(nil) },
				prefix .. "parent lists 'entry' but lstat failed" },
			{ "a raised lstat", { symlinkAttributes = raise("boom") },
				prefix .. "parent lists 'entry' but lstat failed; lstat: boom" },
		}) do
			World.with(function(world, fs)
				world.file("/w/entry", "x")
				world.file("/w/zz", "x")
				world.before = case[2]
				returns(pack(fs.path_status("/w/entry")), "error", case[3])
				returns(pack(fs.classify_no_follow("/w/entry")), nil, "error", case[3])
			end)
		end
	end)
end)


helpers.describe("FileSystem.path_status listing", function()
	helpers.it("does not call an entry absent when its existing parent cannot be listed", function()
		World.with(function(world, fs)
			world.directory("/w/locked")
			world.before.dir = raise("permission denied")
			returns(pack(fs.path_status("/w/locked/none")), "error",
				"cannot inspect '/w/locked/none': cannot list parent '/w/locked': permission denied; lstat: lstat refused")
			-- An unlistable grandparent proves nothing about the missing parent either.
			returns(pack(fs.path_status("/w/gone/none")), "error",
				"cannot inspect '/w/gone/none': cannot list parent '/w/gone': permission denied; lstat: lstat refused")
		end)
	end)

	helpers.it("needs a basename to search for", function()
		World.with(function(world, fs)
			for _, path in ipairs({ "/w/none/", "/" }) do
				world.before.symlinkAttributes = refuse(nil, "denied")
				returns(pack(fs.path_status(path)), "error",
					"cannot inspect '" .. path .. "': pathname has no basename; lstat: denied")
			end
		end)
	end)

	helpers.it("accepts only a complete listing from the directory port", function()
		for _, case in ipairs({
			{ { nil, true, n = 2 }, "error", "cannot list parent '/w': nil" },
			{ { {}, false, "half read", n = 3 }, "error", "cannot list parent '/w': half read" },
			{ { { "nones" }, true, n = 2 }, "absent" },
		}) do
			World.with(function(_, fs)
				require("core.fs.engine.dir").try_entries = function(parent)
					helpers.assert_eq(parent, "/w")
					return table.unpack(case[1], 1, case[1].n)
				end
				local status, detail = fs.path_status("/w/none")
				helpers.assert_eq(status, case[2])
				helpers.assert_eq(detail, case[3] and "cannot inspect '/w/none': " .. case[3] .. "; lstat: lstat refused")
			end)
		end
	end)

	helpers.it("refuses when the directory port is missing", function()
		for _, port in ipairs({ true, {} }) do
			World.with(function()
				package.loaded["core.fs.engine.dir"] = port
				returns(pack(World.reload().path_status("/w/none")), "error",
					"cannot inspect '/w/none': infra.fs_dir.try_entries is unavailable; lstat: lstat refused")
			end)
		end
	end)
end)


helpers.describe("FileSystem.directory_status", function()
	helpers.it("follows a final link and accepts only a directory", function()
		World.with(function(world, fs)
			local directory = world.directory("/w/dir")
			world.file("/w/file", "")
			world.link("/w/to_dir", "/w/dir")
			world.link("/w/to_file", "/w/file")
			local followed = world.count_calls("attributes")
			local status, attributes = fs.directory_status("/w/dir")
			helpers.assert_eq({ status, attributes.mode, attributes.ino }, { "present", "directory", directory.ino })
			helpers.assert_eq(followed.calls, 0, "a real directory needs no second probe")
			status, attributes = fs.directory_status("/w/to_dir")
			helpers.assert_eq({ status, attributes.mode, attributes.ino }, { "present", "directory", directory.ino })
			helpers.assert_eq(followed.calls, 1)
			returns(pack(fs.directory_status("/w/file")), "error", "input root is not a directory")
			returns(pack(fs.directory_status("/w/to_file")), "error", "input root is not a directory")
			returns(pack(fs.directory_status("/w/none")), "absent", nil)
			for _, path in ipairs({ "w/dir", "", 5 }) do
				returns(pack(fs.directory_status(path)), "error", "directory root must be an absolute pathname")
			end
		end)
	end)

	helpers.it("keeps an unreadable link target an error with its reason", function()
		for _, case in ipairs({
			{ raise("boom"), "boom" },
			{ refuse(nil, "denied"), "denied" },
			{ refuse(nil), "cannot inspect directory link target" },
			{ refuse({ mode = "directory" }, "odd"), "odd" },
		}) do
			World.with(function(world, fs)
				world.directory("/w/dir")
				world.link("/w/link", "/w/dir")
				world.before.attributes = case[1]
				returns(pack(fs.directory_status("/w/link")), "error", case[2])
			end)
		end
	end)

	helpers.it("passes a failed probe of the root through", function()
		World.with(function(world, fs)
			world.directory("/w/dir")
			world.before.symlinkAttributes = refuse({}, "odd")
			returns(pack(fs.directory_status("/w/dir")), "error",
				"lstat returned attributes and an error for '/w/dir': odd")
		end)
	end)
end)


helpers.describe("FileSystem.followed_mode", function()
	local MISSING = "No such file or directory"

	helpers.it("names the followed mode, and a dangling link absent", function()
		World.with(function(world, fs)
			world.file("/w/file", "")
			world.put("/w/fifo", { mode = "named pipe" })
			world.link("/w/link", "/w/fifo")
			world.link("/w/dangling", "/w/none")
			returns(pack(fs.followed_mode("/w/file")), "present", "file")
			returns(pack(fs.followed_mode("/w/link")), "present", "named pipe")
			returns(pack(fs.followed_mode("/w/dangling")), "absent")
			returns(pack(fs.followed_mode("/w/none")), "absent")
			for _, path in ipairs({ "w/file", "", 5 }) do
				returns(pack(fs.followed_mode(path)), "error", "path must be an absolute pathname")
			end
		end)
	end)

	helpers.it("takes only the native missing reason as an absence", function()
		local other = {}
		for _, case in ipairs({
			{ refuse(nil, "anything", 2), "absent" },
			{ refuse(nil, MISSING), "absent" },
			{ refuse(nil, "stat '/w/x': " .. MISSING), "absent" },
			{ refuse(nil, ": " .. MISSING), "absent" },
			{ refuse(nil, "x" .. MISSING), "error", "x" .. MISSING },
			{ refuse(nil, MISSING .. " in '/w/x': denied"), "error", MISSING .. " in '/w/x': denied" },
			{ refuse(nil, "stat: " .. MISSING, 13), "error", "stat: " .. MISSING },
			{ refuse(nil, other), "error", tostring(other) },
			{ refuse(nil), "error", "cannot inspect the link target" },
			{ raise("boom"), "error", "boom" },
		}) do
			World.with(function(world, fs)
				world.before.attributes = case[1]
				helpers.assert_eq({ fs.followed_mode("/w/x") }, { case[2], case[3] })
			end)
		end
	end)
end)


helpers.describe("FileSystem without its native ports", function()
	helpers.it("answers with the missing port instead of an absence", function()
		local unavailable = {
			attributes = function(world) world.hs.fs.attributes = nil end,
			fs = function(world) world.hs.fs = nil end,
			host = function() _G.hs = nil end,
		}
		for name, withdraw in pairs(unavailable) do
			World.with(function(world)
				world.directory("/w/dir")
				world.link("/w/link", "/w/dir")
				withdraw(world)
				local fs = World.reload()
				returns(pack(fs.followed_mode("/w/link")), "error", "hs.fs.attributes is unavailable")
				if name == "attributes" then
					returns(pack(fs.directory_status("/w/link")), "error", "hs.fs.attributes is unavailable")
				else
					local status, detail = fs.path_status("/w/link")
					helpers.assert_eq(status, "error")
					helpers.assert_contains(detail, "; lstat: hs.fs.symlinkAttributes is unavailable")
				end
			end)
		end
	end)

	helpers.it("answers with the missing lstat while the listing still works", function()
		World.with(function(world, fs)
			world.file("/w/file", "")
			world.hs.fs.symlinkAttributes = nil
			returns(pack(fs.path_status("/w/file")), "error", "cannot inspect '/w/file': "
				.. "parent lists 'file' but lstat failed; lstat: hs.fs.symlinkAttributes is unavailable")
		end)
	end)

	helpers.it("reports a port withdrawn while a link is being followed", function()
		for _, withdraw in ipairs({
			function(world) world.hs.fs = nil end,
			function(world) world.hs.fs.attributes = nil end,
		}) do
			World.with(function(world, fs)
				world.directory("/w/dir")
				world.link("/w/link", "/w/dir")
				world.after.symlinkAttributes = function() withdraw(world) end
				returns(pack(fs.directory_status("/w/link")), "error", "hs.fs.attributes is unavailable")
			end)
		end
	end)
end)


helpers.describe("FileSystem.create_secure_temp_file", function()
	helpers.it("returns the created file with its identity", function()
		World.with(function(world, fs)
			local file = world.file("/w/tmp/lua_1", "")
			os.tmpname = function() return "/w/tmp/lua_1" end
			returns(pack(fs.create_secure_temp_file()), "/w/tmp/lua_1", nil, { dev = file.dev, ino = file.ino })
		end)
	end)

	helpers.it("reports the exact allocation or classification refusal", function()
		for _, case in ipairs({
			{ function() error("boom", 0) end, "boom" },
			{ function() return nil end, "os.tmpname returned no pathname" },
			{ function() return "" end, "" },
			{ function() return 5 end, "5" },
			{ function() return "/w/none" end, "os.tmpname did not create a regular file" },
			{ function() return "/w/link" end, "os.tmpname did not create a regular file" },
			{ function() return "/w/odd" end, "lstat returned an unexpected value for '/w/odd'" },
		}) do
			World.with(function(world, fs)
				world.file("/w/file", "")
				world.link("/w/link", "/w/file")
				world.before.symlinkAttributes = function(path)
					if path == "/w/odd" then return world.reply("odd") end
				end
				os.tmpname = case[1]
				returns(pack(fs.create_secure_temp_file()), nil, case[2])
			end)
		end
	end)
end)

return true
