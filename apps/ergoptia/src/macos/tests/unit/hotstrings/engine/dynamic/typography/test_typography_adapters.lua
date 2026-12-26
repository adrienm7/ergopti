--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_adapters.lua

--- ==============================================================================
--- MODULE: Typography Output And Settings
--- DESCRIPTION:
--- What the macOS side of typography gives the shared layer, how an edit
--- reaches the screen, the buffer and the Backspace record, and which settings
--- are accepted, refused or defaulted.
--- ==============================================================================

local helpers = require("tests.helpers")

local function output_world()
	local w = { held = {}, replaced = {}, sent = {} }
	package.loaded["hotstrings.engine.expander.utils"] = { emit_text = function(text) return "typed " .. text end }
	package.loaded["ai.engine.api.context"] = {
		replace_tail = function(state, count, text) w.context = { state, count, text } end }
	package.loaded["platform.input.text_sender"] = { focusedAppIdentity = function() return "bundle", "Editor" end }
	package.loaded["hotstrings.engine.dynamic.typography.layer"] = {
		forget = function() w.forgotten = (w.forgotten or 0) + 1 end,
		typed = function(chars, ports) w.chars, w.ports = chars, ports return w.edit end,
		hold = function(buffer) w.held[#w.held + 1] = buffer end,
	}
	package.loaded["hotstrings.engine.dynamic.typography.typography_output"] = nil
	w.Output = require("hotstrings.engine.dynamic.typography.typography_output")
	--- Sends an edit and records what the expander was asked.
	function w.send(state, edit, chars, applied)
		return w.Output.send(state, {
			replace = function(deletes, emit, buffer_action, ...)
				w.replaced = { deletes = deletes, emit = emit, buffer_action = buffer_action, rest = table.pack(...) }
				if applied == false or applied == "yes" then return applied end
				w.emitted = emit()
				buffer_action()
				return true
			end,
			remember_undo = function(...) w.undo = table.pack(...) end,
		}, edit, chars)
	end
	return w
end

helpers.describe("typography output: asking the layer (typography-output-try)", function()
	helpers.it("describes what precedes the character (typography-output-try)", function()
		local w = output_world()
		w.edit = { "edit" }
		local state = { buffer = "ab é", start_is_word_boundary = true }
		local got
		helpers.assert_eq(w.Output.try(state, "é", function(edit, chars) got = { edit, chars } return "consumed" end),
			"consumed")
		helpers.assert_eq(got[1], w.edit)
		helpers.assert_eq(got[2], "é")
		helpers.assert_eq(w.chars, "é")
		helpers.assert_eq(w.ports.before(), "ab ")
		helpers.assert_eq(w.ports.before_is_empty, false)
		helpers.assert_eq(w.ports.start_known, true)
		helpers.assert_eq(w.ports.application(), "Editor")
		state.buffer, state.start_is_word_boundary = "é", "yes"
		w.Output.try(state, "é", function() end)
		helpers.assert_eq(w.ports.before_is_empty, true)
		helpers.assert_eq(w.ports.start_known, false)
		state.buffer = ""
		w.Output.try(state, "é", function() end)
		helpers.assert_eq(w.ports.before_is_empty, true)
	end)

	helpers.it("sends nothing without an edit, and forgets in a quiet field (typography-output-try)", function()
		local w = output_world()
		local function never() error("nothing to send") end
		helpers.assert_eq(w.Output.try({ buffer = "a" }, "a", never), false)
		w.edit = { "e" }
		w.chars = nil
		helpers.assert_eq(w.Output.try({ buffer = "a" }, "a", never, true), false)
		helpers.assert_eq(w.forgotten, 1)
		helpers.assert_eq(w.chars, nil, "a password field is not shown to the layer")
	end)
end)

helpers.describe("typography output: sending an edit (typography-output-send)", function()
	local function edit(extra)
		local e = { erase = "é \"", insert = "é «", undoable = true }
		for key, value in pairs(extra or {}) do e[key] = value end
		return e
	end

	helpers.it("replaces what is on screen, the held character excepted (typography-output-send)", function()
		local w = output_world()
		local state = { buffer = "x é \"", start_is_word_boundary = false, llm_context_text = "ctx",
			undoable = { buffer_after = "kept" } }
		helpers.assert_eq(w.send(state, edit(), "\""), true)
		helpers.assert_eq(w.replaced.deletes, 2)
		local rest = w.replaced.rest
		helpers.assert_eq(rest[1], false)
		helpers.assert_eq(rest[2], false)
		helpers.assert_eq(rest[3], "hotstring")
		helpers.assert_eq(rest[4], "typography")
		helpers.assert_eq(rest[5], false)
		helpers.assert_eq(w.emitted, "typed é «")
		helpers.assert_eq(state.buffer, "x é «")
		helpers.assert_eq(w.context[1], state)
		helpers.assert_eq(w.context[2], 3, "the erased text and the held character")
		helpers.assert_eq(w.context[3], "é «")
		local undo = w.undo
		helpers.assert_eq(undo.n, 8)
		helpers.assert_eq(undo[1], true)
		helpers.assert_eq(undo[2], "é \"")
		helpers.assert_eq(undo[3], "é «")
		helpers.assert_eq(undo[4], nil)
		helpers.assert_eq(undo[5], false)
		helpers.assert_eq(undo[6], true)
		helpers.assert_eq(undo[7], "x ")
		helpers.assert_eq(undo[8], false)
		helpers.assert_eq(#w.held, 0)
		helpers.assert_eq(state.undoable.buffer_after, "kept")
	end)

	helpers.it("keeps only what the buffer held before the edit (typography-output-send)", function()
		local w = output_world()
		local state = { buffer = "\"" }
		helpers.assert_eq(w.send(state, edit(), "\""), true)
		helpers.assert_eq(state.buffer, "é «", "the edit reaches further back than the buffer")
		helpers.assert_eq(w.context, nil, "no AI context to keep in step")
	end)

	helpers.it("changes nothing when the replacement is refused (typography-output-send)", function()
		for _, applied in ipairs({ false, "yes" }) do
			local w = output_world()
			local state = { buffer = "x é \"" }
			helpers.assert_eq(w.send(state, edit({ opens_word = true }), "\"", applied), false)
			helpers.assert_eq(state.buffer, "x é \"")
			helpers.assert_eq(w.undo, nil)
			helpers.assert_eq(#w.held, 0)
		end
	end)

	helpers.it("starts a new word after an edit that opens one (typography-output-send)", function()
		local w = output_world()
		local state = { buffer = "x é \"", start_is_word_boundary = false, start_is_line_start = true,
			undoable = { buffer_after = "kept" } }
		helpers.assert_eq(w.send(state, edit({ opens_word = true }), "\""), true)
		helpers.assert_eq(w.held[1], "x é «")
		helpers.assert_eq(state.buffer, "")
		helpers.assert_eq(state.start_is_word_boundary, true)
		helpers.assert_eq(state.start_is_line_start, false)
		helpers.assert_eq(state.undoable.buffer_after, "")
		local other = output_world()
		local bare = { buffer = "\"" }
		helpers.assert_eq(other.send(bare, edit({ opens_word = true }), "\""), true)
		helpers.assert_eq(bare.undoable, nil)
	end)
end)

helpers.describe("typography settings (typography-settings)", function()
	local function world()
		local w = { inits = {}, errors = {} }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, format, ...) w.errors[#w.errors + 1] = string.format(format, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["hotstrings.engine.dynamic.typography.layer"] = {
			SWITCHES = { "quotes", "spaces" },
			init = function(ports) w.inits[#w.inits + 1] = ports end,
			configure = function(settings) w.configured = settings return "configured" end,
			_reset_for_tests = function() w.layer_reset = true end,
		}
		package.loaded["menu.engine.manifest_reader"] = {
			default_for = function(key)
				if key == "hotstrings.typography.language" then return "fr" end
				return key == "hotstrings.typography.quotes"
			end,
			find_entry_by_path = function(path)
				if path == "hotstrings.typography.language" then return { enum_values = { "fr", "en" } } end
			end,
		}
		package.loaded["core.fs.engine.paths"] = { shared = function(path) return "/shared/" .. path end }
		package.loaded["core.fs.adapters.file_system"] = { read = function(path) return "read " .. path end }
		package.loaded["hotstrings.engine.dynamic.typography.typography_settings"] = nil
		w.Settings = require("hotstrings.engine.dynamic.typography.typography_settings")
		return w
	end

	helpers.it("lists the switches then the language, with their menu fields (typography-settings)", function()
		local S = world().Settings
		helpers.assert_eq(table.concat(S.LEAVES, ","), "quotes,spaces,language")
		helpers.assert_eq(S.field("quotes"), "typography_quotes")
		helpers.assert_eq(table.concat(S.languages(), ","), "fr,en")
		local of = S.of_state({ typography_quotes = false, typography_language = "en", other = 1 })
		helpers.assert_eq(of.quotes, false)
		helpers.assert_eq(of.spaces, nil)
		helpers.assert_eq(of.language, "en")
		helpers.assert_eq(of.other, nil)
	end)

	helpers.it("defaults absent leaves and publishes them to the layer once set up (typography-settings)", function()
		local w = world()
		helpers.assert_eq(w.Settings.publish({ spaces = true }), "configured")
		helpers.assert_eq(w.configured.quotes, true)
		helpers.assert_eq(w.configured.spaces, true)
		helpers.assert_eq(w.configured.language, "fr")
		helpers.assert_eq(w.Settings.current(), w.configured)
		w.Settings.publish({ quotes = false, language = "en" })
		helpers.assert_eq(w.configured.quotes, false, "false is a value, not an absent one")
		helpers.assert_eq(w.configured.language, "en")
		helpers.assert_eq(#w.inits, 1)
		helpers.assert_eq(w.inits[1].platform, "macos")
		helpers.assert_eq(w.inits[1].read_shared("x.json"), "read /shared/x.json")
	end)

	helpers.it("refuses a malformed leaf and keeps the settings in force (typography-settings)", function()
		local w = world()
		helpers.assert_eq(w.Settings.current().language, "fr")
		local before = w.Settings.current()
		for _, raw in ipairs({ { language = true }, { quotes = "yes" }, { spaces = 1 } }) do
			helpers.assert_eq(w.Settings.publish(raw), false)
			helpers.assert_eq(w.Settings.current(), before)
		end
		helpers.assert_eq(#w.inits, 0)
		helpers.assert_eq(w.configured, nil)
		helpers.assert_true(w.errors[1]:find("language must be a string", 1, true) ~= nil, w.errors[1])
		helpers.assert_true(w.errors[2]:find("quotes must be a boolean", 1, true) ~= nil, w.errors[2])
	end)

	helpers.it("forgets everything for a test (typography-settings)", function()
		local w = world()
		w.Settings.publish({ language = "en" })
		w.Settings._reset_for_tests()
		helpers.assert_eq(w.layer_reset, true)
		helpers.assert_eq(w.Settings.current().language, "fr")
		w.Settings.publish({})
		helpers.assert_eq(#w.inits, 2)
	end)
end)
