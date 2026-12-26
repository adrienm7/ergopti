--- tests/unit/ai/ui/test_ai_menu_numeric_gaps.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Typed Values Admission
--- DESCRIPTION:
--- The free numeric entry of the AI submenu: which broken ports and reads keep
--- the prompt closed, and which changes under an open prompt refuse its answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")
local tr = World.tr
local must = World.must
local with_menu = World.with_menu
local DEFAULT_CONFIG = World.DEFAULT_CONFIG

local PATH = "llm.generation.temperature"

local function preferences() return require("ai.engine.preferences") end
local function paths() return require("settings.engine.paths") end

local function custom_row(w)
	local row = must(w.build(), tr("menu.llm.generation.temperature"))
	return row.menu[#row.menu]
end

--- Opens the temperature prompt and returns its save callback.
local function open_prompt(w)
	custom_row(w).fn()
	helpers.assert_eq(#w.numeric, 1, "the prompt opened")
	return w.numeric[1].spec.on_save
end

--- Replaces the temperature owner's writer, which the next prompt captures.
local function spy_writer(w, answer)
	local settings = w.settings("settings")
	local calls = {}
	settings.set_with_reason = function(...)
		calls[#calls + 1] = { ... }
		if answer then return answer(...) end
		return true
	end
	return calls, settings
end

local function assert_no_prompt(w, row)
	helpers.assert_eq(row.fn(), false)
	helpers.assert_eq(#w.numeric, 0, "no prompt was opened")
end

local MISSING_PORTS = {
	{ "owner writer", function(w) w.settings("settings").set = nil end },
	{ "preference reader", function() preferences().get_many = nil end },
	{ "preference generation", function() preferences().generation = nil end },
	{ "revision check", function() preferences().is_current_revision = nil end },
	{ "publisher", function() preferences().set_many = nil end },
}

helpers.describe("AI typed values (linux): the prompt stays closed", function()
	for _, case in ipairs(MISSING_PORTS) do
		helpers.it("without the " .. case[1], function()
			with_menu({}, function(w)
				local row = custom_row(w)
				case[2](w)
				assert_no_prompt(w, row)
			end)
		end)
	end
end)

--- A read of the value as the preferences owner answers it, with one field replaced.
local function answering(replace)
	return function()
		local real = preferences().get_many
		preferences().get_many = function(list)
			local values, source, revision = real(list)
			return replace(values, source, revision)
		end
	end
end

local BAD_READS = {
	{ "a read that raises", answering(function() error("unreadable") end) },
	{ "values that are no table", answering(function(_, s, r) return "values", s, r end) },
	{ "a value that is no number", answering(function(_, s, r) return { [PATH] = "1" }, s, r end) },
	{ "no source", answering(function(v, _, r) return v, nil, r end) },
	{ "no revision", answering(function(v, s) return v, s, "1" end) },
	{ "a negative revision", answering(function(v, s) return v, s, -1 end) },
	{ "a fractional revision", answering(function(v, s) return v, s, 1.5 end) },
}

helpers.describe("AI typed values (linux): an unusable read", function()
	for _, case in ipairs(BAD_READS) do
		helpers.it("opens nothing on " .. case[1], function()
			with_menu({}, function(w)
				local row = custom_row(w)
				preferences().is_current_revision = function() return true end
				case[2](w)
				assert_no_prompt(w, row)
				helpers.assert_eq(#w.notices, 0)
			end)
		end)
	end

	helpers.it("accepts the very first revision", function()
		with_menu({}, function(w)
			local row = custom_row(w)
			preferences().is_current_revision = function() return true end
			answering(function(v, s) return v, s, 0 end)(w)
			row.fn()
			helpers.assert_eq(#w.numeric, 1)
		end)
	end)

	helpers.it("says the save failed when the read is already stale", function()
		with_menu({}, function(w)
			local row = custom_row(w)
			preferences().is_current_revision = function() return false end
			assert_no_prompt(w, row)
			helpers.assert_eq(#w.notices, 1)
			helpers.assert_eq(w.notices[1].message, tr("dialog.personal_info.save_failed_title"))
		end)
	end)

	helpers.it("opens nothing when the configuration file is unnamed", function()
		with_menu({}, function(w)
			local row = custom_row(w)
			paths().config = function() return nil end
			preferences().is_current_revision = function() return true end
			assert_no_prompt(w, row)
			helpers.assert_eq(#w.notices, 0)
		end)
	end)
end)

local function noop() end

local MOVED = {
	{ "the owner module", function() package.loaded["ai.engine.settings.settings"] = {} end },
	{ "the owner writer", function(w) w.settings("settings").set = noop end },
	{ "the classified writer", function(w) w.settings("settings").set_with_reason = noop end },
	{ "the retained writer", function(w) w.settings("settings").set_with_source_notice = noop end },
	{ "the preferences module", function() package.loaded["ai.engine.preferences"] = {} end },
	{ "the reader", function() preferences().get_many = noop end },
	{ "the generation", function() preferences().generation = noop end },
	{ "the revision check", function() preferences().is_current_revision = function() return true end end },
	{ "the publisher", function() preferences().set_many = noop end },
	{ "the paths module", function() package.loaded["settings.engine.paths"] = {} end },
	{ "the paths resolver", function(w) paths().config = function() return w.path end end },
	{ "the file location", function(w) w.root = w.path .. ".elsewhere" end },
}

helpers.describe("AI typed values (linux): an owner replaced under the prompt", function()
	for _, case in ipairs(MOVED) do
		helpers.it("refuses the answer after " .. case[1] .. " changed", function()
			with_menu({}, function(w)
				local calls = spy_writer(w)
				local save = open_prompt(w)
				case[2](w)
				helpers.assert_eq(save(0.5), false)
				helpers.assert_eq(#calls, 0)
				helpers.assert_eq(w.changed, 0)
			end)
		end)
	end

	helpers.it("refuses when the resolver starts raising", function()
		with_menu({}, function(w)
			local broken = false
			local calls = spy_writer(w)
			local resolve = paths().config
			paths().config = function(file)
				if broken then error("no home") end
				return resolve(file)
			end
			local save = open_prompt(w)
			broken = true
			helpers.assert_eq(save(0.5), false)
			helpers.assert_eq(#calls, 0)
		end)
	end)
end)

--- Opens a prompt whose generation port can be changed afterwards.
local function with_generation(body)
	with_menu({}, function(w)
		local calls = spy_writer(w)
		local row = custom_row(w)
		local real, during = preferences().generation, nil
		preferences().generation = function()
			if during then return during(real) end
			return real()
		end
		row.fn()
		body(w, w.numeric[1].spec.on_save, calls, function(change) during = change end)
	end)
end

helpers.describe("AI typed values (linux): the preferences generation", function()
	for name, change in pairs({
		["moved"] = function(real) return real() + 1 end,
		["raises"] = function() error("gone") end,
	}) do
		helpers.it("refuses once it " .. name, function()
			with_generation(function(w, save, calls, set)
				set(change)
				helpers.assert_eq(save(0.5), false)
				helpers.assert_eq(#calls, 0)
				helpers.assert_eq(#w.notices, 1)
			end)
		end)
	end

	helpers.it("refuses when the source goes stale while it is read", function()
		with_generation(function(_, save, calls, set)
			set(function(real)
				local value = real()
				preferences().set_many = noop
				return value
			end)
			helpers.assert_eq(save(0.5), false)
			helpers.assert_eq(#calls, 0)
		end)
	end)
end)

--- A page that stays current for its first `count` questions.
local function page(count)
	local asked = 0
	return function()
		asked = asked + 1
		return asked <= count
	end
end

helpers.describe("AI typed values (linux): the page that asked", function()
	for count = 0, 4 do
		helpers.it("reports a stale answer only to a page still current after " .. count .. " checks", function()
			with_menu({}, function(w)
				local save = open_prompt(w)
				helpers.assert_eq(w.settings("settings").set("min_words", 2), true)
				helpers.assert_eq(save(0.5, page(count)), false)
				helpers.assert_eq(#w.notices, count >= 4 and 1 or 0)
			end)
		end)
	end

end)

--- Opens the prompt over a writer whose answer the test chooses.
local function with_writer(options, answer, body)
	with_menu(options, function(w)
		local calls, settings = spy_writer(w, answer and function(...) return answer(w, ...) end)
		body(w, open_prompt(w), calls, settings)
	end)
end

helpers.describe("AI typed values (linux): what the writer answers", function()
	helpers.it("hands the writer the value, the source read and a receipt for the page", function()
		with_writer({}, nil, function(w, save, calls)
			local admit = function() return true end
			helpers.assert_eq(save(0.5, admit), true)
			local call = calls[1]
			helpers.assert_eq(call[1], "temperature")
			helpers.assert_eq(call[2], 0.5)
			helpers.assert_eq(call[3].content, DEFAULT_CONFIG)
			helpers.assert_eq(call[4](), true)
			helpers.assert_true(rawequal(call[5].admit, admit))
			helpers.assert_eq(call[6](), true)
			helpers.assert_eq(w.changed, 1)
		end)
	end)

	helpers.it("saves without a menu to redraw", function()
		with_writer({ ctx_without = { "on_menu_changed" } }, nil, function(_, save)
			helpers.assert_eq(save(0.5), true)
		end)
	end)

	helpers.it("redraws nothing when the writer raises", function()
		with_writer({}, function() error("disk") end, function(w, save)
			helpers.assert_eq(save(0.5), false)
			helpers.assert_eq(w.changed, 0)
			helpers.assert_eq(#w.notices, 0)
		end)
	end)

	helpers.it("adds no second notice when the writer already told the user", function()
		with_writer({}, function(_, _, _, _, _, receipt)
			receipt.acknowledge()
			return false
		end, function(w, save)
			helpers.assert_eq(save(0.5), false)
			helpers.assert_eq(#w.notices, 0)
		end)
	end)

end)

helpers.describe("AI typed values (linux): a refused answer", function()
	helpers.it("tells once when the writer refused without a word", function()
		with_writer({}, function() return false end, function(w, save)
			helpers.assert_eq(save(0.5), false)
			helpers.assert_eq(#w.notices, 1)
			helpers.assert_eq(w.notices[1].message, tr("dialog.personal_info.save_failed_title"))
			helpers.assert_eq(w.notices[1].level, "error")
		end)
	end)

	helpers.it("reports the word limits for an in-range value the writer calls invalid", function()
		with_writer({}, function() return false, "invalid" end, function(w, save)
			helpers.assert_eq(save(0.5), false)
			helpers.assert_eq(w.notices[1].message, tr("menu.llm.word_limits_incompatible"))
		end)
	end)

	helpers.it("stays silent when the file moved on since the prompt opened", function()
		with_writer({}, function(w)
			World.write_file(w.path, DEFAULT_CONFIG .. "# edited\n")
			return false
		end, function(w, save)
			helpers.assert_eq(save(0.5), false)
			helpers.assert_eq(#w.notices, 0)
		end)
	end)

	for name, answer in pairs({
		["cannot be read again"] = function() error("gone") end,
		["reads as no source"] = function() return {}, nil end,
		["reads under another status"] = function(source) return {}, { status = "other", content = source.content } end,
	}) do
		helpers.it("stays silent when the refused file " .. name, function()
			with_menu({}, function(w)
				local reread = false
				local calls = spy_writer(w, function() reread = true; return false end)
				local row = custom_row(w)
				local real = preferences().get_many
				preferences().get_many = function(list)
					local values, source, revision = real(list)
					if reread then return answer(source) end
					return values, source, revision
				end
				row.fn()
				helpers.assert_eq(w.numeric[1].spec.on_save(0.5), false)
				helpers.assert_eq(#calls, 1)
				helpers.assert_eq(#w.notices, 0)
			end)
		end)
	end

	helpers.it("does not redraw when the owner was replaced by the write itself", function()
		with_writer({}, function()
			package.loaded["ai.engine.settings.settings"] = {}
			return true
		end, function(w, save)
			helpers.assert_eq(save(0.5), false)
			helpers.assert_eq(w.changed, 0)
		end)
	end)

	helpers.it("does not redraw when the page left during the write", function()
		local live = true
		with_writer({}, function() live = false; return true end, function(w, save)
			helpers.assert_eq(save(0.5, function() return live end), false)
			helpers.assert_eq(w.changed, 0)
		end)
	end)
end)
