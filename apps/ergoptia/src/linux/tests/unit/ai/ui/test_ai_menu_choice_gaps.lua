--- tests/unit/ai/ui/test_ai_menu_choice_gaps.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Choice Admission
--- DESCRIPTION:
--- A clicked check or preset of the AI submenu: what reaches its settings owner,
--- which replaced ports refuse the click and which refusals are told.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")
local tr = World.tr
local must = World.must
local choice = World.choice
local with_menu = World.with_menu
local DEFAULT_CONFIG = World.DEFAULT_CONFIG

local TRIGGER = "ai.engine.settings.trigger_settings"
local CHECK = "menu.llm.instant_on_word_end"

local function preferences() return require("ai.engine.preferences") end
local function paths() return require("settings.engine.paths") end
local function trigger() return require(TRIGGER) end
local function noop() end

--- A trigger check row over a writer the test controls; it records its calls.
local function with_check(answer, body)
	with_menu({}, function(w)
		local row = must(w.build(), tr(CHECK))
		local calls = {}
		trigger().set_with_reason_notice = function(...)
			calls[#calls + 1] = { ... }
			if answer then return answer(w, ...) end
			return true
		end
		body(w, row, calls)
	end)
end

--- The temperature preset over a classified writer the test controls.
local function with_preset(answer, body)
	with_menu({}, function(w)
		local row = choice(must(w.build(), tr("menu.llm.generation.temperature")), "0.5")
		local calls = {}
		w.settings("settings").set_with_reason = function(...)
			calls[#calls + 1] = { ... }
			return answer(w, ...)
		end
		body(w, row, calls)
	end)
end

local function assert_refused(w, row, calls)
	helpers.assert_eq(row.fn(), false)
	helpers.assert_eq(#calls, 0, "the writer was not reached")
	helpers.assert_eq(w.changed, 0)
end

helpers.describe("AI menu choices (linux): what reaches the writer", function()
	helpers.it("hands a check the value, the source read and two admissions", function()
		with_check(nil, function(w, row, calls)
			helpers.assert_eq(row.fn(), true)
			local call = calls[1]
			helpers.assert_eq(call[1], "instant_on_word_end")
			helpers.assert_eq(call[2], not trigger().get("instant_on_word_end"))
			helpers.assert_eq(call[3].content, DEFAULT_CONFIG)
			helpers.assert_eq(call[4](), true)
			helpers.assert_eq(call[5](), true)
			helpers.assert_eq(w.changed, 1)
		end)
	end)

	helpers.it("hands a preset a receipt instead", function()
		with_preset(function() return true end, function(w, row, calls)
			helpers.assert_eq(row.fn(), true)
			local call = calls[1]
			helpers.assert_eq(call[1], "temperature")
			helpers.assert_eq(call[2], 0.5)
			helpers.assert_eq(call[3].content, DEFAULT_CONFIG)
			helpers.assert_true(rawequal(call[5].admit, call[4]))
			helpers.assert_eq(call[4](), true)
			helpers.assert_eq(call[6](), true)
			helpers.assert_eq(w.changed, 1)
		end)
	end)

	for name, ctx in pairs({ ["a preset"] = false, ["a check"] = true }) do
		helpers.it("commits " .. name .. " without a menu to redraw", function()
			with_menu({ ctx_without = { "on_menu_changed" } }, function(w)
				local rows = w.build()
				local row = ctx and must(rows, tr(CHECK))
					or choice(must(rows, tr("menu.llm.generation.temperature")), "0.5")
				helpers.assert_eq(row.fn(), true)
			end)
		end)
	end
end)

local BEFORE_CLICK = {
	{ "the check has no writer", function() trigger().set_with_reason_notice = nil end },
	{ "the publisher is missing", function() preferences().set_many_with_notice = nil end },
	{ "the paths module was replaced", function(w)
		local config = paths().config
		package.loaded["settings.engine.paths"] = { config = config }
		w.root = nil
	end },
	{ "the path resolver was replaced", function(w) paths().config = function() return w.path end end },
}

helpers.describe("AI menu choices (linux): refused before the write", function()
	for _, case in ipairs(BEFORE_CLICK) do
		helpers.it("when " .. case[1], function()
			with_check(nil, function(w, row, calls)
				case[2](w)
				assert_refused(w, row, calls)
			end)
		end)
	end

	local function read_as(replace)
		return function()
			local real = preferences().get_many
			preferences().get_many = function(list) return replace(real(list)) end
		end
	end

	for name, install in pairs({
		["raises"] = read_as(function() error("unreadable") end),
		["gives no values"] = read_as(function(_, s, r) return nil, s, r end),
		["gives no source"] = read_as(function(v, _, r) return v, nil, r end),
		["gives no revision"] = read_as(function(v, s) return v, s, nil end),
		["holds another value"] = read_as(function(_, s, r) return {}, s, r end),
		["is stale already"] = function() preferences().is_current_revision = function() return false end end,
		["cannot be checked"] = function() preferences().is_current_revision = function() error("gone") end end,
	}) do
		helpers.it("when the read " .. name, function()
			with_check(nil, function(w, row, calls)
				install()
				assert_refused(w, row, calls)
				helpers.assert_eq(#w.notices, 0)
			end)
		end)
	end
end)

--- Every port an admission compares, and a way to replace it.
local PORTS = {
	{ "the preferences module", function() package.loaded["ai.engine.preferences"] = {} end },
	{ "the paths module", function() package.loaded["settings.engine.paths"] = {} end },
	{ "the owner module", function() package.loaded[TRIGGER] = {} end },
	{ "the publisher", function() preferences().set_many_with_notice = noop end },
	{ "the reader", function() preferences().get_many = noop end },
	{ "the revision check", function() preferences().is_current_revision = function() return true end end },
	{ "the path resolver", function(w) paths().config = function() return w.path end end },
	{ "the writer", function() trigger().set_with_reason_notice = noop end },
}

local MOVES = {
	{ "the file location", function(w) w.root = w.path .. ".elsewhere" end },
	{ "the resolver answering", function(w) w.root = setmetatable({}, { __eq = function() return false end }) end },
}

helpers.describe("AI menu choices (linux): replaced during the write", function()
	for _, list in ipairs({ PORTS, MOVES }) do
		for _, case in ipairs(list) do
			helpers.it("does not claim the write once " .. case[1] .. " changed", function()
				local seen = {}
				with_check(function(w, _, _, _, current, owner_current)
					case[2](w)
					seen.current, seen.owner = current(), owner_current()
					return true
				end, function(w, row)
					helpers.assert_eq(row.fn(), false)
					helpers.assert_eq(seen, { current = false, owner = false })
					helpers.assert_eq(w.changed, 0)
				end)
			end)
		end
	end
end)

--- Replaces one port from inside the revision check, after the other comparisons.
local function replaced_while_checking(replace, seen)
	return function(w, row, calls)
		local real = preferences().is_current_revision
		preferences().is_current_revision = function(revision)
			replace(w)
			return real(revision)
		end
		seen(w, row, calls)
	end
end

helpers.describe("AI menu choices (linux): replaced while the revision is checked", function()
	for _, case in ipairs(PORTS) do
		helpers.it("refuses when " .. case[1] .. " changed", function()
			with_check(nil, replaced_while_checking(case[2], assert_refused))
		end)
	end
end)

--- Clicks the check over a writer that refuses with `answer`.
local function refusing(answer, body)
	with_check(function(w) return answer(w) end, function(w, row, calls)
		local result = row.fn()
		helpers.assert_eq(result, false)
		helpers.assert_eq(#calls, 1)
		helpers.assert_eq(w.changed, 0)
		body(w)
	end)
end

helpers.describe("AI menu choices (linux): a refused write", function()
	for reason, key in pairs({
		unconfirmed = "dialog.personal_info.save_failed_title",
		persistence = "dialog.personal_info.save_failed_title",
		invalid = "menu.llm.word_limits_incompatible",
	}) do
		helpers.it("tells the user about a " .. reason .. " refusal", function()
			refusing(function() return false, reason end, function(w)
				helpers.assert_eq(#w.notices, 1)
				helpers.assert_eq(w.notices[1].message, tr(key))
				helpers.assert_eq(w.notices[1].level, "error")
			end)
		end)
	end

	for name, answer in pairs({
		["stale"] = function() return false, "stale" end,
		["already told"] = function() return false, "persistence", true end,
	}) do
		helpers.it("stays silent when " .. name, function()
			refusing(answer, function(w) helpers.assert_eq(#w.notices, 0) end)
		end)
	end

	helpers.it("stays silent when the preset writer already told the user", function()
		with_preset(function(_, _, _, _, _, receipt) receipt.acknowledge(); return false, "persistence" end,
			function(w, row)
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(#w.notices, 0)
			end)
	end)

	helpers.it("stays silent when the file changed during the refused write", function()
		refusing(function(w)
			World.write_file(w.path, DEFAULT_CONFIG .. "# edited\n")
			return false, "persistence"
		end, function(w) helpers.assert_eq(#w.notices, 0) end)
	end)
end)

--- Installs a reader that answers `answer` once the writer has refused.
local function refused_then_read(answer, body)
	local refused = false
	with_check(function() refused = true; return false, "persistence" end, function(w, row)
		local real = preferences().get_many
		preferences().get_many = function(list)
			local values, source, revision = real(list)
			if refused then return answer(w, values, source) end
			return values, source, revision
		end
		helpers.assert_eq(row.fn(), false)
		helpers.assert_true(refused, "the writer ran")
		body(w)
	end)
end

helpers.describe("AI menu choices (linux): the reread after a refusal", function()
	for name, answer in pairs({
		["raises"] = function() error("gone") end,
		["has no source"] = function() return {}, nil end,
		["has another status"] = function(_, _, s) return {}, { status = "other", content = s.content } end,
		["finds the owner replaced"] = function(_, v, s)
			package.loaded[TRIGGER] = {}
			return v, s
		end,
	}) do
		helpers.it("says nothing when it " .. name, function()
			refused_then_read(answer, function(w) helpers.assert_eq(#w.notices, 0) end)
		end)
	end

	helpers.it("says nothing when the notifier is replaced while the message is translated", function()
		for _, replace in ipairs({
			function() package.loaded["platform.system.notifier"] = { send = noop } end,
			function() require("platform.system.notifier").send = noop end,
			function() package.loaded[TRIGGER] = {} end,
		}) do
			with_check(function() return false, "persistence" end, function(w, row)
				local translate = i18n_safe
				_G.i18n_safe = function(key)
					if key == "dialog.personal_info.save_failed_title" then replace() end
					return translate(key)
				end
				local ok, result = pcall(row.fn)
				_G.i18n_safe = translate
				helpers.assert_true(ok, tostring(result))
				helpers.assert_eq(result, false)
				helpers.assert_eq(#w.notices, 0)
			end)
		end
	end)
end)
