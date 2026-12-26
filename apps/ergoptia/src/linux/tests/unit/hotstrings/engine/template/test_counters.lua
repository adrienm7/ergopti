--- tests/unit/hotstrings/engine/template/test_counters.lua

--- ==============================================================================
--- MODULE: Template Counters File (Linux)
--- DESCRIPTION:
--- What `{counter:NAME}` reads and writes: the value of an absent file or name,
--- every shape of file that refuses the counter with its own diagnostic, the
--- write that only replaces the content it read, and the file it leaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local Counters = require("hotstrings.engine.template.counters")
local FileSystem = require("core.fs.adapters.file_system")
local Json = require("core.text.engine.json")

--- A counters file holding `content`, or none.
--- @param content string|nil
--- @param body function (path)
local function with_file(content, body)
	local path = os.tmpname()
	os.remove(path)
	if content then
		local handle = assert(io.open(path, "wb"))
		handle:write(content)
		handle:close()
	end
	local ok, failure = pcall(body, path)
	os.remove(path)
	if not ok then error(failure, 0) end
end

--- The stored bytes, or nil for no file.
local function stored(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local content = handle:read("*a")
	handle:close()
	return content
end

--- Runs next_value and returns it with what was logged as an error.
local function next_of(path, name)
	local value
	local lines = Seams.logs(function() value = Counters.next_value(path, name) end)
	return value, Seams.level(lines, "error")
end

helpers.describe("template counters file (hotstring-templates)", function()
	helpers.it("logs under its own name (hotstring-templates)", function()
		with_file("broken", function(path)
			helpers.assert_eq(Seams.tags(function() Counters.next_value(path, "n") end),
				{ "hotstrings.engine.template.counters" })
		end)
	end)

	helpers.it("has the file name every driver shares (hotstring-templates)", function()
		helpers.assert_eq(Counters.FILE_NAME, "template_counters.json")
	end)

	helpers.it("starts at one for an absent file or an unused name (hotstring-templates)", function()
		with_file(nil, function(path)
			local value, errors = next_of(path, "n")
			helpers.assert_eq(value, 1)
			helpers.assert_eq(errors, {})
			helpers.assert_eq(stored(path), nil, "reading consumes nothing")
		end)
		with_file('{"counters":{"a":41,"zero":0},"version":1}', function(path)
			helpers.assert_eq(next_of(path, "a"), 42)
			helpers.assert_eq(next_of(path, "zero"), 1, "zero is a stored value, not a broken file")
			helpers.assert_eq(next_of(path, "b"), 1)
		end)
	end)

	helpers.it("refuses a file that is not a JSON object, and says that (hotstring-templates)", function()
		for _, content in ipairs({ "not json", "3", "" }) do
			with_file(content, function(path)
				local value, errors = next_of(path, "n")
				helpers.assert_eq(value, nil, content)
				helpers.assert_eq(errors, { "The counters file is not a JSON object." }, content)
			end)
		end
	end)

	helpers.it("refuses another layout or version, and says that (hotstring-templates)", function()
		for _, content in ipairs({ '{"counters":{},"version":2}', '{"counters":{}}', '{"version":1}',
			'{"counters":7,"version":1}' }) do
			with_file(content, function(path)
				local value, errors = next_of(path, "n")
				helpers.assert_eq(value, nil, content)
				helpers.assert_eq(errors, { "The counters file is not a version 1 counters object." }, content)
			end)
		end
	end)

	helpers.it("refuses a list where an object is expected (hotstring-templates)", function()
		for _, content in ipairs({ "[1,2]", '{"counters":[1],"version":1}' }) do
			with_file(content, function(path)
				helpers.assert_eq(next_of(path, "n"), nil, content)
			end)
		end
	end)

	helpers.it("refuses a file holding a value no counter can have (hotstring-templates)", function()
		for _, bad in ipairs({ '"3"', "1.5", "-1", "true" }) do
			with_file('{"counters":{"n":2,"other":' .. bad .. '},"version":1}', function(path)
				local value, errors = next_of(path, "n")
				helpers.assert_eq(value, nil, bad)
				helpers.assert_eq(errors, { "The counters file holds an invalid value." }, bad)
			end)
		end
	end)
end)

helpers.describe("template counters commit (hotstring-templates)", function()
	helpers.it("refuses an unreadable file and gives the system's detail (hotstring-templates)", function()
		local original = FileSystem.read_with_status
		FileSystem.read_with_status = function() return nil, "error", "permission denied" end
		local ok, value, errors = pcall(next_of, "/anywhere", "n")
		FileSystem.read_with_status = original
		helpers.assert_true(ok, tostring(value))
		helpers.assert_eq(value, nil)
		helpers.assert_eq(errors, { "The counters file cannot be read: permission denied." })
	end)

	helpers.it("writes the used values over the stored ones in the shared layout (hotstring-templates)", function()
		with_file('{"counters":{"a":1,"keep":9},"version":1}', function(path)
			local lines = Seams.logs(function()
				helpers.assert_eq(Counters.commit(path, { { counter = "a", value = 2 }, { counter = "new", value = 1 } }), true)
			end)
			local content = stored(path)
			helpers.assert_eq(content:sub(-1), "\n")
			helpers.assert_eq(Json.decode(content), { counters = { a = 2, keep = 9, new = 1 }, version = 1 })
			helpers.assert_eq(Seams.level(lines, "debug"), { "Persisted 2 counter(s)." })
		end)
	end)

	helpers.it("creates the file on the first commit (hotstring-templates)", function()
		with_file(nil, function(path)
			helpers.assert_eq(Counters.commit(path, { { counter = "n", value = 1 } }), true)
			helpers.assert_eq(Json.decode(stored(path)).counters.n, 1)
		end)
	end)

	helpers.it("touches nothing when no counter was used (hotstring-templates)", function()
		with_file("broken", function(path)
			local answer
			local lines = Seams.logs(function() answer = Counters.commit(path, {}) end)
			helpers.assert_eq(answer, true)
			helpers.assert_eq(lines, {})
			helpers.assert_eq(stored(path), "broken")
		end)
	end)

	helpers.it("never rewrites a file it cannot trust (hotstring-templates)", function()
		with_file('{"counters":{},"version":2}', function(path)
			local answer
			Seams.logs(function() answer = Counters.commit(path, { { counter = "n", value = 1 } }) end)
			helpers.assert_eq(answer, false)
			helpers.assert_eq(stored(path), '{"counters":{},"version":2}')
		end)
	end)

	helpers.it("keeps another writer's newer number and reports the refusal (hotstring-templates)", function()
		with_file('{"counters":{"n":1},"version":1}', function(path)
			local newer = '{"counters":{"n":50},"version":1}'
			local original = FileSystem.write_if_unchanged
			FileSystem.write_if_unchanged = function(target, content, expected)
				local handle = assert(io.open(target, "wb"))
				handle:write(newer)
				handle:close()
				return original(target, content, expected)
			end
			local answer
			local ok, lines = pcall(Seams.logs, function() answer = Counters.commit(path, { { counter = "n", value = 2 } }) end)
			FileSystem.write_if_unchanged = original
			helpers.assert_true(ok, tostring(lines))
			helpers.assert_eq(answer, false)
			helpers.assert_eq(stored(path), newer)
			local errors = Seams.level(lines, "error")
			helpers.assert_eq(#errors, 1)
			helpers.assert_eq(errors[1]:find("The counters file was not written: ", 1, true), 1)
		end)
	end)
end)
