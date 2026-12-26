--- tests/unit/core/fs/adapters/test_storage_load_refusals.lua

--- ==============================================================================
--- MODULE: Storage Load Refusals
--- DESCRIPTION:
--- A settings store that cannot be read must stay on disk, and the driver must
--- not write over it. A malformed one is moved aside, under a name no earlier
--- copy holds, before an empty store starts; when that is impossible every write
--- is refused for the session.
--- ==============================================================================

local Fixture = require("tests.support.core.fs.storage_adapter_fixture")
local helpers, with_store = Fixture.helpers, Fixture.storage_cohort_fixture
local Reader = require("core.fs.engine.regular_file_reader")
local Shell = require("core.process.adapters.shell_runner")
local Move = require("core.fs.engine.no_replace_move")

--- Runs a body with fields of loaded modules replaced, then restores them.
--- @param changes table List of { table, field, double }.
--- @param body function
local function with_fields(changes, body)
	local originals = {}
	for index, change in ipairs(changes) do
		originals[index] = change[1][change[2]]
		change[1][change[2]] = change[3]
	end
	local ok, err = pcall(body)
	for index, change in ipairs(changes) do change[1][change[2]] = originals[index] end
	if not ok then error(err, 0) end
end

--- Reads a malformed store for the first time. A search for a free name that never
--- ends is stopped after a few names: the case then fails instead of hanging.
--- @param storage table
--- @return any value What the store answers for "a".
--- @return number asked How many names were looked at.
local function first_read(storage)
	local exec_checked, asked, value = Shell.exec_checked, 0, nil
	with_fields({ { Shell, "exec_checked", function(...)
		asked = asked + 1
		if asked > 20 then error("the search for a free name does not end") end
		return exec_checked(...)
	end } }, function() value = storage.get("a", "d") end)
	return value, asked
end

--- Asserts that the store refuses every write and still answers reads as empty.
--- @param storage table
local function assert_blocked(storage)
	helpers.assert_eq({ storage.set("a", 1), storage.set_many({ a = 1 }), storage.delete("a"), storage.clear() }, { false, false, false, false })
	helpers.assert_eq({ storage.get("a", "d"), storage.has("a"), storage.keys() }, { "d", false, {} })
	helpers.assert_nil(storage.capture_string_edit("a"))
	local owner = {}
	helpers.assert_eq(storage.acquire_owned(owner, { "a" }), true)
	helpers.assert_nil(storage.capture_owned(owner))
	helpers.assert_eq(storage.set("b", 1), false)
	helpers.assert_eq(storage.release_owned(owner), true)
end

helpers.describe("storage load: a store that cannot be read", function()
	helpers.it("is kept and never written over", function()
		local closes = 0
		local function closed() closes = closes + 1; return true end
		local function text() return '{"a":1}' end
		for name, open in pairs({
			["open refused"] = function() return nil, "denied", 13 end,
			["open raises"] = function() error("raised") end,
			["another kind of file"] = function() return nil, "not regular", 22 end,
			["read raises"] = function() return { read = function() error("raised") end, close = closed } end,
			["read refuses"] = function() return { read = function() return nil, "EIO" end, close = closed } end,
			["close refuses"] = function() return { read = text, close = function() closes = closes + 1; return nil, "EIO" end } end,
			["close raises"] = function() return { read = text, close = function() closes = closes + 1; error("raised") end } end,
			["close unacknowledged"] = function() return { read = text, close = function() closes = closes + 1; return 1 end } end,
		}) do
			with_store('{"a":1}', function(storage, _, path, _, _, read)
				closes = 0
				local opened = false
				with_fields({ { Reader, "open", function(...) opened = true; return open(...) end } }, function()
					helpers.assert_eq(storage.get("a", "d"), "d", name)
				end)
				helpers.assert_true(opened)
				helpers.assert_eq(closes, (name:match("^open") or name:match("^another")) and 0 or 1, name)
				helpers.assert_eq(storage.recovery_status(), { reason = "read_failed", path = path, preserved = true }, name)
				assert_blocked(storage)
				helpers.assert_eq(read(path), '{"a":1}')
				helpers.assert_nil(read(path .. ".corrupt"))
			end)
		end
	end)

	helpers.it("is told from an absent one, which starts empty and can be written", function()
		with_store(nil, function(storage, _, path, _, _, read)
			helpers.assert_eq({ storage.get("a", "d"), storage.keys() }, { "d", {} })
			helpers.assert_nil(storage.recovery_status())
			helpers.assert_eq(storage.set("a", 1), true)
			helpers.assert_eq(read(path), '{"a":1}')
		end)
	end)
end)

helpers.describe("storage load: a malformed store", function()
	helpers.it("is moved aside, and an empty store takes its place", function()
		for _, text in ipairs({ "", "broken", '{"a":', "[1,2]", " [1]", '"{}"', "12", "null", '{"a":1} x' }) do
			with_store(text, function(storage, _, path, _, _, read)
				helpers.assert_eq(first_read(storage), "d", text)
				helpers.assert_eq(storage.recovery_status(), { reason = "invalid_json", path = path .. ".corrupt", preserved = true })
				helpers.assert_eq({ read(path .. ".corrupt"), read(path) }, { text, nil })
				helpers.assert_eq(storage.set("a", 1), true)
				helpers.assert_eq(read(path), '{"a":1}')
				helpers.assert_eq(read(path .. ".corrupt"), text)
			end)
		end
	end)

	helpers.it("is not one that only starts with blanks", function()
		with_store('\n\t {"a":1}\n', function(storage)
			helpers.assert_eq(storage.get("a"), 1)
			helpers.assert_nil(storage.recovery_status())
		end)
	end)

	helpers.it("gives a report the caller cannot change", function()
		with_store("broken", function(storage)
			first_read(storage)
			local status = storage.recovery_status()
			status.reason, status.preserved = "changed", false
			helpers.assert_eq(storage.recovery_status().reason, "invalid_json")
			helpers.assert_eq(storage.recovery_status().preserved, true)
		end)
	end)

	helpers.it("takes the first name that nothing holds", function()
		with_store("broken", function(storage, _, path, _, write, read)
			write(path .. ".corrupt", "older")
			assert(require("luv").fs_symlink(path .. ".none", path .. ".corrupt.1"))
			assert(require("luv").fs_mkdir(path .. ".corrupt.2", 448))
			first_read(storage)
			helpers.assert_eq(storage.recovery_status().path, path .. ".corrupt.3")
			helpers.assert_eq({ read(path .. ".corrupt.3"), read(path .. ".corrupt") }, { "broken", "older" })
		end)
	end)
end)

helpers.describe("storage load: a malformed store beside names that cannot be opened", function()
	--- Loads a malformed store whose first recovery name is held by something.
	--- @param hold function Receives the path to hold.
	--- @param free function Undoes what would stop the removal of the folder.
	local function assert_passed_over(hold, free)
		with_store("broken", function(storage, _, path, _, _, read)
			local held = path .. ".corrupt"
			hold(held)
			local ok, err = pcall(function()
				helpers.assert_eq(first_read(storage), "d")
				helpers.assert_eq(storage.recovery_status(), { reason = "invalid_json", path = held .. ".1", preserved = true })
				helpers.assert_eq(read(held .. ".1"), "broken")
				helpers.assert_eq({ storage.set("a", 1), read(path) }, { true, '{"a":1}' })
			end)
			free(held)
			if not ok then error(err, 0) end
		end)
	end

	helpers.it("passes over a socket, whose opening is refused, and keeps saving settings", function()
		local uv = require("luv")
		local socket = uv.new_pipe(false)
		assert_passed_over(function(held) assert(uv.pipe_bind(socket, held)) end,
			function() uv.close(socket); uv.run("nowait") end)
	end)

	helpers.it("passes over a folder its owner cannot read, and keeps saving settings", function()
		local uv = require("luv")
		assert_passed_over(function(held) assert(uv.fs_mkdir(held, 0)) end, function(held) assert(uv.fs_chmod(held, 448)) end)
	end)
end)

helpers.describe("storage load: a malformed store that another writer disturbs", function()
	helpers.it("looks for another name when a writer takes the chosen one first", function()
		with_store("broken", function(storage, _, path, _, write, read)
			local move, tried = Move.move, {}
			with_fields({ { Move, "move", function(source, target)
				tried[#tried + 1] = target
				if #tried < 3 then write(target, "theirs") end
				return move(source, target)
			end } }, function() first_read(storage) end)
			helpers.assert_eq(tried, { path .. ".corrupt", path .. ".corrupt.1", path .. ".corrupt.2" })
			helpers.assert_eq(storage.recovery_status().path, path .. ".corrupt.2")
			helpers.assert_eq({ read(path .. ".corrupt"), read(path .. ".corrupt.2") }, { "theirs", "broken" })
		end)
	end)

	helpers.it("stays in place, and blocks every write, when it cannot be moved aside", function()
		local function unreadable() return nil, "denied", 13 end
		local cases = {
			["move refused"] = { { Move, "move", function() return false, "EXDEV" end } },
			["move unacknowledged"] = { { Move, "move", function() return 1 end } },
			["move raises"] = { { Move, "move", function() error("raised") end } },
			["inspection refused"] = { { Shell, "exec_checked", function() return false, "ordinary" end } },
			["inspection raises"] = { { Shell, "exec_checked", function() error("raised") end } },
			["inspection unknown"] = { { Shell, "exec_checked", function() return true, "other" end } },
			["candidate unreadable"] = { { Reader, "open_source", unreadable } },
			["candidate raises"] = { { Reader, "open_source", function() error("raised") end } },
			["candidate not closed"] = { { Reader, "open_source", function() return { close = function() return nil end } end } },
		}
		for name, changes in pairs(cases) do
			with_store("broken", function(storage, _, path, _, _, read)
				with_fields(changes, function()
					local value, asked = first_read(storage)
					helpers.assert_eq({ value, asked <= 1 }, { "d", true }, name .. " ends the search")
				end)
				helpers.assert_eq(storage.recovery_status(), { reason = "invalid_json", path = path, preserved = false }, name)
				assert_blocked(storage)
				helpers.assert_eq({ read(path), read(path .. ".corrupt") }, { "broken", nil }, name)
			end)
		end
	end)

	helpers.it("passes a name that became a pipe since it was inspected", function()
		with_store("broken", function(storage, _, path)
			local open_source, asked = Reader.open_source, {}
			with_fields({ { Reader, "open_source", function(candidate)
				asked[#asked + 1] = candidate
				if #asked == 1 then return nil, "not regular", 22 end
				return open_source(candidate)
			end } }, function() first_read(storage) end)
			helpers.assert_eq(asked, { path .. ".corrupt", path .. ".corrupt.1" })
			helpers.assert_eq(storage.recovery_status().path, path .. ".corrupt.1")
		end)
	end)
end)
