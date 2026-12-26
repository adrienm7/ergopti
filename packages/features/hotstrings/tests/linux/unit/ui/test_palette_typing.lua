--- tests/unit/hotstrings/ui/test_palette_typing.lua

--- ==============================================================================
--- MODULE: Hotstring Palette Typing Test (Linux driver)
--- DESCRIPTION:
--- What the Linux palette host types and says: the destination it retains, keys
--- and templates, private outputs, the category names it shows, and what a
--- forgotten or closed page leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Seams = require("tests.support.hotstrings.seams")

local WEBVIEW = "core.ui.ui.webview_manager"
local I18N = "core.i18n.engine.i18n"

--- The fakes of one palette, over a record of what happened.
--- @param mappings table The live mappings.
local function fakes_for(mappings)
	local world = { scripts = {}, order = {}, timers = {}, typed = {}, injected = {}, closed = 0, epoch = nil,
		capture = { origin = "editor" }, inject_result = { ok = true }, typed_result = true, placements = {} }
	world.modules = {
		[WEBVIEW] = {
			show = function() world.order[#world.order + 1] = "show"; world.epoch = world.epoch or 7; return true end,
			current_epoch = function() return world.epoch end,
			set_placement = function(app, place) world.placements[#world.placements + 1] = { app, place or "none" } end,
			eval_js = function(_, script) world.scripts[#world.scripts + 1] = script; return true end,
		},
		["shortcuts.engine.manager"] = {
			capture_text_destination = function() world.order[#world.order + 1] = "capture"; return world.capture end,
			insert_text = function(text, publication)
				world.typed[#world.typed + 1] = { text, publication }
				return world.typed_result
			end,
		},
		["core.events.timer_scheduler"] = {
			after = function(seconds, fn) world.timers[#world.timers + 1] = { seconds = seconds, fn = fn } end,
		},
		["clipboard.adapters.clipboard"] = { read_for_display = function() return "copied" end },
		["hotstrings.engine.catalogue.config"] = {
			palette_mappings = function() return mappings end,
			get_category = function(id) return world.categories and world.categories[id] end,
		},
		["hotstrings.engine.output_tokens"] = { parse = function(text) return { tokens = { "parsed", text } } end },
		["hotstrings.engine.injector"] = { inject_tokens = function(...)
			world.injected[#world.injected + 1] = { n = select("#", ...), ... }
			return world.inject_result
		end },
		["hotstrings.ui.hotstring_editor.opening"] = { open_with_intent = function() return true end },
		["shortcuts.engine.timed_pause_owner"] = { start = function() return true end },
	}
	return world
end

--- Runs `body` with a fresh palette host over those fakes.
local function with_palette(mappings, body, extra)
	local world = fakes_for(mappings)
	for name, stub in pairs(extra or {}) do world.modules[name] = stub end
	Seams.with_modules(world.modules, function()
		world.palette = helpers.load_module("hotstrings.ui.hotstring_palette")
		world.context = { epoch = 7, close_owned_window = function()
			world.closed, world.epoch = world.closed + 1, nil
			return true
		end }
		--- Opens the page and returns the state it received.
		function world.open(options)
			helpers.assert_true(world.palette.open(options))
			world.palette.on_message("ready", nil, world.context)
			return world.state()
		end
		function world.state()
			return Json.decode(world.scripts[#world.scripts]:match("receiveHotstringPalette%((.*)%)$"))
		end
		--- Picks the first row and lets the window's delay elapse.
		function world.pick(state, history)
			world.palette.on_message({ action = "insert", session = state.session, id = state.entries[1].id,
				history = history }, nil, world.context)
			return Seams.logs(function()
				for _, timer in ipairs(world.timers) do timer.fn() end
				world.timers = {}
			end)
		end
		body(world)
		world.palette._reset()
	end)
end

local TEXT = { { trigger = "brb", output = "be right back", group = "work", section = "main", kind = "text" } }

helpers.describe("hotstring palette host: typing the choice", function()
	helpers.it("retains the destination before the palette takes the focus", function()
		with_palette(TEXT, function(world)
			world.open()
			helpers.assert_eq(world.order, { "capture", "show" })
		end)
	end)

	helpers.it("waits the shared delay, then types the text there and says so", function()
		with_palette(TEXT, function(world)
			local state = world.open()
			world.palette.on_message({ action = "insert", session = state.session, id = state.entries[1].id }, nil,
				world.context)
			helpers.assert_eq(world.closed, 1)
			local delay = require("core.timing.engine.timings").ms("ui", "hotstring_palette_insert_delay_ms")
			helpers.assert_eq(world.timers[1].seconds, delay / 1000)
			local lines = Seams.logs(function() world.timers[1].fn() end)
			helpers.assert_eq(world.typed, { { "be right back", world.capture } })
			helpers.assert_eq({ #Seams.level(lines, "start"), #Seams.level(lines, "success"),
				#Seams.level(lines, "warn") }, { 1, 1, 0 })
		end)
	end)

	helpers.it("warns when the text could not be typed", function()
		with_palette(TEXT, function(world)
			world.typed_result = false
			local lines = world.pick(world.open())
			helpers.assert_eq({ #Seams.level(lines, "success"), #Seams.level(lines, "warn") }, { 0, 1 })
		end)
	end)

	helpers.it("refuses to type without a retained destination and keeps the page", function()
		with_palette(TEXT, function(world)
			world.capture = nil
			local state = world.open()
			local lines = Seams.logs(function()
				world.palette.on_message({ action = "insert", session = state.session, id = state.entries[1].id }, nil,
					world.context)
			end)
			helpers.assert_eq(#Seams.level(lines, "warn"), 1)
			helpers.assert_eq({ world.closed, #world.timers, #world.typed }, { 0, 0, 0 })
			helpers.assert_eq(world.state().notice, "hotstring_palette.refused")
		end)
	end)

	helpers.it("injects a key sequence with its privacy, never as text", function()
		for _, case in ipairs({ { private = true, want = true }, { private = nil, want = false },
			{ private = "yes", want = false } }) do
			local keys = { { trigger = "k", output = "{enter}", group = "work", section = "main", kind = "keys",
				is_private = case.private } }
			with_palette(keys, function(world)
				local lines = world.pick(world.open())
				local call = world.injected[1]
				helpers.assert_eq({ call.n, call[1], call[3], call[5] }, { 5, 0, case.want, world.capture })
				helpers.assert_eq(call[2], { "parsed", "{enter}" })
				helpers.assert_nil(call[4])
				helpers.assert_eq(#world.typed, 0)
				helpers.assert_eq(#Seams.level(lines, "success"), 1)
			end)
		end
	end)

	helpers.it("warns when the key sequence was not injected", function()
		local keys = { { trigger = "k", output = "{enter}", group = "work", section = "main", kind = "keys" } }
		for _, result in ipairs({ false, { ok = false }, { ok = "yes" } }) do
			with_palette(keys, function(world)
				world.inject_result = result or nil
				local lines = world.pick(world.open())
				helpers.assert_eq({ #Seams.level(lines, "success"), #Seams.level(lines, "warn") }, { 0, 1 })
			end)
		end
	end)
end)

helpers.describe("hotstring palette host: the page", function()
	helpers.it("shows the driver's keys and no past search on a fresh start", function()
		with_palette(TEXT, function(world)
			local state = world.open()
			helpers.assert_eq(state.keys, { modifier = "ctrl", modifier_label = "Ctrl+" })
			helpers.assert_eq(state.history, {})
			helpers.assert_eq(state.clipboard.text, "copied")
			helpers.assert_nil(state.query)
		end)
	end)

	helpers.it("names itself in the log when it opens", function()
		with_palette(TEXT, function(world)
			local lines = Seams.logs(function() world.open() end)
			helpers.assert_true(Seams.level(lines, "success")[1]:find("hotstring palette", 1, true) ~= nil)
		end)
	end)

	helpers.it("opens on the filter asked", function()
		with_palette(TEXT, function(world)
			helpers.assert_eq(world.open({ query = "#work" }).query, "#work")
		end)
	end)

	helpers.it("forgets the past searches on reset", function()
		with_palette(TEXT, function(world)
			world.pick(world.open(), { "brb" })
			helpers.assert_eq(world.open().history, { "brb" })
			world.palette._reset()
			helpers.assert_eq(world.open().history, {})
		end)
	end)

	helpers.it("answers nothing to the manager and retires only the closed page", function()
		with_palette(TEXT, function(world)
			local state = world.open()
			helpers.assert_nil(world.palette.on_message("ready", nil, world.context))
			world.palette.on_window_closed(6)
			helpers.assert_eq(world.palette.open({ chosen = function() end }), false, "another page's close is ignored")
			world.palette.on_window_closed(7)
			local pushed = #world.scripts
			world.palette.on_message({ action = "insert", session = state.session, id = state.entries[1].id }, nil,
				world.context)
			helpers.assert_eq({ world.closed, #world.scripts }, { 0, pushed })
			helpers.assert_true(world.palette.open({ chosen = function() end }), "a fresh session may be asked")
		end)
	end)

	helpers.it("reports a choice list closed without a choice", function()
		with_palette(TEXT, function(world)
			local chosen = 0
			helpers.assert_true(world.palette.choose({ lines = { "a" }, chosen = function() chosen = chosen + 1 end }))
			local lines = Seams.logs(function() world.palette.on_window_closed(7) end)
			helpers.assert_eq(#Seams.level(lines, "debug"), 1)
			helpers.assert_eq({ chosen, #world.timers }, { 0, 0 })
		end)
	end)

	helpers.it("places only its own window, and shows the driver's keys on a choice list", function()
		with_palette(TEXT, function(world)
			world.palette.choose({ lines = { "a" }, place = "caret", chosen = function() end })
			local app = require("hotstrings.engine.catalogue.palette_session").APP_ID
			helpers.assert_eq(world.placements, { { app, "caret" }, { app, "none" } })
			world.palette.on_message("ready", nil, world.context)
			helpers.assert_eq(world.state().keys.modifier_label, "Ctrl+")
		end)
	end)
end)

helpers.describe("hotstring palette host: category names", function()
	--- The label the palette gives the fixture's category.
	local function label(translation, category, locale)
		local found
		with_palette(TEXT, function(world)
			world.categories = { work = category }
			local entries = world.palette.catalogue()
			found = entries[1].category_label
		end, { [I18N] = {
			get = function(key) return key == "category.work" and translation or key end,
			get_locale = function() return locale or "fr" end,
		} })
		return found
	end

	helpers.it("prefers the translated name", function()
		helpers.assert_eq(label("Travail", { description = "ignored" }), "Travail")
	end)

	helpers.it("falls back to the category's own description in the user's language, then English", function()
		local description = { fr = "Le travail", en = "The work" }
		helpers.assert_eq(label("category.work", { description = description }), "Le travail")
		helpers.assert_eq(label("category.work", { description = description }, "de"), "The work")
		helpers.assert_eq(label("category.work", { description = "Own words" }), "Own words")
	end)

	helpers.it("shows the id when nothing names the category", function()
		for _, category in ipairs({ false, "text", {}, { description = "" }, { description = { fr = "" } },
			{ description = { fr = 4 } }, { description = { de = "x" } }, { description = 9 } }) do
			helpers.assert_eq(label("category.work", category or nil), "work")
		end
	end)
end)
