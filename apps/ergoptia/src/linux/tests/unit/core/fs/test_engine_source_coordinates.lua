--- tests/unit/core/fs/test_engine_source_coordinates.lua

--- ==============================================================================
--- MODULE: Loader Source and Native Path Text Boundaries
--- DESCRIPTION:
--- Edges of module_source_identity and native_path that the shared contracts
--- leave open: refused anchors, sibling suffix matching, the drive root and
--- the anchors of each separator pattern.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identity = require("core.fs.engine.module_source_identity")
local Path = require("core.fs.engine.native_path")

--- Runs body on a modelled host.
local function on_host(separator, body)
	local saved = package.config
	package.config = separator .. saved:sub(2)
	local ok, failure = xpcall(body, debug.traceback)
	package.config = saved
	if not ok then error(failure, 0) end
end

local function posix(body) return function() on_host("/", body) end end
local function windows(body) return function() on_host("\\", body) end end

helpers.describe("loader source coordinates: refusals (engine-source-identity)", function()
	helpers.it("refuses what is not an @file source with a name", posix(function()
		for label, source in pairs({ number = 7, table = {}, empty = "", bare = "@", chunk = "=x", text = "/a/b.lua",
			nul = "@/a\0b", root = "@/", dot = "@/.", cancelled = "@/a/.." }) do
			helpers.assert_nil(Identity.normalize(source), label)
		end
		helpers.assert_nil(Identity.normalize(nil))
	end))

	helpers.it("requires an absolute NUL-free anchor for a relative source", posix(function()
		helpers.assert_nil(Identity.normalize("@a.lua"))
		helpers.assert_nil(Identity.normalize("@a.lua", 4))
		helpers.assert_nil(Identity.normalize("@a.lua", "relative/dir"))
		helpers.assert_nil(Identity.normalize("@a.lua", "/di\0r"))
		helpers.assert_eq(Identity.normalize("@a.lua", "/dir/"), "@/dir/a.lua")
		helpers.assert_nil(Identity.normalize("@../../a.lua", "/dir"), "above the root")
		helpers.assert_eq(Identity.normalize("@../a.lua", "/dir/sub"), "@/dir/a.lua")
	end))

	helpers.it("keeps a name that only looks like a traversal", posix(function()
		helpers.assert_eq(Identity.normalize("@/a/.../b..c"), "@/a/.../b..c")
		helpers.assert_eq(Identity.normalize("@//a//b.lua"), "@/a/b.lua")
	end))

	helpers.it("takes a drive only at the start of a Windows source", windows(function()
		helpers.assert_nil(Identity.normalize("@lib/C:/a.lua"), "a drive inside a relative source")
		helpers.assert_eq(Identity.normalize("@C:\\a\\..\\b.lua"), "@C:/b.lua")
		helpers.assert_eq(Identity.normalize("@b.lua", "/dir\\sub"), "@/dir/sub/b.lua")
	end))

	helpers.it("never equates two sources it cannot read", posix(function()
		helpers.assert_eq(Identity.same("=a", "=a"), false)
		helpers.assert_eq(Identity.same("@/a.lua", "=a"), false)
		helpers.assert_eq(Identity.same("=a", "@/a.lua"), false)
		helpers.assert_eq(Identity.same("@/a.lua", "@/a.lua"), true)
	end))
end)

helpers.describe("loader source coordinates: exact spelling (engine-source-identity)", function()
	helpers.it("requires the @ marker and a name after it", posix(function()
		helpers.assert_nil(Identity.normalize("=/a/b.lua"))
		helpers.assert_nil(Identity.normalize("@", "/dir"))
		helpers.assert_nil(Identity.normalize("@C:/a.lua"), "no drive on a POSIX host")
	end))

	helpers.it("keeps tildes as name bytes", posix(function()
		helpers.assert_eq(Identity.normalize("@/a~b.lua"), "@/a~b.lua")
		helpers.assert_eq(Identity.normalize("@~", "/d~"), "@/d~/~")
		helpers.assert_eq(Identity.sibling("@/a/~", "~", "c.lua"), "@/a/c.lua")
	end))

	helpers.it("tells two readable sources apart", posix(function()
		helpers.assert_eq(Identity.same("@/a.lua", "@/b.lua"), false)
		helpers.assert_eq(Identity.normalize("@/a/../b.lua"), "@/b.lua")
	end))

	helpers.it("leaks no working value into the globals", posix(function()
		Identity.sibling("@/root/dir/writer.lua", "dir/writer.lua", "reader.lua")
		helpers.assert_nil(rawget(_G, "prefix"))
	end))
end)

helpers.describe("loader source coordinates: siblings (engine-source-identity)", function()
	helpers.it("matches the suffix on whole components only", posix(function()
		helpers.assert_eq(Identity.sibling("@/root/dir/writer.lua", "dir/writer.lua", "reader.lua"), "@/root/reader.lua")
		helpers.assert_nil(Identity.sibling("@/root/mydir/writer.lua", "dir/writer.lua", "reader.lua"))
		helpers.assert_nil(Identity.sibling("@/root/dir/writer.lua", "dir/other.lua", "reader.lua"))
	end))

	helpers.it("derives beside an anchor when the whole source is the suffix", posix(function()
		helpers.assert_eq(Identity.sibling("@/a/b.lua", "/a/b.lua", "c.lua", "/anchor"), "@/anchor/c.lua")
	end))

	helpers.it("refuses an unreadable source and a missing suffix or sibling", posix(function()
		helpers.assert_nil(Identity.sibling("=x", "b.lua", "c.lua"))
		for label, pair in pairs({ ["no suffix"] = { nil, "c.lua" }, ["numeric suffix"] = { 5, "c.lua" },
			["empty suffix"] = { "", "c.lua" }, ["no sibling"] = { "b.lua", nil }, ["numeric sibling"] = { "b.lua", 5 },
			["empty sibling"] = { "b.lua", "" } }) do
			helpers.assert_nil(Identity.sibling("@/a/b.lua", pair[1], pair[2]), label)
		end
	end))
end)

helpers.describe("native path: anchors and bounds (engine-native-path)", function()
	helpers.it("gives the kernel's PATH_MAX", function()
		helpers.assert_eq(Path.LINUX_PATH_MAX, 4096)
	end)

	helpers.it("treats a tilde as part of a name, never as a separator", posix(function()
		helpers.assert_eq(Path.is_rooted("~/a"), false)
		helpers.assert_eq(Path.has_trailing_separator("a~"), false)
		helpers.assert_eq(Path.without_trailing_separators("a~/"), "a~")
		helpers.assert_eq(Path.dirname("/d~/x~y"), "/d~")
		helpers.assert_eq(Path.basename("a/x~y"), "x~y")
		helpers.assert_nil(Path.directory_prefix("x~y"))
		helpers.assert_eq(Path.directory_prefix("/x~y"), "/", "the root alone is a prefix")
		helpers.assert_eq(Path.components("/x~y/z"), { "x~y", "z" })
		helpers.assert_eq(Path.has_separator("x~y"), false)
	end))

	helpers.it("has no parent for a path ending in a separator", posix(function()
		helpers.assert_nil(Path.dirname("/a/"))
		helpers.assert_eq(Path.dirname("/a"), "")
		helpers.assert_eq(Path.dirname("a//b"), "a/")
	end))

	helpers.it("accepts only a leading letter drive with a separator", windows(function()
		helpers.assert_eq(Path.is_absolute("ab:/x"), false)
		helpers.assert_eq(Path.is_absolute("1:/x"), false)
		helpers.assert_eq(Path.is_absolute("C:x"), false)
		helpers.assert_eq(Path.is_absolute("\\x"), true)
		helpers.assert_eq(Path.is_rooted("a\\x"), false)
	end))

	helpers.it("reads only the end of a path for its trailing separator and last name", posix(function()
		helpers.assert_eq(Path.has_trailing_separator("a/b"), false)
		helpers.assert_eq(Path.is_rooted("a/b"), false)
		helpers.assert_eq(Path.basename("a/b"), "b")
		helpers.assert_eq(Path.directory_prefix("a/b/"), "a/b/")
		helpers.assert_eq(Path.with_trailing_separator("a"), "a/")
		helpers.assert_eq(Path.without_trailing_separators("///"), "")
		helpers.assert_eq(select("#", Path.without_trailing_separators("a/")), 1)
	end))
end)
