--- tests/unit/core/fs/test_engine_small_readers.lua

--- ==============================================================================
--- MODULE: File Head, Whole File, Shared JSON Readers and Application Folder Names
--- DESCRIPTION:
--- Exercises core/fs/engine/file_head and whole_file over real files, shared_json over a
--- recording resolver and reader, and app_folder_name over each driver.
--- ==============================================================================

local helpers = require("tests.helpers")
local json = require("core.text.engine.json")
local FileHead = require("core.fs.engine.file_head")
local WholeFile = require("core.fs.engine.whole_file")
local SharedJson = require("core.fs.engine.shared_json")
local AppFolderName = require("core.fs.engine.app_folder_name")
local AppDirs = require("core.fs._generated.app_dirs")

--- Runs body with a scratch file holding `content`.
local function with_file(content, body)
	local path = os.tmpname()
	local handle = assert(io.open(path, "wb"))
	handle:write(content)
	handle:close()
	local ok, failure = pcall(body, path)
	os.remove(path)
	if not ok then error(failure, 0) end
end

local Held = require("tests.support.core.fs.held_descriptors")

helpers.describe("whole file (engine-whole-file)", function()
	helpers.it("tells an absent file from one it cannot read", function()
		with_file("abc\r\n\0def", function(path)
			local before = Held.take()
			helpers.assert_eq(WholeFile.read(path), "abc\r\n\0def")
			helpers.assert_eq(WholeFile.read_shipped(path, "owner"), "abc\r\n\0def")
			helpers.assert_eq(Held.since(before), {}, "every handle is closed")
		end)
		with_file("", function(path) helpers.assert_eq(WholeFile.read(path), "") end)
		helpers.assert_nil(WholeFile.read("/nonexistent-dir/a"))
		helpers.assert_eq(WholeFile.is_absent(select(3, os.remove("/nonexistent-dir/a"))), true)
		helpers.assert_eq({ WholeFile.is_absent(13), WholeFile.is_absent(nil) }, { false, false })
		local ok, reason = pcall(WholeFile.read, "/")
		helpers.assert_eq({ ok, reason }, { false, "cannot read /" })
	end)

	helpers.it("opens a file by its bytes, or says why it cannot", function()
		with_file("abc\r\n\0def", function(path)
			local handle = assert(WholeFile.open(path))
			helpers.assert_eq(handle:seek("end"), 9)
			helpers.assert_eq(handle:seek("set", 5), 5)
			helpers.assert_eq(handle:read(4), "\0def")
			handle:close()
		end)
		local handle, reason, code = WholeFile.open("/nonexistent-dir/a")
		helpers.assert_nil(handle)
		helpers.assert_contains(reason, "/nonexistent-dir/a: ")
		helpers.assert_eq(code, 2)
	end)

	helpers.it("names the owner and the shipped file it cannot give", function()
		local function refusal(path)
			local ok, reason = pcall(WholeFile.read_shipped, path, "owner")
			helpers.assert_eq(ok, false)
			return reason
		end
		helpers.assert_contains(refusal("/nonexistent-dir/a"), "owner: cannot read /nonexistent-dir/a: ")
		helpers.assert_contains(refusal("/"), "owner: cannot read /: ")
		with_file("", function(path) helpers.assert_eq(refusal(path), "owner: " .. path .. " is empty") end)
	end)
end)

--- Runs body while every open gives this answer.
local function with_open(answer, body)
	local original = io.open
	io.open = answer
	local ok, failure = pcall(body)
	io.open = original
	if not ok then error(failure, 0) end
end

--- A stream whose read and close give these answers.
local function stream(read, close)
	return function() return { read = read, close = close or function() return true end } end
end

--- The exact message a call raises.
local function raised(...)
	local ok, reason = pcall(...)
	helpers.assert_eq(ok, false)
	return reason
end

helpers.describe("whole file: what the disk refuses (engine-whole-file)", function()
	local function shipped() return WholeFile.read_shipped("/a", "owner") end

	helpers.it("raises the system's own words for a file that is there but closed to it", function()
		with_open(function() return nil, "/a: Permission denied", 13 end, function()
			helpers.assert_eq(raised(WholeFile.read, "/a"), "/a: Permission denied")
			helpers.assert_eq(raised(shipped), "owner: cannot read /a: /a: Permission denied")
		end)
	end)

	helpers.it("says why a shipped file stops being read or closed", function()
		local function content() return "abc" end
		for _, case in ipairs({
			{ function() return nil, "disk error" end, nil, "owner: cannot read /a: disk error" },
			{ function() error("gone", 0) end, nil, "owner: cannot read /a: gone" },
			{ content, function() return nil, "disk full" end, "owner: cannot close /a: disk full" },
			{ content, function() error("gone", 0) end, "owner: cannot close /a: gone" },
			{ content, function() return false end, "owner: cannot close /a: false" },
		}) do
			with_open(stream(case[1], case[2]), function() helpers.assert_eq(raised(shipped), case[3]) end)
		end
	end)
end)

helpers.describe("file head: why there is no text (engine-file-head)", function()
	helpers.it("tells an absent file from an unreadable one", function()
		for _, case in ipairs({
			{ function() return nil, "none", 2 end, "absent" }, { function() return nil, "denied", 13 end, "unreadable" },
			{ function() return nil, "denied", 3 end, "unreadable" },
			{ stream(function() return nil, "disk error" end), "unreadable" },
		}) do
			with_open(case[1], function() helpers.assert_eq({ select("#", FileHead.read("/a")), FileHead.read("/a") }, { 2, nil, case[2] }) end)
		end
	end)
end)

helpers.describe("file head (engine-file-head)", function()
	helpers.it("reads the whole file or its first bytes", function()
		with_file("abc\r\n\0def", function(path)
			helpers.assert_eq(FileHead.read(path), "abc\r\n\0def")
			helpers.assert_eq(FileHead.read(path, 4), "abc\r")
			helpers.assert_eq(FileHead.read(path, 100), "abc\r\n\0def")
			helpers.assert_eq(FileHead.read(path, 0), "")
		end)
	end)

	helpers.it("answers empty text for an empty file and nil for a missing one", function()
		with_file("", function(path)
			helpers.assert_eq(FileHead.read(path), "")
			helpers.assert_eq(FileHead.read(path, 8), "")
		end)
		helpers.assert_nil(FileHead.read("/nonexistent/scratch-head", 8))
	end)

	-- A folder opens like a file and then fails every read: the metrics transfer
	-- must say it is unreadable, not that it holds something else
	helpers.it("answers nil for what opens and cannot be read", function()
		helpers.assert_nil(FileHead.read("/"))
		helpers.assert_nil(FileHead.read("/", 8))
	end)

	helpers.it("closes the file it opened", function()
		with_file("x", function(path)
			local before = Held.take()
			for _ = 1, 5 do FileHead.read(path, 1) end
			helpers.assert_eq(Held.since(before), {})
		end)
	end)
end)

--- A resolver and reader over `files`, recording every read.
local function source(files)
	local reads = {}
	return function(rel) return "/shared/" .. rel end,
		function(path) reads[#reads + 1] = path; return files[path] end, reads
end

helpers.describe("shared JSON: strict reader (engine-shared-json)", function()
	helpers.it("decodes each file once", function()
		local files = { ["/shared/a.json"] = '{"v":1}', ["/shared/b.json"] = '{"v":2}' }
		local resolve, read, reads = source(files)
		local read_json = SharedJson.strict("owner", resolve, read)
		local first = read_json("a.json")
		helpers.assert_eq(first, { v = 1 })
		files["/shared/a.json"] = '{"v":9}'
		helpers.assert_true(read_json("a.json") == first)
		helpers.assert_eq(read_json("b.json"), { v = 2 })
		helpers.assert_eq(reads, { "/shared/a.json", "/shared/b.json" })
	end)

	helpers.it("keeps null members only for a lossless read", function()
		local resolve, read = source({ ["/shared/a.json"] = '{"v":null}', ["/shared/b.json"] = '{"v":null}' })
		local read_json = SharedJson.strict("owner", resolve, read)
		helpers.assert_nil(read_json("a.json", false).v)
		helpers.assert_true(json.is_null(read_json("b.json", true).v))
	end)

	helpers.it("names its owner and the unreadable or invalid file", function()
		local resolve, read = source({ ["/shared/bad.json"] = "{", ["/shared/number.json"] = "4" })
		local read_json = SharedJson.strict("layouts", resolve, read)
		for rel, message in pairs({ ["gone.json"] = "layouts: gone.json is unreadable",
			["bad.json"] = "layouts: bad.json is not valid JSON",
			["number.json"] = "layouts: number.json is not valid JSON" }) do
			local ok, failure = pcall(read_json, rel)
			helpers.assert_eq(ok, false, rel)
			helpers.assert_eq(tostring(failure):sub(-#message), message, rel)
		end
	end)
end)

helpers.describe("shared JSON: revalidating reader (engine-shared-json)", function()
	helpers.it("answers the same value for the same bytes and decodes changed ones", function()
		local files = { ["/shared/a.json"] = '{"v":1}' }
		local resolve, read, reads = source(files)
		local read_json = SharedJson.revalidating(resolve, read)
		local first, first_error = read_json("a.json")
		helpers.assert_eq(first, { v = 1 })
		helpers.assert_nil(first_error)
		local again, again_error = read_json("a.json")
		helpers.assert_true(again == first)
		helpers.assert_nil(again_error)
		files["/shared/a.json"] = '{"v":2}'
		helpers.assert_eq(read_json("a.json"), { v = 2 })
		helpers.assert_eq(#reads, 3, "every call reads")
	end)

	helpers.it("keeps one decode per resolved path", function()
		local root = "/one/"
		local read_json = SharedJson.revalidating(function(rel) return root .. rel end, function() return "{}" end)
		local first = read_json("a.json")
		root = "/two/"
		helpers.assert_true(read_json("a.json") ~= first)
		root = "/one/"
		helpers.assert_true(read_json("a.json") == first)
	end)

	helpers.it("answers nil and why for an unreadable or invalid file, keeping the last good decode", function()
		local files = { ["/shared/a.json"] = '{"v":1}' }
		local resolve, read = source(files)
		local read_json = SharedJson.revalidating(resolve, read)
		local good = read_json("a.json")
		for bytes, message in pairs({ ["{"] = "common/a.json is not valid JSON",
			["4"] = "common/a.json is not valid JSON" }) do
			files["/shared/a.json"] = bytes
			local value, why = read_json("a.json")
			helpers.assert_nil(value)
			helpers.assert_eq(why, message)
		end
		files["/shared/a.json"] = nil
		local value, why = read_json("a.json")
		helpers.assert_nil(value)
		helpers.assert_eq(why, "common/a.json is unreadable")
		files["/shared/a.json"] = '{"v":1}'
		helpers.assert_true(read_json("a.json") == good)
	end)

	helpers.it("does not read when the shared tree does not resolve", function()
		local reads = 0
		local read_json = SharedJson.revalidating(function() return nil end, function() reads = reads + 1; return "{}" end)
		local value, why = read_json("a.json")
		helpers.assert_nil(value)
		helpers.assert_eq(why, "common/a.json is unreadable")
		helpers.assert_eq(reads, 0)
	end)
end)

helpers.describe("application folder name (engine-app-folder-name)", function()
	helpers.it("knows each driver's current and former names, case included", function()
		for _, driver in ipairs({ "macos", "linux" }) do
			helpers.assert_eq(AppFolderName.is(AppDirs[driver].folder_name, driver), true)
			local former = AppDirs.migration["former_" .. driver]
			helpers.assert_true(#former >= 1)
			for _, name in ipairs(former) do helpers.assert_eq(AppFolderName.is(name, driver), true, name) end
			helpers.assert_eq(AppFolderName.is("Documents", driver), false)
			helpers.assert_eq(AppFolderName.is(nil, driver), false)
		end
		-- The two current names differ only in case.
		helpers.assert_eq(AppFolderName.is(AppDirs.linux.folder_name, "macos"),
			AppFolderName.is(AppDirs.linux.folder_name:lower(), "macos"))
		helpers.assert_eq(AppFolderName.is(AppDirs.macos.folder_name, "linux"), false)
		helpers.assert_eq(AppFolderName.is(AppDirs.linux.folder_name:upper(), "linux"), false)
	end)

	helpers.it("refuses an unknown driver by name", function()
		for driver, message in pairs({ beos = "unknown driver beos", files = "no former names for files" }) do
			local ok, failure = pcall(AppFolderName.is, "x", driver)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find(message, 1, true) ~= nil, tostring(failure))
		end
		local ok, failure = pcall(AppFolderName.is, "x", nil)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(failure):find("unknown driver nil", 1, true) ~= nil
			or tostring(failure):find("index", 1, true) ~= nil, tostring(failure))
	end)
end)
