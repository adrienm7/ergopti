--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_doubtful_folder.lua

--- ==============================================================================
--- MODULE: What The Metrics Writer Does Not Trust
--- DESCRIPTION:
--- The statistics are copied only into a folder that is new, private and the
--- user's own, and nothing else is written while a flush is under way.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")
local uv = require("luv")

local DEVICE = Store.DEVICE
local DAY = "2026-10-15"
local PROCESS = "core.fs.engine.sqlite_batch_process"

--- Runs the body with `package.loaded[name]` replaced.
local function with_module(name, module, body)
	local previous = package.loaded[name]
	package.loaded[name] = module
	local ok, reason = xpcall(body, debug.traceback)
	package.loaded[name] = previous
	if not ok then error(reason, 0) end
end

--- luv with some functions replaced, each given the real one first.
local function altered(over)
	return setmetatable({}, { __index = function(_, name)
		local real = uv[name]
		if over[name] == nil then return real end
		return function(...) return over[name](real, ...) end
	end })
end

--- How many files the folders beside the store hold.
local function copied(dir, inside)
	local count = 0
	local scan = assert(uv.fs_scandir(dir))
	for name, kind in function() return uv.fs_scandir_next(scan) end do
		if kind == "directory" then count = count + copied(dir .. "/" .. name, true)
		elseif inside then count = count + 1 end
	end
	return count
end

local function refuses(over)
	Store.with({}, function(writer, db, dir)
		Store.sql(db, "INSERT INTO ngram_chars(device_id,date,app,token,c) VALUES('" .. DEVICE .. "','" .. DAY
			.. "','a','[COMMA]',1);")
		local answer
		with_module("luv", altered(over), function() answer = writer.ensure_token_encoding() end)
		helpers.assert_eq(answer, false)
		helpers.assert_eq(copied(dir), 0, "the statistics were copied")
		helpers.assert_eq(Store.value(db, "SELECT token FROM ngram_chars;"), "[COMMA]")
	end)
end

helpers.describe("metrics writer: the folder of its backup", function()
	for name, answer in pairs({
		["was not made"] = function() error("refused") end,
		["has no name"] = function() return nil end,
		["is another folder"] = function(real, template) return real((template:gsub("/metrics", "/another"))) end,
		["has a longer name"] = function(real, template) return real(template:sub(1, -7) .. "xXXXXXX") end,
		["is inside another folder"] = function(_, template)
			local parent = template:sub(1, -7) .. "a"
			assert(uv.fs_mkdir(parent, 448))
			assert(uv.fs_mkdir(parent .. "/bcde", 448))
			return parent .. "/bcde"
		end,
	}) do
		helpers.it("is not used when it " .. name, function() refuses({ fs_mkdtemp = answer }) end)
	end

	for name, change in pairs({
		["a file"] = { type = "file" }, ["another user's"] = { uid = 987654 }, ["open to others"] = { mode = 16877 },
		["of no known mode"] = { mode = "700" }, ["on no known disk"] = { dev = "disk" }, ["on a negative disk"] = { dev = -1 },
		["on half a disk"] = { dev = 1.5 }, ["on a disk past exact numbers"] = { dev = 2 ^ 53 },
		["of no known number"] = { ino = "file" }, ["of a negative number"] = { ino = -1 },
		["of half a number"] = { ino = 1.5 }, ["of a number past exact ones"] = { ino = 2 ^ 53 },
	}) do
		helpers.it("is not used when it is " .. name, function()
			refuses({ fs_lstat = function(real, path)
				local stat, message, code = real(path)
				if stat and stat.type == "directory" then
					for key, value in pairs(change) do stat[key] = value end
				end
				return stat, message, code
			end })
		end)
	end

	helpers.it("is not used when nothing can look at it", function()
		refuses({ fs_lstat = function() error("refused") end })
		refuses({ fs_lstat = function() return nil end })
	end)
end)

helpers.describe("metrics writer: one flush at a time", function()
	helpers.it("writes nothing beside a flush under way, and starts none for no device", function()
		local started = 0
		with_module(PROCESS, {
			is_available = function() return true end, close = function() return true end,
			start = function()
				started = started + 1
				return { poll = function() return nil end, cancel = function() end }
			end,
		}, function()
			Store.with({ mode = "process" }, function(writer, db)
				local function payload()
					return { raw = { typing = {}, hotstrings = {}, shortcuts = {}, switches = {} }, upserts = {} }
				end
				helpers.assert_throws(function() writer.start_flush("", payload()) end)
				helpers.assert_eq(started, 0)
				assert(writer.start_flush(DEVICE, payload()))
				helpers.assert_eq(writer.exec_sql("INSERT INTO meta VALUES('late','1');"), false)
				helpers.assert_eq(writer.register_device(DEVICE, "late"), false)
				helpers.assert_eq(Store.value(db, "SELECT count(*) FROM meta WHERE key='late';"), "0")
				helpers.assert_eq(Store.value(db, "SELECT count(*) FROM devices;"), "0")
			end)
		end)
	end)
end)

helpers.describe("metrics writer: a second store", function()
	helpers.it("is made whole when it is new, after the first one was closed", function()
		Store.with({}, function(writer, _, dir)
			writer.close_db()
			local lines = Store.logged(function() helpers.assert_eq(writer.open_db(dir .. "/second.sqlite"), true) end)
			helpers.assert_eq(Store.count(lines, "warn", "only part of its schema"), 0)
			helpers.assert_eq(writer.register_device(DEVICE, "desk"), true)
		end)
	end)
end)
