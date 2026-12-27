--- tests/unit/shortcuts/engine/keep_awake/test_wrap_symbol_eventtap.lua

--- ==============================================================================
--- MODULE: Wrap Symbol Eventtap Tests (macOS)
--- DESCRIPTION:
--- Typing a wrap symbol over a selection: the key is consumed only when the wrap
--- is scheduled, the selection is read once per short interval and never for
--- other keys, and every refusal is diagnosed without logging typed text.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.keep_awake.system_desk")

local function with(options, body)
	options.selection = options.selection == nil and "word" or options.selection
	Desk.with(options, function(desk)
		desk.system.bind_wrap_text_if_selected(desk.get_pairs, desk.admission)
		body(desk)
	end)
end

local function type_key(desk, chars, extra)
	local fields = { chars = chars or "(" }
	for key, value in pairs(extra or {}) do fields[key] = value end
	return desk.taps[1].callback(desk:event(fields))
end

helpers.describe("wrap symbol eventtap", function()
	helpers.it("wraps the selection and consumes the symbol", function()
		for _, flags in ipairs({ {}, { alt = true } }) do
			with({}, function(desk)
				helpers.assert_eq(type_key(desk, "(", { flags = flags }), true)
				helpers.assert_eq(desk.wraps,
					{ { selection = "word", left = "(", right = ")", parent = "shortcut_bindings" } })
				helpers.assert_eq(desk.consumer, "shortcuts.wrap_text")
				helpers.assert_contains(desk:log_text("debug"),
					"wrap alt=" .. tostring(flags.alt == true) .. " match=true sel=true => wrap")
			end)
		end
	end)

	helpers.it("passes the symbol through and says why in the debug log", function()
		with({ selection = false }, function(desk)
			desk.selection = nil
			helpers.assert_eq(type_key(desk), false)
			helpers.assert_eq(desk.wraps, {})
			helpers.assert_contains(desk:log_text("debug"), "wrap alt=false match=true sel=false => passthrough")
		end)
		with({}, function(desk)
			helpers.assert_eq(type_key(desk, "%"), false)
			helpers.assert_contains(desk:log_text("debug"), "match=false sel=false => passthrough")
		end)
	end)

	helpers.it("logs nothing for a letter, a digit or a space", function()
		with({}, function(desk)
			for _, chars in ipairs({ "a", "7", " ", "\n" }) do type_key(desk, chars) end
			helpers.assert_eq(desk:log_text("debug"), "")
		end)
	end)

	helpers.it("never reads the selection for a shortcut, an unreadable key or owned output", function()
		for name, fields in pairs({
			cmd = { flags = { cmd = true } },
			ctrl = { flags = { ctrl = true } },
			bad_flags = { flags = "none" },
			unreadable_flags = { raise_flags = true },
			unreadable_characters = { raise_chars = true },
			no_characters = { chars = "" },
			not_text = { chars = 4 },
			owned = { metadata = {} },
			fenced = { fence = { events = { "older" } } },
		}) do
			local looked = 0
			local get_pairs = function()
				looked = looked + 1
				return { ["("] = { left = "(", right = ")" }, [""] = { left = "[", right = "]" },
					[4] = { left = "[", right = "]" } }
			end
			with({ get_pairs = get_pairs }, function(desk)
				local consumed, forwarded = type_key(desk, fields.chars, fields)
				helpers.assert_eq(consumed, false, name)
				helpers.assert_eq(forwarded, fields.fence and fields.fence.events, name)
				helpers.assert_eq(desk.selection_reads, 0, name)
				helpers.assert_eq(looked, 0, name)
				helpers.assert_eq(desk.wraps, {}, name)
				helpers.assert_eq(desk:log_text("error"), "", name)
			end)
		end
	end)

	helpers.it("wraps when the fence replayed nothing older", function()
		with({}, function(desk)
			helpers.assert_eq(type_key(desk, "(", { fence = { events = {} } }), true)
			helpers.assert_eq(#desk.wraps, 1)
		end)
	end)
end)

helpers.describe("wrap symbol eventtap, part 2", function()
	helpers.it("uses the live pairs asked for the typed symbol", function()
		local asked = {}
		local get_pairs = function(chars)
			asked[#asked + 1] = chars
			return { ["*"] = { left = "**", right = "**" } }
		end
		with({ get_pairs = get_pairs }, function(desk)
			helpers.assert_eq(type_key(desk, "*"), true)
			helpers.assert_eq(desk.wraps[1].left, "**")
			helpers.assert_eq(asked, { "*" })
		end)
	end)

	helpers.it("withholds the wrap and diagnoses bad pairs after the tap returned", function()
		for name, case in pairs({
			raising = { pairs = function() error("menu broke", 0) end, label = "wrap-pair lookup diagnostic",
				message = "Could not resolve active wrap pairs: menu broke" },
			not_table = { pairs = function() return 5 end },
			not_pair = { pairs = function() return { ["("] = "()" } end, label = "wrap-pair validation diagnostic",
				message = "Invalid active wrap pair" },
			no_right = { pairs = function() return { ["("] = { left = "(" } } end,
				label = "wrap-pair validation diagnostic", message = "Invalid active wrap pair" },
			no_left = { pairs = function() return { ["("] = { right = ")" } } end,
				label = "wrap-pair validation diagnostic", message = "Invalid active wrap pair" },
		}) do
			with({ get_pairs = case.pairs }, function(desk)
				helpers.assert_eq(type_key(desk), false, name)
				helpers.assert_eq(desk.wraps, {}, name)
				helpers.assert_eq(desk.selection_reads, 0, name)
				helpers.assert_eq(desk:log_text("error"), "", "nothing is written inside the tap")
				helpers.assert_eq(desk.queue[1] and desk.queue[1].label, case.label, name)
				desk:run_deferred()
				if case.message then helpers.assert_contains(desk:log_text("error"), case.message) end
			end)
		end
	end)

	helpers.it("passes the symbol through when the wrap is declined or breaks", function()
		with({ wrap_refused = true }, function(desk)
			helpers.assert_eq(type_key(desk), false)
			helpers.assert_eq(#desk.queue, 0)
		end)
		with({ wrap_raises = true }, function(desk)
			helpers.assert_eq(type_key(desk), false)
			helpers.assert_eq(desk.queue[1].label, "wrap-selection diagnostic")
			desk:run_deferred()
			helpers.assert_contains(desk:log_text("error"), "Could not wrap the active selection: wrap broke")
		end)
	end)

	helpers.it("lets the symbol through once its layer withdrew its admission", function()
		with({ admission = function() return false end }, function(desk)
			helpers.assert_eq(type_key(desk), false)
			helpers.assert_eq(desk.selection_reads, 0)
		end)
	end)

	helpers.it("reuses a missing selection for a short interval only", function()
		with({ epoch = 0 }, function(desk)
			desk.selection = nil
			type_key(desk)
			helpers.assert_eq(desk.selection_reads, 1, "the first symbol always reads")
			desk.epoch = 0.1
			type_key(desk)
			helpers.assert_eq(desk.selection_reads, 1)
			desk.epoch = 0.2
			type_key(desk)
			helpers.assert_eq(desk.selection_reads, 2)
		end)
	end)
end)

helpers.describe("wrap symbol eventtap, part 3", function()
	helpers.it("does not wrap a selection it already consumed", function()
		for _, refused in ipairs({ false, true }) do
			with({ wrap_refused = refused, epoch = 0 }, function(desk)
				desk.on_wrap = function() desk.epoch = desk.epoch + 0.1 end
				type_key(desk)
				desk.epoch = 0.25
				helpers.assert_eq(type_key(desk), false)
				helpers.assert_eq(#desk.wraps, 1)
				helpers.assert_eq(desk.selection_reads, 1)
			end)
		end
	end)

	helpers.it("reads the selection again after a tap key ran", function()
		with({}, function(desk)
			desk.selection = nil
			type_key(desk)
			desk.system.bind_tap_keys(nil, function() return function() end end)
			desk.taps[2].callback(desk:event({ keycode = 18 }))
			desk.selection = "new"
			helpers.assert_eq(type_key(desk), true)
			helpers.assert_eq(desk.wraps[1].selection, "new")
		end)
	end)

	helpers.it("reports which tap failed to start", function()
		Desk.with({ tap_plans = { { enabled = false } } }, function(desk)
			helpers.assert_nil(desk.system.bind_wrap_text_if_selected())
			helpers.assert_contains(desk:log_text("error"), "'selection wrapping' activation")
		end)
	end)
end)

helpers.describe("wrap decision", function()
	helpers.it("passes through anything that is not a typed symbol", function()
		Desk.with({}, function(desk)
			local pairs_tbl = { [""] = {}, [5] = {}, ["("] = {} }
			helpers.assert_eq(desk.system.wrap_event_decision({}, "", pairs_tbl, true), "passthrough")
			helpers.assert_eq(desk.system.wrap_event_decision({}, 5, pairs_tbl, true), "passthrough")
			helpers.assert_eq(desk.system.wrap_event_decision(nil, "(", pairs_tbl, true), "wrap")
		end)
	end)
end)

return true
