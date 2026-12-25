--- tests/unit/core/fs/adapters/test_storage_refusal_logs.lua

--- ==============================================================================
--- MODULE: Storage Refusal Logs
--- DESCRIPTION:
--- A setting that could not be read or written is invisible in the menus: the
--- log is where a report shows it. Each refusal writes exactly one error, a
--- write that goes through none, and a cleared store says how much it held.
--- ==============================================================================

local Fixture = require("tests.support.core.fs.storage_adapter_fixture")
local helpers, with_store = Fixture.helpers, Fixture.storage_cohort_fixture
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local Native = require("tests.support.core.fs.native_doubles")
local Logger = require("core.logger.engine.shim")
local Move = require("core.fs.engine.no_replace_move")
local Reader = require("core.fs.engine.regular_file_reader")
local Shell = require("core.process.adapters.shell_runner")
local json = require("core.text.engine.json")
local uv = require("luv")

--- Runs a body with one field of a table replaced.
--- @param holder table
--- @param field string
--- @param double any
--- @param body function
--- @return any What the body returned.
local function with_field(holder, field, double, body)
	local original = holder[field]
	holder[field] = double
	local ok, result = pcall(body)
	holder[field] = original
	if not ok then error(result, 0) end
	return result
end

--- Counts the lines logged at one level while a body runs.
--- @param level string
--- @param body function
--- @return table messages Each with its arguments in place.
local function logged(level, body)
	local lines = {}
	with_field(Logger, level, function(_, text, ...) lines[#lines + 1] = string.format(text, ...) end, body)
	return lines
end

--- Runs a body while the stage of the store answers otherwise.
--- @param path string
--- @param doubles table luv calls by name, each receiving the native call and its arguments.
--- @param body function
--- @return any What the body returned.
local function with_stage(path, doubles, body)
	local stage, overrides = nil, {}
	overrides.fs_open = function(target, ...)
		if target ~= helpers.stage_path(path) then return uv.fs_open(target, ...) end
		if doubles.fs_open then return doubles.fs_open() end
		stage = uv.fs_open(target, ...)
		return stage
	end
	for _, name in ipairs({ "fs_write", "fs_close" }) do
		overrides[name] = function(fd, ...)
			if fd == stage and doubles[name] then return doubles[name](fd) end
			return uv[name](fd, ...)
		end
	end
	return Native.with({ luv = Native.luv_with(overrides) }, body)
end

helpers.describe("storage refusal logs: a write", function()
	local function set(storage) return storage.set("a", 2) end
	local function nothing() return nil, "refused" end
	local CASES = {
		["the stage does not open"] = function(storage, path) return with_stage(path, { fs_open = nothing }, function() return set(storage) end) end,
		["the folder is not made"] = function(storage, path)
			return with_field(Shell, "run", function() return false end, function()
				return with_stage(path, { fs_open = nothing }, function() return set(storage) end)
			end)
		end,
		["the bytes are not written"] = function(storage, path) return with_stage(path, { fs_write = nothing }, function() return set(storage) end) end,
		["the stage does not close"] = function(storage, path)
			return with_stage(path, { fs_close = function(fd) uv.fs_close(fd); return nil, "EIO" end }, function() return set(storage) end)
		end,
		["the stage is not renamed"] = function(storage) return with_field(os, "rename", nothing, function() return set(storage) end) end,
	}

	helpers.it("that is refused says so once, whichever step refused", function()
		for name, refused in pairs(CASES) do
			with_store('{"a":1}', function(storage, _, path, _, _, read)
				local answer
				helpers.assert_eq(#logged("error", function() answer = refused(storage, path) end), 1, name)
				helpers.assert_eq({ answer, read(path) }, { false, '{"a":1}' }, name)
				helpers.assert_eq(logged("error", function() answer = set(storage) end), {}, name)
				helpers.assert_eq(answer, true, name)
			end)
		end
	end)

	helpers.it("that clears the store says how many settings it held, once it is done", function()
		with_store('{"a":1,"b":2,"c":3}', function(storage)
			helpers.assert_eq(logged("debug", function()
				helpers.assert_eq({ set(storage), storage.delete("c") }, { true, true })
				with_field(os, "rename", nothing, function() helpers.assert_eq(storage.clear(), false) end)
			end), {})
			local lines = logged("debug", function() helpers.assert_eq(storage.clear(), true) end)
			helpers.assert_eq({ #lines, lines[1]:match("%d+") }, { 1, "2" })
		end)
	end)
end)

helpers.describe("storage refusal logs: a read", function()
	helpers.it("of a store that is not usable says so once, at the first question", function()
		local function refused() return nil, "denied", 13 end
		for name, case in pairs({
			unreadable = { '{"a":1}', Reader, "open", refused },
			["half read"] = { '{"a":1}', Reader, "open", function() return { read = function() return nil end, close = function() return true end } end },
			malformed = { "broken" },
			["malformed and stuck"] = { "broken", Move, "move", function() return false, "EXDEV" end },
		}) do
			with_store(case[1], function(storage)
				local function ask() helpers.assert_eq({ storage.get("a", "d"), storage.has("a") }, { "d", false }, name) end
				local lines = logged("error", function()
					if case[2] then with_field(case[2], case[3], case[4], ask) else ask() end
				end)
				helpers.assert_eq(#lines, 1, name)
			end)
		end
	end)

	helpers.it("of a store never written says nothing", function()
		with_store(nil, function(storage)
			helpers.assert_eq(logged("error", function() helpers.assert_eq(storage.get("a", "d"), "d") end), {})
		end)
	end)

	helpers.it("made while an owner holds a setting says why it has no answer", function()
		with_store('{"a":1}', function(storage)
			helpers.assert_eq(storage.acquire_owned({}, { "b" }), true)
			helpers.assert_eq(#logged("error", function() helpers.assert_eq(storage.get("a", "d"), "d") end), 1)
			helpers.assert_eq(#logged("error", function() helpers.assert_eq({ storage.has("a"), storage.keys() }, { false, {} }) end), 2)
		end)
	end)

	helpers.it("asked by an owner answers it without an error of its own", function()
		local function refuse(kind) return function() return kind == "raise" and error("raised") or false, "ordinary" end end
		for _, kind in ipairs({ "refuse", "raise" }) do
			with_store('{"a":1}', function(storage)
				local owner = {}
				helpers.assert_eq(storage.acquire_owned(owner, { "a" }), true)
				helpers.assert_eq(logged("error", function()
					helpers.assert_eq({ with_field(Shell, "exec_checked", refuse(kind), function() return storage.capture_owned(owner) end) }, {}, kind)
				end), {}, kind)
			end)
		end
		with_store('{"a":1}', function(storage)
			helpers.assert_eq(storage.acquire_owned({}, { "b" }), true)
			helpers.assert_eq(#logged("error", function() helpers.assert_eq({ storage.read_exact("a") }, { false }) end), 1)
		end)
	end)

	helpers.it("of a value that cannot be copied names the setting", function()
		with_store('{"map":{"a":1}}', function(storage)
			helpers.assert_eq(storage.has("map"), true)
			local lines = logged("error", function()
				with_field(json, "encode", function() error("refused") end, function() helpers.assert_eq(storage.get("map", "d"), "d") end)
			end)
			helpers.assert_eq({ #lines, lines[1]:find("'map'", 1, true) ~= nil }, { 1, true })
		end)
	end)
end)

helpers.describe("storage refusal: a store that could not be moved aside", function()
	helpers.it("stays refused for the session, even once its file is repaired", function()
		with_store("broken", function(storage, _, path, _, write, read)
			with_field(Move, "move", function() return false, "EXDEV" end, function() helpers.assert_eq(storage.get("a", "d"), "d") end)
			write(path, '{"a":1}')
			local owner = {}
			helpers.assert_eq({ storage.set("a", 2), storage.delete("a"), storage.clear(), storage.capture_string_edit("a") == nil },
				{ false, false, false, true })
			helpers.assert_eq(storage.acquire_owned(owner, { "b" }), true)
			helpers.assert_eq({ storage.set("a", 2), storage.capture_owned(owner) }, { false })
			helpers.assert_eq(read(path), '{"a":1}')
		end)
	end)
end)
