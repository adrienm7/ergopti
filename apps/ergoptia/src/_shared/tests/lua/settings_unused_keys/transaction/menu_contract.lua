--- _shared/tests/lua/settings_unused_keys/transaction/menu_contract.lua

--- ==============================================================================
--- MODULE: Unused Keys Transaction: Menu Action
--- DESCRIPTION:
--- What the menu action asks, shows and answers for each outcome.
--- ==============================================================================

local Fixture = require("tests.lua.settings_unused_keys.transaction.fixture")
local Writer = require("core.text.engine.toml_codec.writer")
local PATH = Fixture.PATH
local BACKUP = Fixture.BACKUP
local SOURCE = Fixture.SOURCE
local CLEANED = Fixture.CLEANED
local load_engine = Fixture.load_engine
local new_disk = Fixture.new_disk
local raised_here = Fixture.raised_here

local helpers

local TEXTS = { title = "Title", failed = "Failed: {1}", none = "None in {1}", done = "{1} cut, copy {2}",
	confirm = "{1} in {2}:\n{3}", more = "+{1}", ["reason.write"] = "write", ["reason.backup"] = "backup",
	["reason.unreadable"] = "unreadable" }
local CHECKING = "start config_unused_keys: Checking '" .. PATH .. "' for unused keys…"

--- Runs the action over a disk, recording what the driver shows.
local function run(source, answer, changes)
	local engine, lines = load_engine("recording")
	local disk, shown = new_disk(source), {}
	local options = {
		collect = function(_, mark) mark("a", "y") end,
		get_text = function(key) return assert(TEXTS[key:match("^dialog%.unused_keys%.(.+)$")], key) end,
		confirm = function(title, text) shown[#shown + 1] = { "confirm", title, text }; return answer end,
		inform = function(title, text) shown[#shown + 1] = { "inform", title, text } end,
		fail = function(title, text) shown[#shown + 1] = { "fail", title, text } end,
	}
	for name, value in pairs(disk.seams) do options[name] = value end
	for name, value in pairs(changes or {}) do options[name] = value end
	return engine.run(options), shown, lines, disk
end
local ASKED = { "confirm", "Title", "1 in " .. PATH .. ":\n[a] x = 1" }

--- Required ports, reports and declined removals.
local function menu_report_cases()
	helpers.it("needs each of the driver's dialogs and readers", function()
		local engine = load_engine("recording")
		local complete = {}
		for _, name in ipairs({ "collect", "get_text", "confirm", "inform", "fail" }) do complete[name] = function() end end
		for name in pairs(complete) do
			local options = {}
			for other, value in pairs(complete) do if other ~= name then options[other] = value end end
			helpers.assert_eq(raised_here(helpers, "menu_contract", function() local done = engine.run(options); return done end),
				"config_unused_keys.run needs a '" .. name .. "' function")
		end
	end)

	helpers.it("reports a clean file", function()
		local done, shown, lines = run(CLEANED, true)
		helpers.assert_eq({ done, shown }, { true, { { "inform", "Title", "None in " .. PATH } } })
		helpers.assert_eq(lines, { CHECKING, "success config_unused_keys: No unused keys in '" .. PATH .. "'." })
	end)

	helpers.it("reports a file it could not check", function()
		local failed = { { "fail", "Title", "Failed: unreadable" } }
		local done, shown, lines = run("[a\n", true)
		helpers.assert_eq({ done, shown }, { false, failed })
		helpers.assert_eq(lines, { CHECKING, "error config_unused_keys: Unused-key check of '" .. PATH
			.. "' aborted: the file is malformed." })
		done, shown, lines = run(SOURCE, true, { collect = function() error("reader down", 0) end })
		helpers.assert_eq({ done, shown }, { false, failed })
		helpers.assert_contains(lines[2], "Unused-key check of '" .. PATH .. "' aborted: reader down")
	end)

	helpers.it("removes nothing without a plain yes", function()
		local found = "Found 1 unused key(s) in '" .. PATH .. "'"
		for _, case in ipairs({
			{ false, true, "success config_unused_keys: " .. found .. "; removal declined." },
			{ "yes", true, "success config_unused_keys: " .. found .. "; removal declined." },
			{ nil, false, "error config_unused_keys: " .. found
				.. ", but the confirmation could not be shown; nothing was removed." },
		}) do
			local done, shown, lines, disk = run(SOURCE, case[1])
			helpers.assert_eq({ done, shown }, { case[2], { ASKED } })
			helpers.assert_eq(lines, { CHECKING, case[3] })
			helpers.assert_eq(disk.files, { [PATH] = SOURCE })
		end
	end)
end

--- Confirmed removals.
local function menu_removal_cases()
	helpers.it("removes on a yes, then tells the driver and the user", function()
		local adopted = {}
		local done, shown, lines, disk = run(SOURCE, true, { on_removed = function(...) adopted[#adopted + 1] = { ... } end })
		helpers.assert_eq({ done, shown }, { true, { ASKED, { "inform", "Title", "1 cut, copy " .. BACKUP } } })
		helpers.assert_eq(adopted, { { { status = "removed", backup = BACKUP, removed = 1, previous = SOURCE, content = CLEANED } } })
		helpers.assert_eq(disk.files, { [PATH] = CLEANED, [BACKUP] = SOURCE })
		helpers.assert_eq({ #lines, lines[2] }, { 4, "success config_unused_keys: Found 1 unused key(s) in '" .. PATH
			.. "'; removal confirmed." })
		helpers.assert_eq(run(SOURCE, true, { on_removed = "not callable" }), true)
	end)

	helpers.it("names why a confirmed removal changed nothing", function()
		for reason, changes in pairs({
			write = { publish = function() return false, "disk full" end },
			backup = { create_backup = function() return false, "disk full" end },
		}) do
			local done, shown, _, disk = run(SOURCE, true, changes)
			helpers.assert_eq({ done, shown }, { false, { ASKED, { "fail", "Title", "Failed: " .. reason } } })
			helpers.assert_eq(disk.files[PATH], SOURCE)
		end
		local reads = 0
		local done, shown = run(SOURCE, true, { read = function()
			reads = reads + 1
			if reads == 1 then return SOURCE, "ok" end
			return nil, "error"
		end })
		helpers.assert_eq({ done, shown }, { false, { ASKED, { "fail", "Title", "Failed: unreadable" } } })
	end)

	helpers.it("hands its file adapter to the removal", function()
		local adapter, seen = { name = "adapter" }, {}
		local original = Writer.publish_if_unchanged
		local files = { [PATH] = SOURCE }
		Writer.publish_if_unchanged = function(path, content, file_adapter)
			seen[#seen + 1] = file_adapter
			files[path] = content
			return true
		end
		local ok, done = pcall(run, nil, true, { file_adapter = adapter, create_backup = false, publish = false,
			read = function(path) return files[path], "ok" end })
		Writer.publish_if_unchanged = original
		helpers.assert_eq({ ok, done }, { true, true })
		helpers.assert_eq(#seen, 2)
		for _, used in ipairs(seen) do helpers.assert_true(rawequal(used, adapter)) end
	end)
end


--- The menu action.
local function menu_cases()
	helpers.describe("unused keys transaction: menu action", function()
		menu_report_cases()
		menu_removal_cases()
	end)
end

--- Registers the vectors in a driver suite.
--- @param driver table Driver test API.
return function(driver)
	helpers = driver
	menu_cases()
end
