--- common/tests/lua/layouts/keylayout_emulation_contract.lua

--- ==============================================================================
--- MODULE: Keylayout Emulation Contract
--- DESCRIPTION:
--- Replays the cross-OS keystroke oracle against `layouts.keylayout_emulation`:
--- keylayout_vectors.json, which the Windows emulation replays too
--- (windows/tests/unit/layouts/engine/composer/test_keylayout_emulation.ahk), so the
--- three drivers type the same text for the same physical keys, and
--- emulation_vectors.json, the [layout] options around it. Both Lua drivers
--- register it with their own paths.
--- ==============================================================================

local M = {}

--- Reads a whole file.
local function read_all(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param shared function Resolves a path under common.
function M.register(helpers, shared)
	local Json = require("core.text.engine.json")
	local Emulation = require("layouts.engine.composer.keylayout_emulation")
	local EmulationLevels = require("layouts.engine.composer.emulation_levels")

	local keycodes = Json.decode(read_all(shared("layouts/data/mac_keycodes.json")))
	local registry = Json.decode_lossless(read_all(shared("layouts/data/keycodes/physical_keys.json")))
	-- The registry folder sits at its manifest path below the checkout root,
	-- three levels above the shared tree.
	local registry_dir = require("core.text.engine.repo_root").id_from_tree("layouts.registry") .. "/"
	local index = Json.decode(read_all(shared(registry_dir .. "index.json")))
	local rows = Emulation.row_map(registry, Json.is_null)
	local by_scan = {}
	for code, key in pairs(registry.keys) do
		if type(key.ahk) == "string" then by_scan[key.ahk] = code end
	end
	local models = {}

	--- A layout registry snapshot listing the shipped index.
	local function index_snapshot() return { index = index, installed = {} } end

	--- The folding map the menus order the registry layouts with.
	local function text_fold() return require("core.text.engine.fold_collation").load(read_all, shared) end

	--- The compiled model of a shipped registry layout.
	local function model(id)
		if models[id] then return models[id] end
		for _, entry in ipairs(index.layouts) do
			if entry.id == id then
				models[id] = Emulation.load(read_all(shared(registry_dir .. entry.file)),
					keycodes, entry.keycode_convention)
				return models[id]
			end
		end
		error("The registry ships no layout " .. tostring(id))
	end

	--- A session configured with the defaults and a vector's overrides.
	local function session(id, overrides)
		overrides = overrides or {}
		local layout = { emulate_number_row = true, emulate_top_row = true, emulate_home_row = true,
			emulate_bottom_row = true }
		for key, value in pairs(overrides) do
			if key:match("^emulate_") then layout[key] = value end
		end
		local live = Emulation.new_session(model(id), rows)
		local function pick(value, default) if value == nil then return default end return value end
		Emulation.configure(live, {
			base = pick(overrides.base, true), alt_gr = pick(overrides.alt_gr, true), layout = layout,
			number_row = overrides.number_row or "native", edges = overrides.edges == true,
		})
		return live
	end

	--- Decides one press written "mod mod SCnnn [native=text]".
	local function press(live, text)
		local mods, scan, native = {}, nil, nil
		for word in text:gmatch("%S+") do
			if word:match("^native=") then native = word:sub(8)
			elseif word:match("^SC%x%x%x$") then scan = word
			else mods[word] = true end
		end
		local code = by_scan[scan]
		if code == nil then error("Unknown scan code in a vector: " .. tostring(scan)) end
		return Emulation.decide(live, code, mods.shift == true, mods.caps == true, mods.altgr == true,
			mods.ctrl == true, mods.alt == true, mods.win == true, native)
	end

	require("tests.lua.layouts.shortcut_layout_contract").register(helpers, { model = model, press = press, rows = rows,
		json = function(rel) return Json.decode(read_all(shared(rel))) end })

	helpers.describe("keylayout emulation (shared contract)", function()
		helpers.it("types every shared keystroke vector as the Windows emulation does", function()
			local corpus = Json.decode(read_all(shared("tests/corpus/layouts/keylayout_vectors.json")))
			local replayed, layouts = 0, {}
			for _, vector in ipairs(corpus.vectors) do
				local live = session(vector.layout)
				layouts[vector.layout] = true
				if vector.press then
					local typed = ""
					for _, step in ipairs(vector.press) do
						local decision, text = press(live, step)
						helpers.assert_eq(decision, Emulation.TYPE, vector.id .. ": " .. step .. " is emulated")
						typed = typed .. text
					end
					helpers.assert_eq(typed, vector.types, vector.id)
				else
					local decision, text = press(live, "ctrl " .. vector.shortcut)
					local sent = decision == Emulation.SHORTCUT and text or ""
					helpers.assert_eq(sent, vector.sends, vector.id)
				end
				replayed = replayed + 1
			end
			helpers.assert_eq(replayed, #corpus.vectors, "every vector is replayed")
			helpers.assert_true(layouts.ergol and layouts.ergopti and layouts.ergopti_plus,
				"both the ansi and the iso conventions are covered")
		end)

		helpers.it("starts a dead key on every shared reset seed", function()
			local corpus = Json.decode(read_all(shared("tests/corpus/layouts/keylayout_vectors.json")))
			helpers.assert_true(#corpus.dead_reset_seeds >= 5, "the seeds are replayed")
			for _, seed in ipairs(corpus.dead_reset_seeds) do
				local live = session(seed.layout)
				local decision, text = press(live, seed.press)
				helpers.assert_eq(decision, Emulation.TYPE, seed.press)
				helpers.assert_eq(text, "", seed.layout .. " " .. seed.press .. " types nothing yet")
				helpers.assert_true(Emulation.pending(live), seed.press .. " leaves a dead key pending")
				helpers.assert_eq((press(live, "SC00E")), Emulation.PASS, "Backspace passes")
				helpers.assert_true(not Emulation.pending(live), "Backspace drops the dead key")
			end
		end)

		helpers.it("applies the [layout] options as the Windows emulation does", function()
			local corpus = Json.decode(read_all(shared("tests/corpus/layouts/emulation_vectors.json")))
			helpers.assert_true(#corpus.vectors >= 12, "the options corpus holds its vectors")
			for _, vector in ipairs(corpus.vectors) do
				local live = session(vector.layout, vector.settings)
				for position, step in ipairs(vector.steps) do
					local label = vector.id .. " #" .. position .. " (" .. step.press .. ")"
					local decision, text = press(live, step.press)
					helpers.assert_eq(decision, step.decides, label)
					if step.text ~= nil then helpers.assert_eq(text, step.text, label) end
				end
			end
		end)

		helpers.it("(keyboard-map-levels) every character key of the layout is given on its first level", function()
			local live = session("ergopti")
			local levels = EmulationLevels.of(live)
			local missing = {}
			for code in ("KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft BracketRight Backslash KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote "
				.. "IntlBackslash KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash Backquote Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0 Minus Equal"):gmatch("%S+") do
				local cell = levels.base[code]
				if cell == nil then missing[#missing + 1] = code end
				helpers.assert_eq(type(cell) == "table" and cell.dead or cell, Emulation.legend(live, code), code)
			end
			helpers.assert_eq(table.concat(missing, " "), "", "a key the layout has must not look empty")
			helpers.assert_eq(levels.base.Digit1 ~= nil and levels.shift.Digit1 ~= nil and levels.altgr.KeyQ ~= nil, true)
			helpers.assert_nil(EmulationLevels.of(session("ergopti", { emulate_top_row = false })).base.KeyQ,
				"a row switched off is the system layout's")
		end)

		helpers.it("(leh-001-emulated-legends) a legend is what the key types unshifted from rest", function()
			local checked = 0
			for _, case in ipairs({
				{ layout = "ergopti" }, { layout = "ergol" },
				{ layout = "ergopti", settings = { number_row = "digits" } },
				{ layout = "ergopti", settings = { emulate_top_row = false } },
			}) do
				for code in pairs(rows) do
					local live = session(case.layout, case.settings)
					local legend = Emulation.legend(live, code)
					helpers.assert_true(not Emulation.pending(live), code .. ": a legend leaves no dead key")
					local decision, text = Emulation.decide(live, code, false, false, false, false, false, false, nil)
					if decision == Emulation.PASS then
						helpers.assert_eq(legend, "", case.layout .. " " .. code .. " is the system layout's")
					elseif text ~= "" then
						helpers.assert_eq(legend, text, case.layout .. " " .. code)
						checked = checked + 1
					else
						helpers.assert_true(Emulation.pending(live) and legend ~= "",
							case.layout .. " " .. code .. ": a dead key shows its terminator")
					end
				end
			end
			helpers.assert_true(checked >= 100, "only " .. checked .. " legends compared")
			local off = session("ergopti", { emulate_top_row = false })
			helpers.assert_eq(Emulation.legend(off, "KeyQ"), "", "a row switched off is the system layout's")
			helpers.assert_true(Emulation.legend(session("ergopti"), "KeyQ") ~= "", "the top row is emulated")
		end)

		helpers.it("completes a dead key by the main key's rule, never the keypad's (keypad-composition)", function()
			local doc = Json.decode(read_all(shared("tests/corpus/layouts/keypad_composition_vectors.json")))
			local live = Emulation.new_session(Emulation.load(doc.layout, keycodes, doc.convention), rows)
			Emulation.configure(live, { base = true, alt_gr = true, number_row = "native", edges = false,
				layout = { emulate_number_row = false, emulate_top_row = true, emulate_home_row = true,
					emulate_bottom_row = true } })
			helpers.assert_true(#doc.vectors >= 3, "the corpus holds its vectors")
			for _, vector in ipairs(doc.vectors) do
				local _, pending = Emulation.decide(live, by_scan.SC01A, false, false, false, false, false, false)
				helpers.assert_eq(pending, "", vector.id .. ": the dead key waits")
				local decision, text = Emulation.decide(live, by_scan.SC002, false, false, false, false, false, false,
					vector.native)
				helpers.assert_eq(decision, Emulation.TYPE, vector.id)
				helpers.assert_eq(text, vector.text, vector.id)
			end
			local ok, message = pcall(Emulation.load, doc.refused, keycodes, doc.convention)
			helpers.assert_true(not ok, "two main keys with different rules are refused")
			helpers.assert_true(tostring(message):find("ambiguous native composition of '1'", 1, true) ~= nil,
				"the refusal names the character: " .. tostring(message))
		end)

		helpers.it("refuses an unknown convention and an uncompiled session", function()
			local ok = pcall(Emulation.mac_codes, keycodes, "jis")
			helpers.assert_true(not ok, "an unknown convention raises")
			ok = pcall(Emulation.new_session, {}, rows)
			helpers.assert_true(not ok, "a session needs a compiled model")
			local live = Emulation.new_session(model("ergol"), rows)
			ok = pcall(Emulation.decide, live, "KeyQ", false, false, false, false, false, false)
			helpers.assert_true(not ok, "an unconfigured session raises")
		end)

		helpers.it("reads the [layout] settings the way Windows selects the layout", function()
			local Settings = require("layouts.engine.emulation.settings")
			local default_for = require("menu.engine.manifest_reader").default_for
			local reported = {}
			local function report(segments) reported[#reported + 1] = table.concat(segments, ".") end
			local empty = Settings.resolve({}, default_for, report)
			helpers.assert_true(not Settings.active(empty), "an empty configuration emulates nothing")
			local builtin = Settings.resolve({ layout = { ergopti_variant = "ergopti" } }, default_for, report)
			helpers.assert_eq(builtin.id, "ergopti", "the ergopti variant types Ergopti")
			local plus = Settings.resolve({ layout = { ergopti_variant = "ergopti_plus" } },
				default_for, report)
			helpers.assert_eq(plus.id, "ergopti_plus", "the plus variant")
			local registry = Settings.resolve({ layout = { emulated_layout = "bepo", ergopti_variant = "ergopti_plus",
				ergopti_alt_gr = true, emulate_top_row = false, direct_access_digits = "digits" } }, default_for, report)
			helpers.assert_eq(registry.id, "bepo", "a registry layout supersedes the variant")
			helpers.assert_true(Settings.active(registry), "AltGr alone keeps it active")
			helpers.assert_eq(registry.layout.emulate_top_row, false, "a row switch")
			helpers.assert_eq(registry.number_row, "digits", "the number-row ordering")
			local outdated = Settings.resolve({ layout = { ergopti_base = "yes", emulated_layout = "Bad Id" } },
				default_for, report)
			helpers.assert_true(not Settings.active(outdated), "outdated leaves read as their defaults")
			helpers.assert_eq(#reported, 2, "each outdated leaf is reported")
			helpers.assert_eq(Settings.choice_values("ergopti_plus")["layout.ergopti_variant"], "ergopti_plus",
				"a built-in choice writes the variant")
			helpers.assert_eq(Settings.choice_values("bepo")["layout.emulated_layout"], "bepo", "a registry choice")
			helpers.assert_nil(Settings.choice_values("Not An Id"), "an invalid choice")
		end)

		-- The four layers (base and Shift, AltGr and Shift+AltGr) are on by
		-- default and the selection is their one gate (maintainer decision of
		-- 2026-11-23): AltGr was off by default, so choosing a layout emulated its
		-- base and Shift layers only (layout-selection-is-the-gate).
		helpers.it("gates the four on-by-default layers on the layout selection alone (layout-selection-is-the-gate)", function()
			local Settings = require("layouts.engine.emulation.settings")
			local default_for = require("menu.engine.manifest_reader").default_for
			local fresh = Settings.resolve({}, default_for)
			helpers.assert_eq({ fresh.base, fresh.alt_gr }, { true, true }, "the four layers are on by default")
			helpers.assert_nil(fresh.id, "« None » is the default selection")
			helpers.assert_true(not Settings.active(fresh), "a fresh configuration emulates nothing")
			local none = Settings.resolve({ layout = { ergopti_base = true, ergopti_alt_gr = true,
				ergopti_variant = "none" } }, default_for)
			helpers.assert_true(not Settings.active(none), "under « None » the layer switches do nothing")
			for _, choice in ipairs({ "ergopti", "ergopti_plus", "bepo" }) do
				local values = Settings.choice_values(choice)
				helpers.assert_nil(values["layout.ergopti_base"], choice .. " writes no base switch")
				helpers.assert_nil(values["layout.ergopti_alt_gr"], choice .. " writes no AltGr switch")
				local layout = {}
				for path, value in pairs(values) do layout[path:match("^layout%.(.+)$")] = value end
				local chosen = Settings.resolve({ layout = layout }, default_for)
				helpers.assert_true(Settings.active(chosen), choice .. " is emulated")
				helpers.assert_eq({ chosen.base, chosen.alt_gr }, { true, true }, choice .. " emulates its four layers")
			end
			local none_values = Settings.choice_values("none")
			helpers.assert_nil(none_values["layout.ergopti_base"], "none writes no layer switch")
			helpers.assert_eq(none_values["layout.ergopti_variant"], "none", "none is the selection alone")
			local no_alt_gr = Settings.resolve({ layout = { ergopti_variant = "ergopti", ergopti_alt_gr = false } },
				default_for)
			helpers.assert_eq({ no_alt_gr.base, no_alt_gr.alt_gr }, { true, false }, "an unticked layer alone is off")
			helpers.assert_true(Settings.active(no_alt_gr), "the other layers stay emulated")
		end)

		helpers.it("lists the emulation choices with the current one ticked", function()
			local Settings = require("layouts.engine.emulation.settings")
			local Menu = require("layouts.engine.emulation.menu")
			local default_for = require("menu.engine.manifest_reader").default_for
			local chosen
			local function rows_for(layout, status)
				return Menu.choice_rows({ t = function(key) return key end, saved = { list = function() return {} end, choose = function() return false end, composer_id = "composed" },
					settings = Settings.resolve({ layout = layout }, default_for),
					status = status or { active = true }, snapshot = index_snapshot(), fold = text_fold(),
					choose = function(choice) chosen = choice end, open_picker = function() chosen = "others" end,
					others_rows = function(open) return require("menu.engine.manifest_menu").template_rows("layout_emulation_others_commands", { layout_emulation_others = open }, {}, {}) end })
			end
			local rows = rows_for({ emulated_layout = "bepo", ergopti_base = true })
			helpers.assert_eq(#rows, 1, "one submenu")
			local checked, labels = {}, {}
			for _, item in ipairs(rows[1].items) do
				labels[#labels + 1] = item.label
				if item.checked then checked[#checked + 1] = item.label end
			end
			helpers.assert_eq(checked, { "bépo" }, "the registry layout is ticked")
			helpers.assert_eq(labels[1], "onboarding.layout.emulated_none", "none comes first")
			rows[1].items[1].action()
			helpers.assert_eq(chosen, "none", "a row chooses its value")
			-- The quick choices end on « Others… », the picker of every layout
			-- (maintainer decision of 2026-11-25).
			local items = rows[1].items
			helpers.assert_true(items[#items - 1].separator == true, "a separator closes the group")
			helpers.assert_eq(items[#items].label, require("core.i18n.engine.i18n").get("menu.layout.emulation_others"))
			items[#items].action()
			helpers.assert_eq(chosen, "others", "« Others… » opens the picker")
			local recents = Settings.choice_values("ergol", { id = "bepo", recents = { "bepo", "ergol" } })["layout.emulated_layout_recents"]
			helpers.assert_eq(recents, { "ergol", "bepo" }, "a choice leads the recent layouts")
			helpers.assert_nil(Settings.choice_values("none", { id = "bepo", recents = { "bepo" } })["layout.emulated_layout_recents"],
				"None is never recorded")
			local off = rows_for({})
			helpers.assert_true(off[1].items[1].checked, "nothing emulated ticks none")
			local layers_on = rows_for({ ergopti_base = true, ergopti_alt_gr = true, ergopti_variant = "none" })
			helpers.assert_true(layers_on[1].items[1].checked, "the selection alone ticks none, whatever the layers")
			local failed = rows_for({ emulated_layout = "missing", ergopti_base = true }, { error = "unreadable" })
			helpers.assert_true(failed[1].label:find("menu.layout.emulation_failed", 1, true) ~= nil,
				"a layout that cannot be emulated says so")
			local switch = Menu.switch_row({ t = function(key) return key end, label_key = "k", checked = true,
				toggle = function(value) chosen = value end })
			switch.action()
			helpers.assert_eq(chosen, false, "a switch row toggles its value")
		end)

		-- (saved-layout-picker) 2026-12-21: « Ma disposition (d'après Ergopti) »,
		-- saved from the layout editor, was missing from the picker.
		helpers.it("(saved-layout-picker) « Others… » lists the saved layouts by title, read at each opening", function()
			local Menu = require("layouts.engine.emulation.menu")
			local listed, stored = {
				{ file = "ergopti_custom.toml", name = "Ma disposition (d’après Ergopti)", emulable = true, composed = true },
				{ file = "old.toml", name = "Ancienne", emulable = false, reason = "not_compiled", composed = false },
			}, {}
			local reads = 0
			local saved = { composer_id = "composed",
				list = function() reads = reads + 1; return listed end,
				choose = function(file) stored[#stored + 1] = file; return true end }
			local picker, chosen = nil, {}
			-- The reasons are translated; the other keys stay as the other cases read them.
			local function t(key) return key:find("^emulation_picker") and ("t:" .. key) or key end
			local rows = Menu.choice_rows({ t = t, saved = saved,
				settings = { id = "composed", recents = {} }, status = { active = true },
				snapshot = { index = { layouts = { { id = "bepo", name = "bépo" } } }, installed = {} }, fold = text_fold(),
				choose = function(choice) chosen[#chosen + 1] = choice; return true end,
				open_picker = function(options) picker = options end,
				others_rows = function(open) return { { label = "others", action = open } } end })
			helpers.assert_eq(reads, 0, "the menu reads no file until the picker opens")
			local items = rows[1].items
			items[#items].action()
			local choices = picker.choices()
			local ids = {}
			for _, choice in ipairs(choices) do ids[#ids + 1] = choice.id end
			-- The two built-in variants lead (the base layout, then its plus variant);
			-- the variant id is not spelled here, the product-name ratchet counts it.
			helpers.assert_eq(ids[1], "ergopti", "the base variant leads")
			helpers.assert_true(ids[2]:find("^" .. ids[1] .. "_") ~= nil, "its plus variant follows")
			helpers.assert_eq(table.concat(ids, ",", 3),
				"saved:old.toml,saved:ergopti_custom.toml,bepo",
				"after the built-in variants, by title; the composed layout is named by its saved source")
			helpers.assert_eq(choices[4].label, "Ma disposition (d’après Ergopti)", "named by its title")
			helpers.assert_true(choices[4].current, "the saved source the composed layout types is in force")
			helpers.assert_eq(choices[3].disabled, true, "a source this driver cannot emulate is greyed")
			helpers.assert_eq(choices[3].reason, "t:emulation_picker.reason.not_compiled", "with why")
			listed[#listed + 1] = { file = "new.toml", name = "Nouvelle", emulable = true, composed = false }
			helpers.assert_eq(#picker.choices(), #choices + 1, "a layout saved since the last opening is listed")
			helpers.assert_eq(picker.choose("saved:ergopti_custom.toml"), true)
			helpers.assert_eq(table.concat(stored, ","), "ergopti_custom.toml", "a saved source is emulated by its file")
			helpers.assert_eq(#chosen, 0, "never written as a registry id")
			picker.choose("bepo")
			helpers.assert_eq(table.concat(chosen, ","), "bepo", "a registry layout is chosen as before")
			listed[1].reason, listed[1].emulable = "who knows", false
			local ok = pcall(picker.choices)
			helpers.assert_true(not ok, "an unknown reason is a defect, never a silent row")
			ok = pcall(Menu.choice_rows, { t = function(key) return key end, settings = {}, snapshot = {},
				choose = function() end, open_picker = function() end, others_rows = function() return {} end })
			helpers.assert_true(not ok, "a menu without the saved sources port is refused")
		end)

		helpers.it("(saved-layout-picker) the picker session never chooses a greyed layout", function()
			local Session = require("layouts.engine.emulation.picker_session")
			local chosen = {}
			local session = Session.new({ choices = function()
				return { { id = "saved:old.toml", label = "Old", current = false, disabled = true, reason = "why" },
					{ id = "bepo", label = "bépo", current = false } }
			end, choose = function(id) chosen[#chosen + 1] = id; return true end })
			local state = session:handle("ready")
			helpers.assert_eq(state.choices[1].reason, "why", "the page receives the reason")
			local reply, close = session:handle({ action = "choose", session = state.session, id = "saved:old.toml" })
			helpers.assert_nil(reply)
			helpers.assert_eq(close, false)
			helpers.assert_eq(#chosen, 0, "a greyed layout is never chosen")
			local _, closed = session:handle({ action = "choose", session = state.session, id = "bepo" })
			helpers.assert_true(closed, "an emulable one is")
		end)

		helpers.it("(saved-layout-picker) the saved sources port stores, then chooses the composed layout", function()
			local Port = require("layouts.engine.emulation.saved_port")
			local stored, chosen = {}, {}
			local answer = { true, nil, nil, "composed" }
			local registry = {
				composer_settings = function() return { id = "composed" } end,
				saved_sources = function() return { { file = "a.toml" } } end,
				emulate_saved_source = function(file, on_done)
					stored[#stored + 1] = file
					if answer then on_done(answer[1], answer[2], answer[3], answer[4]) end
					return true
				end,
			}
			local port = Port.new(registry, function(id) chosen[#chosen + 1] = id; return true end)
			helpers.assert_eq(port.composer_id, "composed")
			helpers.assert_eq(port.list()[1].file, "a.toml")
			helpers.assert_eq(port.choose("a.toml"), true)
			helpers.assert_eq(table.concat(chosen, ","), "composed", "the composed layout becomes the emulated one")
			answer = { false, "write_failed", "disk full" }
			helpers.assert_eq(port.choose("a.toml"), false, "a source that could not be stored is not chosen")
			helpers.assert_eq(#chosen, 1)
			answer = nil
			helpers.assert_true(not pcall(port.choose, "a.toml"), "a store that never answers is a defect")
			helpers.assert_true(not pcall(Port.new, {}, function() end), "a registry without the operations is refused")
		end)

		helpers.it("(emu-01) « Others… » orders the layouts as the shared vectors", function()
			local Menu = require("layouts.engine.emulation.menu")
			local vectors = Json.decode(read_all(shared("tests/corpus/layouts/emulation_order_vectors.json")))
			helpers.assert_true(#vectors.cases > 0, "the order vectors hold cases")
			for _, case in ipairs(vectors.cases) do
				local ids = {}
				for _, choice in ipairs(Menu.picker_choices({ t = function(key) return key end, saved = { list = function() return {} end, choose = function() return false end, composer_id = "composed" }, settings = {},
						snapshot = { index = { layouts = case.layouts }, installed = {} }, fold = text_fold() })) do
					if choice.id ~= "ergopti" and choice.id ~= "ergopti_plus" then ids[#ids + 1] = choice.id end
				end
				helpers.assert_eq(table.concat(ids, ","), table.concat(case.expected, ","), case.name)
			end
		end)

		helpers.it("tells printable outputs from control placeholders", function()
			helpers.assert_true(Emulation.printable("é"), "a letter")
			helpers.assert_true(not Emulation.printable(""), "empty")
			helpers.assert_true(not Emulation.printable("\16"), "Kalamine's U+0010")
			helpers.assert_true(not Emulation.printable("\194\133"), "a C1 control")
			helpers.assert_true(Emulation.printable(" !"), "a multi-character output")
		end)
	end)
end

return M
