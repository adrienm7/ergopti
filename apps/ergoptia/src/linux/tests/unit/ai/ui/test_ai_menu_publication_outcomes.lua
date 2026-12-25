--- tests/unit/ai/ui/test_ai_menu_publication_outcomes.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Publication Outcomes
--- DESCRIPTION:
--- What a click of the AI submenu may still publish or tell once its sources
--- stopped agreeing: privacy rows, typed values and unconfirmed writes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")
local tr = World.tr
local must = World.must
local choice = World.choice
local with_menu = World.with_menu
local DEFAULT_CONFIG = World.DEFAULT_CONFIG

local URL = "menu.llm.disable_url_bars"
local TEMPERATURE = "menu.llm.generation.temperature"

local function preferences() return require("ai.engine.preferences") end
local function paths() return require("settings.engine.paths") end

--- A callable that is no function: a port replaced by one must not be trusted.
local function callable(real)
	return setmetatable({}, { __call = function(_, ...) return real(...) end })
end

local function url_row(w) return must(w.build(), tr(URL)) end

--- Answers reads of exactly `count` paths through `replace`.
local function answer_reads(count, replace)
	local real = preferences().get_many
	preferences().get_many = function(list)
		local values, source, revision = real(list)
		if #list ~= count then return values, source, revision end
		return replace(values, source, revision)
	end
end

local function assert_click_refused(w, row)
	helpers.assert_eq(row.fn(), false)
	helpers.assert_eq(w.text(), DEFAULT_CONFIG)
	helpers.assert_eq(w.changed, 0)
	helpers.assert_eq(#w.notices, 0)
end

helpers.describe("AI privacy clicks (linux): a source that no longer agrees", function()
	for _, field in ipairs({ "status", "content" }) do
		helpers.it("refuses a row read with another " .. field .. " than it was drawn from", function()
			with_menu({}, function(w)
				local row = url_row(w)
				answer_reads(3, function(values, source, revision)
					local other = { status = source.status, content = source.content }
					other[field] = "other"
					return values, other, revision
				end)
				assert_click_refused(w, row)
			end)
		end)

		helpers.it("refuses a write whose own read has another " .. field, function()
			with_menu({}, function(w)
				answer_reads(1, function(values, source, revision)
					local other = { status = source.status, content = source.content }
					other[field] = "other"
					return values, other, revision
				end)
				assert_click_refused(w, url_row(w))
			end)
		end)
	end

	helpers.it("refuses a row whose source vanished, without failing", function()
		with_menu({}, function(w)
			local row = url_row(w)
			answer_reads(3, function(values, _, revision) return values, nil, revision end)
			assert_click_refused(w, row)
		end)
	end)

	helpers.it("never reaches the writer for an intent the policy refuses", function()
		with_menu({}, function(w)
			local row = url_row(w)
			local calls = 0
			w.settings("trigger_settings").set_with_reason_notice = function()
				calls = calls + 1
				return false, "invalid"
			end
			w.revision = w.revision + 1
			assert_click_refused(w, row)
			helpers.assert_eq(calls, 0)
		end)
	end)

	helpers.it("greys a row whose admission cannot be read", function()
		local function unreadable() answer_reads(3, function(_, source, revision) return nil, source, revision end) end
		with_menu({ before = unreadable }, function(w)
			helpers.assert_eq(url_row(w).disabled, true)
		end)
	end)
end)

helpers.describe("AI menu writes (linux): a port that is no function", function()
	for name, field in pairs({ reader = "get_many", ["revision check"] = "is_current_revision" }) do
		helpers.it("refuses a check over a callable " .. name, function()
			with_menu({}, function(w)
				local row = must(w.build(), tr("menu.llm.instant_on_word_end"))
				preferences()[field] = callable(preferences()[field])
				assert_click_refused(w, row)
			end)
		end)
	end

	helpers.it("refuses a write whose read states no numeric revision", function()
		with_menu({}, function(w)
			preferences().is_current_revision = function() return true end
			answer_reads(1, function(values, source) return values, source, "later" end)
			assert_click_refused(w, must(w.build(), tr("menu.llm.instant_on_word_end")))
		end)
	end)
end)

--- The temperature preset over a writer that leaves the write unconfirmed, after
--- `during` changed something.
local function unconfirmed(during, verify)
	with_menu({}, function(w)
		local row = choice(must(w.build(), tr(TEMPERATURE)), "0.5")
		local moved = { value = false }
		local real = preferences().get_many
		preferences().get_many = function(list)
			local values, source, revision = real(list)
			if moved.content then source = { status = source.status, content = "other" } end
			return values, source, revision
		end
		w.settings("settings").set_with_reason = function()
			if during then during(w, moved) end
			return false, "persistence"
		end
		helpers.assert_eq(row.fn(), false)
		verify(w)
	end)
end

helpers.describe("AI menu writes (linux): an unconfirmed write", function()
	helpers.it("tells it once while the file is as it was", function()
		unconfirmed(nil, function(w) helpers.assert_eq(#w.notices, 1) end)
	end)

	helpers.it("tells nothing once the file holds something else", function()
		unconfirmed(function(_, moved) moved.content = true end,
			function(w) helpers.assert_eq(#w.notices, 0) end)
	end)

	helpers.it("sends nothing through a notifier whose send is no function", function()
		unconfirmed(function()
			local notifier = require("platform.system.notifier")
			notifier.send = callable(notifier.send)
		end, function(w) helpers.assert_eq(#w.notices, 0) end)
	end)
end)

--- The temperature's free entry.
local function custom_row(w)
	local row = must(w.build(), tr(TEMPERATURE))
	return row.menu[#row.menu]
end

--- Draws the entry, breaks a port with `breaking`, and expects a silent refusal.
local function silently_closed(breaking)
	with_menu({}, function(w)
		local row = custom_row(w)
		preferences().is_current_revision = function() return true end
		breaking(w)
		helpers.assert_eq(row.fn(), false)
		helpers.assert_eq(#w.numeric, 0, "no prompt was opened")
		helpers.assert_eq(#w.notices, 0)
	end)
end

helpers.describe("AI typed values (linux): an unusable opening", function()
	helpers.it("stays silent when the path resolver raises", function()
		with_menu({}, function(w)
			local config = paths().config
			local broken = false
			paths().config = function(...)
				if broken then error("no home", 0) end
				return config(...)
			end
			local row = custom_row(w)
			broken = true
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(#w.numeric, 0)
			helpers.assert_eq(#w.notices, 0)
		end)
	end)

	helpers.it("stays silent when the resolver answers no path", function()
		silently_closed(function(w) w.root = {} end)
	end)

	helpers.it("stays silent when a port moves while the path is resolved", function()
		with_menu({}, function(w)
			local config = paths().config
			local moving = false
			paths().config = function(...)
				if moving then preferences().set_many = function() end end
				return config(...)
			end
			local row = custom_row(w)
			moving = true
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(#w.numeric, 0)
			helpers.assert_eq(#w.notices, 0)
		end)
	end)

	helpers.it("refuses values that cannot be indexed", function()
		silently_closed(function()
			local real = preferences().get_many
			preferences().get_many = function(list)
				local _, source, revision = real(list)
				return 5, source, revision
			end
		end)
	end)
end)
