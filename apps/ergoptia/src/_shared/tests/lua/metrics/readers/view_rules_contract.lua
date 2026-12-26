--- _shared/tests/lua/metrics/readers/view_rules_contract.lua

--- ==============================================================================
--- MODULE: Statistics View Rules Contract
--- DESCRIPTION:
--- The ranking of fired hotstrings read page by page, the application keys of
--- the manifest, the refusals of the metrics menu wiring and the private-window
--- filter.
--- ==============================================================================

local M = {}

-- Set by register().
local helpers

--- A failing call, its message and, when `here`, its position in this file.
local function fails(message, body, here)
	local ok, failure = pcall(body)
	helpers.assert_eq(ok, false, message)
	helpers.assert_true(tostring(failure):find(message, 1, true) ~= nil, tostring(failure))
	if here then helpers.assert_true(tostring(failure):find("view_rules_contract%.lua:%d+: ") ~= nil, tostring(failure)) end
end

--- A read over a scripted store: each call answers the next page.
local function reading(pages, page_rows, vault_state)
	local asked, quiet = {}, {}
	local read = require("metrics.engine.view.hotstring_usage").read({
		page = function(after, rows)
			asked[#asked + 1] = { after, rows }
			local page = pages[#asked]
			return page[1], page[2]
		end,
		cipher = {
			decrypt = function(stored, silent) quiet[#quiet + 1] = silent return stored end,
			vault_state = function() return vault_state or "unlocked" end,
		},
		page_rows = page_rows,
	})
	return read, asked, quiet
end

local function row(position, trigger) return { position = position, trigger = trigger, h_type = "g", net_saved_chars = 2 } end

local function usage_cases()
	helpers.it("(metrics-views) reads page after page from the last position until a short one", function()
		local read, asked, quiet = reading({ { { row(3, "a"), row(7, "b") }, true }, { { row(9, "a") }, true } }, 2)
		helpers.assert_eq(read.step(), true)
		helpers.assert_eq(read.step(), false)
		helpers.assert_eq(asked, { { 0, 2 }, { 7, 2 } })
		helpers.assert_eq(quiet, { true, true, true }, "a trigger that will not open is not logged one by one")
		local usage = read.usage()
		helpers.assert_eq({ usage.locked, usage.incomplete, usage.unreadable }, { false, false, 0 })
		helpers.assert_eq({ usage.rows[1].trigger, usage.rows[1].uses, usage.rows[1].saved_chars }, { "a", 2, 4 })
		helpers.assert_eq(#usage.rows, 2)
		fails("hotstring_usage.read: the range is already read", function() read.step() end)
	end)

	helpers.it("(metrics-views) says a refused page left the ranking incomplete, and stops", function()
		for _, accepted in ipairs({ false, "yes" }) do
			local read = reading({ { { row(1, "a"), row(2, "b") }, accepted } }, 2, "locked")
			helpers.assert_eq(read.step(), false)
			local usage = read.usage()
			helpers.assert_eq({ usage.locked, usage.incomplete, #usage.rows }, { true, true, 2 })
		end
	end)

	helpers.it("(metrics-views) orders the ranking by family, then by trigger", function()
		local Usage = require("metrics.engine.view.hotstring_usage")
		local Family = require("metrics.engine.privacy.hotstring_family")
		local counter = Usage.new(function(stored) return stored end)
		local groups = { "autocorrection", "magickey", "personal", "no such group" }
		for index = 200, 1, -1 do counter.add(string.format("t%03d", index), groups[index % #groups + 1], index) end
		local rows = counter.result().rows
		helpers.assert_eq(#rows, 200)
		for index = 2, #rows do
			local a, b = rows[index - 1], rows[index]
			helpers.assert_true(a.family < b.family or (a.family == b.family and a.trigger < b.trigger),
				"row " .. index)
		end
		helpers.assert_true(rows[1].family ~= rows[#rows].family, "more than one family: " .. Family.UNCLASSIFIED)
		fails("hotstring_usage.new: decrypt must be a function", function() Usage.new() end)
	end)
end

local function key_cases()
	helpers.it("(metrics-views) refuses an application key that is not text", function()
		local Keys = require("metrics.engine.view.manifest_keys")
		fails("manifest application name must be text", function() Keys.encode(5) end)
		fails("manifest application key must be text", function() Keys.decode(5) end)
	end)
end

--- A full set of menu ports.
local function ports()
	local out = {}
	for group, names in pairs(require("metrics.engine.view.menu_commands").PORTS) do
		out[group] = {}
		for _, name in ipairs(names) do out[group][name] = function() end end
	end
	return out
end

local function menu_cases()
	helpers.it("(metrics-views) names what a menu's ports lack or add, at the caller", function()
		local Commands = require("metrics.engine.view.menu_commands")
		local function refused(message, change)
			local given = ports()
			change(given)
			fails("metrics menu commands" .. message, function() Commands.build(given) end, true)
		end
		fails("metrics menu commands need the driver's ports", function() Commands.build(nil) end, true)
		refused(": unknown port group extra", function(given) given.extra = {} end)
		refused(": missing port group windows", function(given) given.windows = nil end)
		refused(": port windows.apps is not a function", function(given) given.windows.apps = 5 end)
		refused(": unknown port windows.other", function(given) given.windows.other = function() end end)
	end)
end

--- Runs with another list of built-in markers, then puts the shipped one back.
local function with_keywords(Window, keywords, body)
	local shipped = Window.KEYWORDS
	Window.KEYWORDS = keywords
	local ok, failure = pcall(body)
	Window.KEYWORDS = shipped
	if not ok then error(failure, 0) end
end

local function window_cases()
	helpers.it("(metrics-views) matches a marker as written, wherever it stands in the title", function()
		local Window = require("metrics.engine.view.private_window")
		helpers.assert_true(Window.matches("secret window", { "Secret" }))
		helpers.assert_true(Window.matches("a (x) tab", { "(x)" }), "an added marker is no pattern")
		helpers.assert_eq(Window.matches("a x tab", { "(x)" }), false)
		helpers.assert_true(Window.matches("mutated", { "mutated" }))
		helpers.assert_eq(Window.matches("any title", { "", 5 }), false)
		with_keywords(Window, { "[private]" }, function()
			helpers.assert_true(Window.matches("tab [Private]"))
			helpers.assert_eq(Window.matches("tab p"), false)
		end)
		helpers.assert_true(Window.matches("x - Incognito"), "the shipped list is back")
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
function M.register(test_helpers)
	helpers = test_helpers
	helpers.describe("statistics view rules (metrics-views)", function()
		usage_cases()
		key_cases()
		menu_cases()
		window_cases()
	end)
end

return M
