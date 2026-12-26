--- _shared/tests/lua/layouts/emulation/emulation_recents_contract.lua

--- ==============================================================================
--- MODULE: Recently Emulated Layouts Contract
--- DESCRIPTION:
--- Pins the bounds of layouts/engine/emulation/recents.lua: where its length
--- comes from, which stored values are refused, and how a choice and the quick
--- choices are cut to that length.
--- ==============================================================================

local M = {}

local MODULE = "layouts.engine.emulation.recents"

--- Loads a fresh module reading the layout defaults from `text` (nil: no file).
local function with_defaults(text, body)
	local path = os.tmpname()
	if text == nil then
		os.remove(path)
	else
		local handle = assert(io.open(path, "wb"))
		handle:write(text)
		handle:close()
	end
	local saved_module = package.loaded[MODULE]
	local saved_paths = package.loaded["core.fs.engine.paths"]
	local asked = {}
	package.loaded["core.fs.engine.paths"] = { shared = function(relative) asked[#asked + 1] = relative; return path end }
	package.loaded[MODULE] = nil
	local ok, failure = xpcall(function() body(require(MODULE), asked, path) end, debug.traceback)
	package.loaded[MODULE] = saved_module
	package.loaded["core.fs.engine.paths"] = saved_paths
	os.remove(path)
	if not ok then error(failure, 0) end
end

local function join(list) return table.concat(list, " ") end

local function count_cases(helpers)
	helpers.it("reads its length from the shared layout defaults, once", function()
		for _, count in ipairs({ 1, 3 }) do
			with_defaults('{"emulation":{"recent_count":' .. count .. '}}', function(Recents, asked, path)
				helpers.assert_eq(Recents.count(), count)
				os.remove(path)
				helpers.assert_eq(Recents.count(), count, "the defaults are not reread")
				helpers.assert_eq(#asked, 1)
				helpers.assert_eq(asked[1], "layouts/data/defaults.json")
			end)
		end
	end)

	helpers.it("closes the defaults it read", function()
		with_defaults('{"emulation":{"recent_count":2}}', function(Recents)
			local open, closed = io.open, 0
			io.open = function(...)
				local handle = assert(open(...))
				return { read = function(_, ...) return handle:read(...) end, close = function()
					closed = closed + 1
					return handle:close()
				end }
			end
			local ok, count = pcall(Recents.count)
			io.open = open
			helpers.assert_eq({ ok, count, closed }, { true, 2, 1 })
		end)
	end)

	helpers.it("refuses defaults that declare no whole length of at least one", function()
		for _, text in ipairs({ '{"emulation":{"recent_count":0}}', '{"emulation":{"recent_count":1.5}}',
			'{"emulation":{"recent_count":"3"}}', '{"emulation":{}}', '{"emulation":4}', '4' }) do
			with_defaults(text, function(Recents)
				local ok, failure = pcall(Recents.count)
				helpers.assert_eq(ok, false, text)
				helpers.assert_true(tostring(failure):find("recent_count", 1, true) ~= nil, text)
			end)
		end
		with_defaults(nil, function(Recents, _, path)
			local ok, failure = pcall(Recents.count)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "The layout defaults are unreadable: " .. path)
		end)
	end)
end

local function list_cases(helpers)
	local Recents = require(MODULE)

	helpers.it("accepts only a list of distinct layout ids", function()
		for _, case in ipairs({
			{ {} }, { { "a" } }, { { "a", "b_2" } },
			{ "a", "not a list" }, { nil, "not a list" }, { { 1 }, "other than a layout id" },
			{ { "A" }, "other than a layout id" }, { { "none" }, "other than a layout id" },
			{ { "a", "a" }, "a layout twice" }, { { "a", x = "b" }, "not a list" }, { { "a", [1.5] = "b" }, "not a list" },
			{ { "a", [0] = "b" }, "not a list" }, { { "a", [3] = "b" }, "not a list" },
		}) do
			local valid, detail = Recents.valid(case[1])
			helpers.assert_eq(valid, case[2] == nil)
			if case[2] then helpers.assert_contains(detail, case[2]) else helpers.assert_nil(detail) end
		end
	end)

	helpers.it("puts a choice first and cuts the list at its length", function()
		local stored = { "a", "b", "c" }
		helpers.assert_eq(join(Recents.after(stored, "d", 3)), "d a b")
		helpers.assert_eq(join(Recents.after(stored, "c", 3)), "c a b")
		helpers.assert_eq(join(Recents.after(stored, "d", 1)), "d")
		helpers.assert_eq(join(Recents.after(stored, "d", 5)), "d a b c")
		helpers.assert_eq(join(Recents.after(stored, "b", 5)), "b a c", "a chosen layout is listed once")
		helpers.assert_eq(join(Recents.after(stored, "none", 2)), "a b")
		helpers.assert_eq(join(stored), "a b c", "the stored list is not changed")
	end)

	helpers.it("leads the quick choices with the layout in force, then the offered recents", function()
		local function offered(id) return id ~= "gone" end
		local stored = { "a", "gone", "cur", "b", "c" }
		helpers.assert_eq(join(Recents.quick("cur", stored, offered, 3)), "cur a b")
		helpers.assert_eq(join(Recents.quick("none", stored, offered, 3)), "a cur b")
		helpers.assert_eq(join(Recents.quick("x", {}, offered, 3)), "x")
		helpers.assert_eq(join(Recents.quick("x", stored, offered, 1)), "x")
		helpers.assert_eq(join(Recents.quick("none", { "a", "a" }, offered, 3)), "a")
	end)

	helpers.it("takes the shipped length when the caller gives none", function()
		local count = Recents.count()
		local stored = {}
		for index = 1, count + 2 do stored[index] = "l" .. index end
		helpers.assert_eq(#Recents.after(stored, "new"), count)
		helpers.assert_eq(#Recents.quick("none", stored, function() return true end), count)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("recently emulated layouts (shared contract)", function()
		count_cases(helpers)
		list_cases(helpers)
	end)
end

return M
