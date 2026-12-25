--- tests/unit/core/fs/engine/bounds/test_dir_listing_bounds.lua

--- ==============================================================================
--- MODULE: Directory Listing Bounds
--- DESCRIPTION:
--- What each listing form returns when enumeration stops half way, what it logs,
--- and the limits of the bounded private listing.
---
--- WHY: callers delete or skip files on the word of a complete listing, so a
--- partial one must never pass for complete, and a private name must never reach
--- the log.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = { "core.fs.engine.dir", "core.logger.engine.logger" }

--- Runs one scenario over a directory double with Hammerspoon's contract: the
--- factory returns the iterator, the state it requires, and that state to close.
--- @param entries table Entry values, served in order; a function is called.
--- @param scenario function Receives the module and its observations.
local function with_directory(entries, scenario)
	local seen = { opened = {}, closed = 0, logs = {} }
	local previous = hs.fs.dir
	local ran, failure = xpcall(helpers.with_fresh_modules, debug.traceback, OWNED, function()
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, format, ...)
			seen.logs[#seen.logs + 1] = tag .. ": " .. string.format(format, ...)
		end
		package.loaded["core.logger.engine.logger"] = logger
		hs.fs.dir = function(path)
			seen.opened[#seen.opened + 1] = path
			local state = setmetatable({ next = 0 }, { __close = function() seen.closed = seen.closed + 1 end })
			local function step(current)
				assert(rawequal(current, state), "directory metatable expected")
				current.next = current.next + 1
				local entry = entries[current.next]
				if type(entry) == "function" then return entry() end
				return entry
			end
			return step, state, nil, state
		end
		scenario(require("core.fs.engine.dir"), seen)
	end)
	hs.fs.dir = previous
	if not ran then error(failure, 0) end
end

--- Raises in the middle of an enumeration.
local function lost() error("volume went away", 0) end

helpers.describe("complete directory listings", function()
	helpers.it("discards the names read before a failure", function()
		with_directory({ "a", "b", lost }, function(Dir, seen)
			helpers.assert_eq(table.pack(Dir.try_entries("/d")), { n = 3, {}, false, "volume went away" })
			helpers.assert_eq(#seen.logs, 1)
			helpers.assert_contains(seen.logs[1], "fs_dir: ")
			helpers.assert_contains(seen.logs[1], "'/d'")
			helpers.assert_contains(seen.logs[1], "volume went away")
			helpers.assert_eq(table.pack(Dir.try_entries_quiet("/d")), { n = 3, {}, false, "volume went away" })
			helpers.assert_eq(#seen.logs, 1, "the quiet form logs nothing")
			helpers.assert_eq(table.pack(Dir.entries("/d")), { n = 1, {} })
			helpers.assert_eq(#seen.logs, 2)
			helpers.assert_eq(seen.closed, 3)
		end)
	end)

	helpers.it("returns every name and the proof of completeness", function()
		with_directory({ ".", "..", "a" }, function(Dir, seen)
			helpers.assert_eq(table.pack(Dir.try_entries("/d")), { n = 2, { ".", "..", "a" }, true })
			helpers.assert_eq(table.pack(Dir.try_entries_quiet("/d")), { n = 2, { ".", "..", "a" }, true })
			helpers.assert_eq(table.pack(Dir.entries("/d")), { n = 1, { ".", "..", "a" } })
			helpers.assert_eq(seen.opened, { "/d", "/d", "/d" })
			helpers.assert_eq(seen.logs, {})
		end)
	end)

	helpers.it("refuses an unusable path without opening it", function()
		with_directory({ "a" }, function(Dir, seen)
			for _, path in ipairs({ "", "/a\0b", "\0a", 7, false }) do
				helpers.assert_eq(table.pack(Dir.try_entries(path)), { n = 3, {}, false, "invalid directory path" })
			end
			helpers.assert_eq(seen.opened, {})
			helpers.assert_eq(seen.logs, {})
		end)
	end)
end)

helpers.describe("bounded private listings", function()
	for _, case in ipairs({
		{ "an exact fit", { "a", "b" }, 2, { "a", "b" }, false },
		{ "one entry too many", { "a", "b", "c" }, 2, { "a", "b" }, true },
		{ "dot entries after an exact fit", { "a", "b", ".", ".." }, 2, { "a", "b" }, false },
		{ "names that only start with a dot", { ".a", "...", "a." }, 9, { ".a", "...", "a." }, false },
		{ "the smallest limit", { "a", "b" }, 1, { "a" }, true },
		{ "the largest limit", { "a" }, 256, { "a" }, false },
		{ "an empty directory", {}, 3, {}, false },
		{ "the longest name", { ("n"):rep(4096) }, 1, { ("n"):rep(4096) }, false },
	}) do
		helpers.it("keeps " .. case[1], function()
			with_directory(case[2], function(Dir, seen)
				helpers.assert_eq(table.pack(Dir.collect_private("/d", case[3])),
					{ n = 1, { names = case[4], truncated = case[5] } })
				helpers.assert_eq(seen.opened, { "/d" })
				helpers.assert_eq(seen.closed, 1)
			end)
		end)
	end

	for _, case in ipairs({
		{ "a relative path", "d", 2 }, { "an empty path", "", 2 }, { "a path with a NUL", "/d\0x", 2 },
		{ "a path that is not a string", 7, 2 }, { "a zero limit", "/d", 0 }, { "a limit above 256", "/d", 257 },
		{ "a fractional limit", "/d", 1.5 }, { "a textual limit", "/d", "2" }, { "no limit", "/d", nil },
	}) do
		helpers.it("refuses " .. case[1] .. " without opening anything", function()
			with_directory({ "a" }, function(Dir, seen)
				helpers.assert_eq(table.pack(Dir.collect_private(case[2], case[3])), { n = 2, nil, "listing_refused" })
				helpers.assert_eq(seen.opened, {})
			end)
		end)
	end

	for _, case in ipairs({
		{ "an empty name", "" }, { "a name longer than the limit", ("n"):rep(4097) }, { "a name with a NUL", "a\0b" },
		{ "a name with a separator", "a/b" }, { "a name starting with a NUL", "\0a" }, { "an absolute name", "/a" }, { "a name that is not a string", 7 }, { "a failing step", lost },
	}) do
		helpers.it("refuses the whole listing for " .. case[1] .. ", silently", function()
			with_directory({ "a", case[2], "c" }, function(Dir, seen)
				helpers.assert_eq(table.pack(Dir.collect_private("/d", 9)), { n = 2, nil, "listing_refused" })
				helpers.assert_eq(seen.closed, 1)
				helpers.assert_eq(seen.logs, {})
			end)
		end)
	end
end)

return true
