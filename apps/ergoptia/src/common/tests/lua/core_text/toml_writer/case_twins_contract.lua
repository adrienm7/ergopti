--- common/tests/lua/core_text/toml_writer/case_twins_contract.lua

--- ==============================================================================
--- MODULE: TOML Writer Case-Twin Notice Contract
--- DESCRIPTION:
--- What the user reads when two spellings of one key refuse a save, how often, and
--- which caller then stays silent.
---
--- FEATURES & RATIONALE:
--- 1. The notice is timed: a save and its preflight refuse the same row within one
---    gesture. The clock is a value here, so both sides of the five second bound
---    are checked.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local pack, answer, raiser, TARGET = Fixture.pack, Fixture.answer, Fixture.raiser, Fixture.TARGET
local BEFORE = "[menu]\nsize = 1\n"
local ROW = { section = "menu", key = "size", value = 2 }
local TEXT = { ["dialog.config_save.case_twin"] = "{1} has a twin: {2}!", ["menu.global.clean_unused_keys"] = "Clean" }





-- ===================================
-- ===================================
-- ======= 1/ Case-Twin Notice =======
-- ===================================
-- ===================================

--- Runs body with a refuse(setting key, on_notice) that meets a case twin.
local function with_twins(helpers, options, body)
	local eq = helpers.assert_eq
	Fixture.with_writer({ text = options.text or TEXT }, function(writer, env)
		local shown = {}
		if options.reporter ~= false then
			writer.set_case_twin_reporter(options.reporter or function(...) shown[#shown + 1] = pack(...) end, options.when_over)
		end
		local function refuse(key, on_notice)
			local quoted = '"' .. key .. '"'
			local adapter = { read_with_status = function()
				return "[menu]\n" .. quoted .. " = 1\n" .. quoted:upper() .. " = 2\n", "ok"
			end }
			eq({ writer.prepare_batch(TARGET, { { section = "menu", key = key, value = 3 } }, adapter, nil, nil, on_notice) },
				{ false, "ambiguous batch key identity" })
		end
		body(writer, env, refuse, shown)
	end)
end

local function literal_name(helpers)
	local eq = helpers.assert_eq
	for index, case in ipairs({
		{ "{1} has a twin: {2}!", "menu.A%1B has a twin: Clean!" },
		{ "Use {2} for {1}.", "Use Clean for menu.A%1B." },
		{ "{2} {1}", "Clean menu.A%1B" },
		{ "Only {1}", "Only menu.A%1B" },
		{ "{1}", "menu.A%1B" },
	}) do
		with_twins(helpers, { text = { ["dialog.config_save.case_twin"] = case[1], ["menu.global.clean_unused_keys"] = "Clean" } },
			function(writer, env, refuse, shown)
				refuse("a%1b")
				eq(shown, { { count = 2, case[2], nil } }, "template " .. index)
				eq(env.take_levels(), "")
				eq(pack(writer.take_case_twin_notice()), { count = 1, "menu.A%1B" })
				eq(pack(writer.take_case_twin_notice()), { count = 1, nil }, "a notice is taken once")
			end)
	end
	-- A TOML key may spell a placeholder: it is part of the name, not of the text.
	with_twins(helpers, {}, function(_, _, refuse, shown)
		refuse("a{2}b"); refuse("a{1}b")
		eq({ shown[1][1], shown[2][1] }, { "menu.A{2}B has a twin: Clean!", "menu.A{1}B has a twin: Clean!" })
	end)
	with_twins(helpers, { text = { ["dialog.config_save.case_twin"] = "A twin exists" } }, function(writer, env, refuse, shown)
		refuse("key")
		eq(shown, {}, "a notice that cannot name the setting is not shown"); eq(env.take_levels(), "error")
		helpers.assert_contains(env.last_text, "menu.KEY")
		helpers.assert_nil(writer.take_case_twin_notice())
		local acknowledged = 0
		eq((writer.prepare_batch("/twin.toml", { { section = "menu", key = "key", value = 3 } },
			{ read_with_status = function() return "[menu]\nkey = 1\nKEY = 2\n", "ok" end }, nil, nil,
			function() acknowledged = acknowledged + 1 end)), false)
		eq(acknowledged, 0, "a notice nobody saw is not acknowledged")
	end)
end

local function one_per_gesture(helpers)
	local eq = helpers.assert_eq
	with_twins(helpers, {}, function(writer, env, refuse, shown)
		local function at(clock, key) env.clock = clock; refuse(key) end
		at(100, "key"); at(100, "key"); eq(#shown, 1, "the preflight and the save show one notice")
		at(104, "key"); eq(#shown, 1, "four seconds later it is the same gesture")
		env.clock = 108
		eq(writer.take_case_twin_notice(), "menu.KEY", "the suppressed refusal still counts as named")
		at(105, "key"); eq(#shown, 2, "the gap runs from the notice, not from the repeat")
		at(106, "other"); eq(#shown, 3, "another setting has its own notice")
		at(105, "other"); eq(#shown, 4, "a clock set back does not hide a notice")
		for _, case in ipairs({ { 0, "menu.OTHER" }, { 4, "menu.OTHER" }, { 5, nil }, { -1, nil } }) do
			at(200, "other"); env.clock = 200 + case[1]
			eq(writer.take_case_twin_notice(), case[2], "taken after " .. case[1] .. " s")
			helpers.assert_nil(writer.take_case_twin_notice(), "a stale notice is dropped too")
		end
	end)
end

local function one_callback(helpers)
	local eq = helpers.assert_eq
	local over = {}
	with_twins(helpers, { when_over = function(callback) over[#over + 1] = callback end }, function(writer, _, refuse, shown)
		refuse("key"); eq(writer.take_case_twin_notice(), "menu.KEY", "the caller that was refused still answers for it")
		refuse("key"); eq(#shown, 1); over[#over]()
		helpers.assert_nil(writer.take_case_twin_notice(), "a later change that failed within the gap is told by itself")
		refuse("key"); local first = over[#over]
		refuse("other"); first()
		eq(writer.take_case_twin_notice(), "menu.OTHER", "the end of an earlier callback leaves a newer notice")
	end)
	with_twins(helpers, { when_over = raiser("no loop") }, function(writer, env, refuse)
		refuse("key")
		eq(env.take_levels(), "error"); helpers.assert_contains(env.last_text, "no loop")
		eq(writer.take_case_twin_notice(), "menu.KEY", "without a turn of the loop the gap alone ends it")
		helpers.assert_contains(helpers.assert_throws(function() writer.set_case_twin_reporter(function() end, 1) end),
			"a case-twin turn must be a function")
	end)
end

local function forgotten_notice(helpers)
	local eq = helpers.assert_eq
	with_twins(helpers, {}, function(writer, _, refuse)
		local function prepare(on_notice, row)
			return writer.prepare_batch(TARGET, { row or ROW }, { read_with_status = answer(BEFORE, "ok") }, nil, nil, on_notice)
		end
		refuse("key"); eq((prepare(nil)), true)
		helpers.assert_nil(writer.take_case_twin_notice(), "the latest ordinary batch had no twin")
		refuse("key"); eq((prepare(function() end)), true)
		eq(writer.take_case_twin_notice(), "menu.KEY", "a page's own batch leaves the historical notice")
	end)
	with_twins(helpers, {}, function(writer, _, refuse, shown)
		refuse("key")
		local prepared = writer.prepare_batch(TARGET, { { section = "menu", key = "", value = 1 } }, { read_with_status = answer(BEFORE, "ok") })
		eq(prepared, false); eq(#shown, 1, "a refusal without a twin shows none")
		helpers.assert_nil(writer.take_case_twin_notice())
	end)
end

local function failed_notice(helpers)
	local eq = helpers.assert_eq
	for index, case in ipairs({
		{ reporter = false, levels = "" },
		{ reporter = raiser("notification centre gone"), levels = "error", detail = "notification centre gone" },
		{ reporter = answer(false), levels = "error", detail = "false" },
	}) do
		with_twins(helpers, case, function(writer, env, refuse)
			local acknowledged = 0
			refuse("key"); refuse("key", function() acknowledged = acknowledged + 1 end)
			eq(acknowledged, 0, "an unshown notice is not acknowledged, case " .. index)
			helpers.assert_nil(writer.take_case_twin_notice(), "case " .. index)
			eq(env.take_levels(), case.levels == "" and "" or "error error")
			if case.detail then helpers.assert_contains(env.last_text, case.detail) end
		end)
	end
	with_twins(helpers, { reporter = answer(nil) }, function(writer, _, refuse)
		refuse("key"); eq(writer.take_case_twin_notice(), "menu.KEY", "a reporter need not answer")
	end)
	Fixture.with_writer({}, function(writer)
		for _, reporter in ipairs({ false, "text" }) do
			helpers.assert_contains(helpers.assert_throws(function() writer.set_case_twin_reporter(reporter) end),
				"a case-twin reporter must be a function")
		end
	end)
end

local function asking_page(helpers)
	local eq = helpers.assert_eq
	with_twins(helpers, {}, function(writer, env, refuse, shown)
		local acknowledged = 0
		local function acknowledge() acknowledged = acknowledged + 1 end
		refuse("key", acknowledge); refuse("key", acknowledge)
		eq(#shown, 2, "a page is answered each time"); eq(acknowledged, 2)
		helpers.assert_nil(writer.take_case_twin_notice(), "a page's notice is not the historical one")
		refuse("key"); eq(#shown, 3, "nor does it silence the ordinary notice")
		refuse("key", raiser("page closed")); eq(env.take_levels(), "error", "a failed acknowledgement is only logged")
		refuse("key", {}); eq(#shown, 5, "a page may omit both callbacks")

		local admitted = function() return true end
		refuse("key", { admit = admitted, acknowledge = acknowledge })
		eq(shown[6], { count = 2, "menu.KEY has a twin: Clean!", admitted }, "the reporter receives the page's admission")
		eq(acknowledged, 3)
		local answers = { true, false }
		for index, admit in ipairs({ function() return false end, function() return 1 end, raiser("gone"), "yes",
			setmetatable({}, { __call = function() return true end }),
			function() return table.remove(answers, 1) end }) do
			refuse("key", { admit = admit, acknowledge = acknowledge })
			eq(#shown, 6, "a closed page is not answered, case " .. index); eq(acknowledged, 3)
		end
		eq(answers, {}, "the page is asked again just before the notice")
		eq(env.take_levels(), "")
	end)
end

function M.register(helpers)
	local it = helpers.it
	helpers.describe("toml writer refusals: case-twin notice", function()
		it("writer refusals notice names the refused setting literally", function() literal_name(helpers) end)
		it("writer refusals notice appears once per gesture", function() one_per_gesture(helpers) end)
		it("writer refusals notice covers its own callback only", function() one_callback(helpers) end)
		it("writer refusals notice is forgotten by the next batch", function() forgotten_notice(helpers) end)
		it("writer refusals notice failures leave the generic message to the caller", function() failed_notice(helpers) end)
		it("writer refusals notice follows the page that asked", function() asking_page(helpers) end)
	end)
end

return M
