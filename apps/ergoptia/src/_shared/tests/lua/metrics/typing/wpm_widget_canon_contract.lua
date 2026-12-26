--- _shared/tests/lua/metrics/typing/wpm_widget_canon_contract.lua

--- ==============================================================================
--- MODULE: WPM Readout Canon And Color Contract
--- DESCRIPTION:
--- Each key the readouts require of their canon, each bound between two keys,
--- both file readers, and the color a held source paints with.
--- ==============================================================================

local M = {}

-- Set by register().
local helpers, env, Model

local REQUIRED = {
	compact = "width height height_number height_gap height_unit number_font_size unit_font_size "
		.. "unit_strip_darken_factor corner_radius number_text_alpha unit_text_alpha edge_margin",
	graph = "width height corner_radius padding history_samples scale_max background:string background_alpha "
		.. "border:string border_alpha border_width line_width line_alpha fill_alpha text_color:string text_size",
	menubar = "font_size background_alpha text_color:string neutral_background:string icon_font_ratio "
		.. "icon_inset_ratio icon_radius_ratio icon_min_width_scale icon_digit_gap_ratio",
	colors = "bg_manual:string bg_ai:string bg_idle:string text_active:string text_idle:string fallback_accent:string",
	transparency = "alpha_active alpha_idle",
	edit = "min_scale max_scale bar_height bar_min_width bar_font_size bar_background_alpha button_radius "
		.. "outline_width grip_size simulation_center_wpm simulation_swing_wpm simulation_period_s",
	dock = "gap_margin max_gap_fraction min_width",
	neutral_sources = "none:boolean manual:boolean",
}

--- The shipped canon with one change.
local function changed(section, key, value)
	local canon = env.canon()
	if key == nil then canon[section] = value else canon[section][key] = value end
	return canon
end

local function refused(message, canon)
	local value, reason = Model.validate(canon)
	helpers.assert_eq({ value, reason }, { nil, message })
end

--- A refusal whose first words are enough to name what is wrong.
local function refused_for(start, canon)
	local value, reason = Model.validate(canon)
	helpers.assert_nil(value, start)
	helpers.assert_eq(tostring(reason):sub(1, #start), start)
end

local function key_cases()
	helpers.it("(metrics-widget) requires every key with its type", function()
		refused("the canon is not a table", nil)
		for section, keys in pairs(REQUIRED) do
			refused("missing [" .. section .. "]", changed(section, nil, 5))
			for spec in keys:gmatch("%S+") do
				local key, kind = spec:match("^([^:]+):?(.*)$")
				if kind == "" then kind = "number" end
				local wrong = changed(section, key, {})
				refused(string.format("[%s].%s must be a %s", section, key, kind), wrong)
				if kind == "string" then
					for _, color in ipairs({ "#12345", "x#123456", "#123456x", "123456" }) do
						refused_for(string.format("[%s].%s is not a #RRGGBB", section, key), changed(section, key, color))
					end
				end
			end
		end
	end)

	helpers.it("(metrics-widget) requires each storage name and each burst list", function()
		refused("missing [position]", changed("position", nil, 5))
		for _, key in ipairs({ "storage_x", "storage_y", "storage_scale", "storage_pair" }) do
			for _, value in ipairs({ "", 5 }) do
				refused("[position]." .. key .. " must be a non-empty string", changed("position", key, value))
			end
		end
		refused("missing [typing_burst]", changed("typing_burst", nil, 5))
		for _, key in ipairs({ "ending_groups", "modifier_codes", "neutral_codes", "level_codes", "hs_level_codes" }) do
			for _, value in ipairs({ 5, {} }) do
				refused("[typing_burst]." .. key .. " must be a non-empty list", changed("typing_burst", key, value))
			end
			for _, value in ipairs({ "", 5 }) do
				refused("[typing_burst]." .. key .. " holds a value that is not a name",
					changed("typing_burst", key, { value }))
			end
		end
	end)
end

local function bound_cases()
	helpers.it("(metrics-widget) refuses bounds that leave no value", function()
		local scale = "[edit].min_scale must be positive and no greater than [edit].max_scale"
		refused(scale, changed("edit", "min_scale", 0))
		refused(scale, changed("edit", "max_scale", 0.4))
		local simulation = "[edit] simulation needs a positive period and a swing no wider than"
		refused_for(simulation, changed("edit", "simulation_period_s", 0))
		refused_for(simulation, changed("edit", "simulation_swing_wpm", 61))
		local dock = "[dock] needs a non-negative margin, a positive minimum width and a gap fraction in (0, 1]"
		refused(dock, changed("dock", "gap_margin", -1))
		refused(dock, changed("dock", "min_width", 0))
		refused(dock, changed("dock", "max_gap_fraction", 0))
		refused(dock, changed("dock", "max_gap_fraction", 1.1))
		for _, good in ipairs({ { "edit", "max_scale", 0.5 }, { "edit", "min_scale", 0.1 },
			{ "edit", "simulation_swing_wpm", 60 }, { "edit", "simulation_period_s", 0.5 }, { "dock", "gap_margin", 0 },
			{ "dock", "min_width", 0.5 }, { "dock", "max_gap_fraction", 1 }, { "dock", "max_gap_fraction", 0.5 } }) do
			local canon = changed(good[1], good[2], good[3])
			helpers.assert_true(Model.validate(canon) == canon, good[2] .. " " .. good[3])
		end
	end)
end

local function reader_cases()
	helpers.it("(metrics-widget) says why the canon could not be read", function()
		local canon = env.canon()
		local function decode() return canon end
		local function read() return "text" end
		helpers.assert_true(Model.load("p", decode, read) == canon)
		helpers.assert_true(Model.load("mutated", decode, read) == canon)
		for _, path in ipairs({ "", 5 }) do
			helpers.assert_eq({ Model.load(path, decode, read) }, { nil, "no canon path" })
			helpers.assert_eq({ Model.load_ledger(path, decode, read) }, { nil, "no dictionary constants path" })
		end
		helpers.assert_eq({ Model.load("p", decode, function() return 5 end) }, { nil, "cannot open p" })
		local value, reason = Model.load("p", function() error("bad", 0) end, read)
		helpers.assert_eq({ value, reason }, { nil, "cannot parse p: bad" })
		for _, load in ipairs({ "load", "load_ledger" }) do
			local ok, failure = pcall(Model[load], "p", decode)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("wpm_widget_model." .. load .. " needs the driver\x27s file reader", 1,
				true) ~= nil, tostring(failure))
		end
	end)

	helpers.it("(metrics-widget) reads the ledger only when whole", function()
		local function ledger_of(document)
			return { Model.load_ledger("p", function()
				if document == "raise" then error("bad") end
				return document
			end, function() return "text" end) }
		end
		local whole = { category = "c", correction_section = "a", completion_section = "b" }
		helpers.assert_true(ledger_of({ ledger = whole })[1] == whole)
		helpers.assert_true(Model.load_ledger("mutated", function() return { ledger = whole } end,
			function() return "" end) == whole)
		for _, document in ipairs({ "raise", "text", {}, { ledger = 5 } }) do
			helpers.assert_eq(ledger_of(document), { nil, "no [ledger] in p" })
		end
		for _, key in ipairs({ "category", "correction_section", "completion_section" }) do
			for _, value in ipairs({ "", 5 }) do
				local partial = { category = "c", correction_section = "a", completion_section = "b", [key] = value }
				helpers.assert_eq(ledger_of({ ledger = partial }), { nil, "[ledger] " .. key .. " missing" })
			end
		end
		helpers.assert_eq({ Model.load_ledger("p", print, function() end) }, { nil, "cannot open p" })
	end)
end

local function colour_cases()
	helpers.it("(metrics-widget) converts and darkens a color, rounding half up", function()
		helpers.assert_eq(Model.rgb("#ff0033"), { red = 1, green = 0, blue = 0.2 })
		helpers.assert_eq(Model.rgb("ff0033"), { red = 1, green = 0, blue = 0.2 })
		for _, bad in ipairs({ 5, "#ff003", "##ff0033", "#ff0033x", "x#ff0033" }) do helpers.assert_nil(Model.rgb(bad)) end
		helpers.assert_eq(Model.rgb("#3366cc"), { red = 0.2, green = 0.4, blue = 0.8 })
		helpers.assert_eq(Model.darken_hex("#ff0305", 0.5), "#800203")
		helpers.assert_eq(Model.darken_hex("646464", 0.4), "#282828")
		for _, bad in ipairs({ 5, "#12345", "#1234567", "x123456" }) do helpers.assert_nil(Model.darken_hex(bad, 1)) end
	end)

	helpers.it("(metrics-widget) picks the held source of highest rank, then the newest", function()
		local canon = env.canon()
		local function pick(holds, now) return Model.active_source({ source_holds = holds }, 2, now or 10, canon) end
		local function hold(source, variant, time) return { source = source, variant = variant, time = time } end
		helpers.assert_eq(Model.active_source(nil, 2, 10, canon), "none")
		helpers.assert_eq(Model.active_source({}, 2, 10, canon), "none")
		helpers.assert_eq(pick({ hold("hotstring", "emoji", 10) }), "emoji")
		helpers.assert_eq(pick({ hold("hotstring", "emoji", 8) }), "none", "held for its whole time")
		helpers.assert_eq(pick({ hold("hotstring", "emoji", 8.5) }), "emoji")
		helpers.assert_eq(pick({ hold("hotstring", "emoji", 11) }), "none", "not yet")
		helpers.assert_eq(pick({ hold("hotstring", "rolls", 10) }), "none", "a neutral source")
		local llm, star, auto = hold("llm", "x", 9), hold("hotstring", "star", 10), hold("hotstring", "autocorrection", 10)
		for _, holds in ipairs({ { llm, star, auto }, { auto, star, llm } }) do helpers.assert_eq(pick(holds), "llm") end
		for _, holds in ipairs({ { star, auto }, { auto, star } }) do helpers.assert_eq(pick(holds), "star") end
		local old, new = hold("h", "bbb", 9), hold("h", "aaa", 9.5)
		for _, holds in ipairs({ { old, new }, { new, old } }) do helpers.assert_eq(pick(holds), "aaa") end
		local late = hold("h", "zzz", 9.5)
		for _, holds in ipairs({ { old, late }, { late, old } }) do helpers.assert_eq(pick(holds), "zzz") end
		for _, holds in ipairs({ { new, late }, { late, new } }) do helpers.assert_eq(pick(holds), "aaa", "a tie") end
		local first_auto = hold("h", "autocorrection", 9)
		helpers.assert_eq(pick({ first_auto, hold("h", "aaa", 9) }), "aaa", "another hotstring outranks it")
	end)

	helpers.it("(metrics-widget) paints each source with its own color or the accent", function()
		local canon = env.canon()
		local colors = canon.colors
		local ledger = { category = "dictionary", correction_section = "fix", completion_section = "done" }
		helpers.assert_eq({ Model.colour_group("fix", ledger), Model.colour_group("done", ledger),
			Model.colour_group("star", ledger) }, { "dictionary", "dictionary", "star" })
		local function painted(source, answer)
			return Model.source_hex(canon, source, answer ~= nil and function(group)
				if answer == "raise" then error("bad") end
				return answer == "echo" and group or answer
			end or nil)
		end
		helpers.assert_eq(painted("llm", "#000000"), colors.bg_ai)
		helpers.assert_eq(painted("manual", "#000000"), colors.bg_manual)
		helpers.assert_eq(painted(5, "#000000"), colors.bg_manual)
		helpers.assert_eq(painted("star", "#ABCDEF"), "#abcdef")
		helpers.assert_eq(painted("star", "ABCDEF"), "#abcdef")
		for _, bad in ipairs({ "raise", "#abcde", "#abcdefa", "x#abcdef", 5 }) do
			helpers.assert_eq(painted("star", bad), colors.fallback_accent, tostring(bad))
		end
		helpers.assert_eq(painted("star"), colors.fallback_accent)
		helpers.assert_eq(painted("123456", "echo"), "#123456")
	end)
end

--- The shipped readout constants, decoded afresh.
--- @return table The canon.
function M.canon()
	local path = require("core.fs.engine.paths").shared("metrics/data/wpm_widget/constants.toml")
	local handle = assert(io.open(path, "rb"), "cannot open " .. path)
	local text = handle:read("*a")
	handle:close()
	return require("core.text.engine.toml_codec").decode(text)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
function M.register(test_helpers)
	helpers, env = test_helpers, { canon = M.canon }
	Model = require("metrics.engine.wpm_widget_model")
	helpers.describe("WPM readout canon and colors (metrics-widget)", function()
		key_cases()
		bound_cases()
		reader_cases()
		colour_cases()
	end)
end

return M
