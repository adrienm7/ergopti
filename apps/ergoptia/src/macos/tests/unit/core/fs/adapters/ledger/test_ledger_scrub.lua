--- tests/unit/core/fs/adapters/ledger/test_ledger_scrub.lua

--- ==============================================================================
--- MODULE: Erasing Purged Bytes
--- DESCRIPTION:
--- A purge promises that the typed text is gone. Blanking says « done » only when
--- every byte was written, flushed and closed, and it never writes past a refusal;
--- each other file operation tells a refusal from a file that is not there.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.fs.adapters.ledger_scrub"

--- Loads the adapter over one hs table.
local function with_scrub(hs, scenario)
	helpers.with_stub_scope({ MODULE }, function() scenario(helpers.load_with_stubs(MODULE, hs or {})) end)
end

--- Runs a scenario over a real file, removed at the end.
local function with_file(text, scenario)
	local path = os.tmpname()
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
	local ok, err = xpcall(scenario, debug.traceback, path, function()
		local reader = assert(io.open(path, "rb"))
		local bytes = reader:read("a")
		reader:close()
		return bytes
	end)
	os.remove(path)
	if not ok then error(err, 0) end
end

--- Blanks two ranges through a scripted file.
--- @param answers table What seek, write, flush and close answer instead of succeeding.
--- @return any blanked The adapter's answer.
--- @return string[] acts What was asked of the file, in order.
local function blank_scripted(answers)
	local acts, handle, result = {}, {}, nil
	local function answer(name, success)
		if answers[name] == nil then return success end
		return answers[name].value
	end
	function handle.seek(_, whence, at)
		acts[#acts + 1] = "seek " .. whence .. " " .. at
		return answer("seek", at)
	end
	function handle.write(_, text)
		acts[#acts + 1] = "write [" .. text .. "]"
		return answer("write", handle)
	end
	function handle.flush()
		acts[#acts + 1] = "flush"
		return answer("flush", handle)
	end
	function handle.close()
		acts[#acts + 1] = "close"
		return answer("close", true)
	end
	with_scrub(nil, function(Scrub)
		local native = io.open
		io.open = function(path, mode)
			acts[#acts + 1] = "open " .. path .. " " .. mode
			return handle
		end
		local ok, err = pcall(function()
			result = Scrub.blank("/m/today.log", { { at = 4, length = 2 }, { at = 9, length = 3 } })
		end)
		io.open = native
		if not ok then error(err, 0) end
	end)
	return result, acts
end

local OPENED = "open /m/today.log r+b"
local REFUSED = { value = nil }

helpers.describe("ledger_scrub.blank", function()
	helpers.it("writes spaces over each range and leaves every other byte", function()
		with_scrub(nil, function(Scrub)
			with_file("abcdef\nghijkl\n", function(path, bytes)
				helpers.assert_eq(Scrub.blank(path, { { at = 0, length = 3 }, { at = 7, length = 6 } }), true)
				helpers.assert_eq(bytes(), "   def\n      \n")
			end)
		end)
	end)

	helpers.it("is done at once when no line has to go", function()
		with_scrub(nil, function(Scrub)
			with_file("kept\n", function(path, bytes)
				helpers.assert_eq(Scrub.blank(path, {}), true)
				helpers.assert_eq(bytes(), "kept\n")
			end)
		end)
	end)

	helpers.it("says no for a journal that is not there, and creates none", function()
		with_scrub(nil, function(Scrub)
			local path = os.tmpname()
			os.remove(path)
			helpers.assert_eq(Scrub.blank(path, { { at = 0, length = 1 } }), false)
			helpers.assert_nil(io.open(path, "rb"))
		end)
	end)

	helpers.it("flushes and closes once every range is written", function()
		local blanked, acts = blank_scripted({})
		helpers.assert_eq(blanked, true)
		helpers.assert_eq(acts, { OPENED, "seek set 4", "write [  ]", "seek set 9", "write [   ]", "flush", "close" })
	end)

	helpers.it("writes nothing where it could not go, and stops there", function()
		for _, position in ipairs({ REFUSED, { value = 3 } }) do
			local blanked, acts = blank_scripted({ seek = position })
			helpers.assert_eq(blanked, false)
			helpers.assert_eq(acts, { OPENED, "seek set 4", "close" })
		end
	end)

	helpers.it("stops at a refused write", function()
		local blanked, acts = blank_scripted({ write = REFUSED })
		helpers.assert_eq(blanked, false)
		helpers.assert_eq(acts, { OPENED, "seek set 4", "write [  ]", "close" })
	end)

	helpers.it("says no when the bytes may not have reached the disk", function()
		for _, step in ipairs({ "flush", "close" }) do
			local blanked, acts = blank_scripted({ [step] = REFUSED })
			helpers.assert_eq(blanked, false, step)
			helpers.assert_eq(acts[#acts], "close", step)
		end
	end)
end)

helpers.describe("ledger_scrub, the other files of a purge", function()
	helpers.it("names the append journal kept beside a ledger", function()
		with_scrub(nil, function(Scrub) helpers.assert_eq(Scrub.JOURNAL_SUFFIX, ".append-journal.json") end)
	end)

	helpers.it("answers from the attributes of the path it is given", function()
		local files = { ["/there"] = { ino = 7, size = 20, modification = 300 }, ["/odd"] = "file" }
		with_scrub({ fs = { attributes = function(path) return files[path] end } }, function(Scrub)
			helpers.assert_eq({ Scrub.exists("/there"), Scrub.exists("/gone") }, { true, false })
			helpers.assert_eq(Scrub.signature("/there"), "7:20:300")
			helpers.assert_nil(Scrub.signature("/gone"))
			helpers.assert_nil(Scrub.signature("/odd"))
		end)
	end)

	helpers.it("changes a database it closes afterwards, even when the change raises", function()
		local acts = {}
		local db = { close = function() acts[#acts + 1] = "close" end }
		local function change(opened)
			helpers.assert_true(rawequal(opened, db))
			acts[#acts + 1] = "change"
		end
		local opened = db
		with_scrub({
			fs = { attributes = function(path) return path ~= "/gone" and {} or nil end },
			sqlite3 = { open = function(path) acts[#acts + 1] = "open " .. path return opened end },
		}, function(Scrub)
			helpers.assert_eq(Scrub.with_database("/cache.db", change), true)
			helpers.assert_eq(acts, { "open /cache.db", "change", "close" })
			acts = {}
			helpers.assert_eq(Scrub.with_database("/cache.db", function() error("locked", 0) end), false)
			helpers.assert_eq(acts, { "open /cache.db", "close" })
			acts, opened = {}, nil
			helpers.assert_eq(Scrub.with_database("/cache.db", change), false)
			helpers.assert_eq(acts, { "open /cache.db" })
			acts = {}
			helpers.assert_eq(Scrub.with_database("/gone", change), true)
			helpers.assert_eq(acts, {})
		end)
	end)

	helpers.it("removes a file, and takes one that left meanwhile for removed", function()
		local asked, answer = {}, nil
		with_scrub({ fs = { attributes = function(path) return path ~= "/gone" and {} or nil end } }, function(Scrub)
			local native = os.remove
			os.remove = function(path)
				asked[#asked + 1] = path
				return table.unpack(answer, 1, 3)
			end
			local ok, err = pcall(function()
				answer = { true }
				helpers.assert_eq(Scrub.remove("/stage"), true)
				answer = { nil, "/stage: No such file or directory", 2 }
				helpers.assert_eq(Scrub.remove("/stage"), true)
				answer = { nil, "/stage: Operation not permitted", 1 }
				helpers.assert_eq(Scrub.remove("/stage"), false)
				answer = { nil, "/stage: Input/output error", 5 }
				helpers.assert_eq(Scrub.remove("/gone"), true)
			end)
			os.remove = native
			if not ok then error(err, 0) end
		end)
		helpers.assert_eq(asked, { "/stage", "/stage", "/stage" })
	end)
end)

return true
