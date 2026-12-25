--- tests/unit/ai/ui/test_ai_menu_readiness_gaps.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Row Readiness
--- DESCRIPTION:
--- The privacy and display rows of the AI submenu: each disagreement between the
--- file and the running owners that greys a row, and each change after drawing
--- that refuses its click.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")
local tr = World.tr
local head = World.head
local must = World.must
local with_menu = World.with_menu

local MULTI = "[llm]\nenabled = true\n[llm.profiles]\nnum_predictions = 3\n"

local function preferences() return require("ai.engine.preferences") end

local URL, SECURE = "menu.llm.disable_url_bars", "menu.llm.disable_password_fields"
local STREAM, INFO, SHOW_ALL = "menu.llm.show_streaming", "menu.llm.show_info_bar", "menu.llm.show_all_at_once"
local INDENT = "menu.llm.indent_label"

local function row(w, key)
	local rows = w.build()
	return must(rows, key == INDENT and head(key) or tr(key))
end

--- Makes one setting of an owner read as `value` while the file keeps its own.
local function runs_as(w, owner, name, value)
	local module = w.settings(owner)
	local get = module.get
	module.get = function(asked, ...)
		if asked == name then return value end
		return get(asked, ...)
	end
end

--- Draws the row under `prepare` and expects it greyed, or not.
local function drawn(key, prepare, greyed, options)
	options = options or {}
	options.config = options.config or MULTI
	options.before = prepare
	with_menu(options, function(w)
		helpers.assert_eq(row(w, key).disabled == true, greyed, key)
	end)
end

--- Makes the preference generation read as `value`.
local function generation_is(value)
	return function() preferences().generation = function() return value end end
end

helpers.describe("AI menu privacy rows (linux): readiness", function()
	for _, key in ipairs({ URL, SECURE }) do
		helpers.it("is ready on a coherent configuration: " .. key, function()
			drawn(key, nil, false)
			drawn(key, generation_is(0), false)
		end)

		helpers.it("is greyed on an unusable preference revision: " .. key, function()
			for _, value in ipairs({ -1, 0.5, math.huge, 0 / 0 }) do
				drawn(key, generation_is(value), true)
			end
		end)

		helpers.it("is greyed while the configuration refuses writes: " .. key, function()
			drawn(key, function() preferences().admit = function() return false end end, true)
		end)

		helpers.it("is greyed when the running value is not the saved one: " .. key, function()
			local name = key == URL and "url_bar_filter_enabled" or "secure_filter_enabled"
			drawn(key, function(w)
				runs_as(w, "trigger_settings", name, not w.settings("trigger_settings").get(name))
			end, true)
		end)

		helpers.it("is greyed under a pause nobody can state: " .. key, function()
			drawn(key, nil, true, { is_paused = function() return nil end })
		end)
	end
end)

--- A change made after the rows were drawn, which their click must notice.
local LATER = {
	{ "the preference revision moved", function()
		local real = preferences().generation
		preferences().generation = function() return real() + 1 end
	end },
	{ "the engine revision moved", function(w) w.revision = w.revision + 1 end },
}

helpers.describe("AI menu privacy rows (linux): retained clicks", function()
	for _, case in ipairs(LATER) do
		helpers.it("refuses a privacy click once " .. case[1], function()
			with_menu({ config = MULTI }, function(w)
				local url = row(w, URL)
				case[2](w)
				helpers.assert_eq(url.fn(), false)
				helpers.assert_eq(w.text(), MULTI)
				helpers.assert_eq(w.changed, 0)
			end)
		end)
	end

	helpers.it("writes a privacy filter without a menu to redraw", function()
		with_menu({ config = MULTI, ctx_without = { "on_menu_changed" } }, function(w)
			helpers.assert_eq(row(w, URL).fn(), true)
		end)
	end)

	for _, field in ipairs({ "status", "content" }) do
		helpers.it("refuses a privacy click on a source of another " .. field, function()
			with_menu({ config = MULTI }, function(w)
				local url = row(w, URL)
				local real = preferences().get_many
				preferences().get_many = function(list)
					local values, source, revision = real(list)
					local other = { status = source.status, content = source.content }
					other[field] = "other"
					return values, other, revision
				end
				helpers.assert_eq(url.fn(), false)
				helpers.assert_eq(w.text(), MULTI)
			end)
		end)
	end
end)

--- The display rows and the setting each of them reads.
local DISPLAY = {
	{ STREAM, "streaming" },
	{ STREAM, "streaming_multi" },
	{ INFO, "show_info_bar" },
	{ INDENT, "pred_indent" },
	{ INDENT, "streaming" },
}

local function other_value(w, name)
	local value = w.settings("display_settings").get(name)
	if type(value) == "boolean" then return not value end
	return value + 1
end

helpers.describe("AI menu display rows (linux): the file against the runtime", function()
	for _, case in ipairs(DISPLAY) do
		helpers.it("greys " .. case[1] .. " when " .. case[2] .. " runs another value", function()
			drawn(case[1], function(w) runs_as(w, "display_settings", case[2], other_value(w, case[2])) end, true)
		end)
	end

	helpers.it("greys the indentation when the running count is not the saved one", function()
		drawn(INDENT, function(w) runs_as(w, "profile_settings", "num_predictions", 4) end, true)
	end)

	helpers.it("greys every display row while writes are refused", function()
		for _, key in ipairs({ STREAM, INFO, INDENT }) do
			drawn(key, function() preferences().admit = function() return false end end, true)
		end
	end)

	helpers.it("draws every display row ready on a coherent configuration", function()
		for _, key in ipairs({ STREAM, INFO, INDENT, SHOW_ALL }) do drawn(key, nil, false) end
	end)

	helpers.it("greys the rows that need a pause answer when there is none", function()
		for _, key in ipairs({ STREAM, INFO, INDENT }) do
			drawn(key, nil, true, { ctx_without = { "is_paused" } })
		end
	end)

	helpers.it("greys the rows of an engine that names no backend or switch", function()
		for _, missing in ipairs({ "get_backend", "is_enabled" }) do
			with_menu({ config = MULTI }, function(w)
				w.llm[missing] = missing == "get_backend" and function() return "" end
					or function() return "yes" end
				w.ctx.llm = w.llm
				for _, key in ipairs({ STREAM, INFO }) do
					local ok, found = pcall(row, w, key)
					if ok then helpers.assert_eq(found.disabled, true, missing .. " " .. key) end
				end
			end)
		end
	end)
end)

helpers.describe("AI menu display rows (linux): retained clicks", function()
	local CLICKS = {
		[STREAM] = function(found) return found.fn() end,
		[INFO] = function(found) return found.fn() end,
		[INDENT] = function(found) return found.menu[2].fn() end,
	}
	for key, click in pairs(CLICKS) do
		for _, case in ipairs(LATER) do
			helpers.it("refuses " .. key .. " once " .. case[1], function()
				with_menu({ config = MULTI }, function(w)
					local found = row(w, key)
					case[2](w)
					helpers.assert_eq(click(found), false)
					helpers.assert_eq(w.text(), MULTI)
					helpers.assert_eq(w.changed, 0)
				end)
			end)
		end

		helpers.it("redraws once after " .. key, function()
			with_menu({ config = MULTI }, function(w)
				helpers.assert_eq(click(row(w, key)), true)
				helpers.assert_eq(w.changed, 1)
			end)
		end)

		helpers.it("commits " .. key .. " without a menu to redraw", function()
			with_menu({ config = MULTI, ctx_without = { "on_menu_changed" } }, function(w)
				helpers.assert_eq(click(row(w, key)), true)
			end)
		end)
	end

	helpers.it("commits show-all without a menu to redraw", function()
		with_menu({ config = MULTI, ctx_without = { "on_menu_changed" } }, function(w)
			helpers.assert_eq(row(w, SHOW_ALL).fn(), true)
		end)
	end)

	helpers.it("refuses a show-all whose running value differs from the file", function()
		with_menu({ config = MULTI }, function(w)
			local found = row(w, SHOW_ALL)
			runs_as(w, "display_settings", "streaming_multi", other_value(w, "streaming_multi"))
			helpers.assert_eq(found.fn(), false)
			helpers.assert_eq(w.text(), MULTI)
		end)
	end)
end)
