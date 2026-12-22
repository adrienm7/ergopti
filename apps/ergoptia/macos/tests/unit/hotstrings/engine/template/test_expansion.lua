--- tests/unit/hotstrings/engine/template/test_expansion.lua

--- ==============================================================================
--- MODULE: Template Expansion (macOS)
--- DESCRIPTION:
--- Runs the hotstring output templates end to end through the real registry
--- and the real expander (try_auto_expand, try_terminator_expand) with a
--- virtual screen as the sink: the loader admits or refuses the entry, the
--- trigger is erased and the operations typed as one replacement, a refusal
--- leaves the trigger as typed, a template that reads the desktop slowly keeps
--- the trigger on screen until its values arrive, and a template is final, never
--- a cascade link and never undone by a Backspace.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.template_fixture")

local OWNED = {
	"hotstrings.engine.expander.registry",
	"hotstrings.engine.expander.registry_groups",
	"hotstrings.engine.expander.registry_index",
	"hotstrings.engine.expander.expander",
	"hotstrings.engine.expander.state",
}

--- Builds the registry, the expander and the executor over a virtual screen.
--- @param options table|nil Fixture options (desktop, secure, counters, fence).
--- @return table world { state, expander, registry, fixture, screen = fn() -> text, press = fn(ch) -> consumed, deletes }
local function world(options)
	local fixture = Fixture.build(helpers, options)
	package.loaded["core.ui.ui.tooltip"] = { hide = function() end, hide_forced = function() end }
	package.loaded["metrics.engine"] = {
		notify_synthetic = function() end, set_buffer = function() end, log_hotstring = function() end,
		log_private_hotstring = function(trigger, text)
			fixture.private_logged = (fixture.private_logged or "") .. trigger .. "=" .. text .. ";"
		end,
	}
	for name in pairs(package.loaded) do
		if type(name) == "string" and (helpers.in_module_family(name, "hotstrings.engine.expander", true)) then
			package.loaded[name] = nil
		end
	end
	package.loaded["core.text.engine.utils"] = nil
	package.loaded["core.text.engine.utils_core"] = nil
	local State = require("hotstrings.engine.expander.state")
	local Registry = require("hotstrings.engine.expander.registry")
	local Expander = require("hotstrings.engine.expander.expander")
	require("hotstrings.engine.template.runtime").install(fixture.executor)
	local state = State.new({ trigger_char = "\xe2\x98\x85", expansion_delay = 0.4 }, {})
	Registry.init(state)
	Expander.init(state, Registry, {
		update_preview = function() end, get_llm_enabled = function() return false end, start_timer = function() end,
	})
	state.start_is_word_boundary = true
	state.CASCADE_MAX_ARROWS = 3
	state.last_key_time = 100

	local view = { screen = "", replacements = {}, kept = {} }
	local utils = require("hotstrings.engine.expander.utils")
	utils.emit_text = function(text)
		view.screen = view.screen .. text
		view.kept[#view.kept + 1] = text
		return require("core.text.engine.utils").utf8_len(text), text, text, 0
	end
	utils.is_secure_field = function() return false end
	Expander.perform_text_replacement = function(deletes, emit_action, buffer_action, is_final, _ignored, _source,
		_variant, is_private, terminator_spec)
		local before = #fixture.batches
		local chars = require("core.text.engine.utils").utf8_len(view.screen)
		local keep = chars - deletes
		view.screen = view.screen:sub(1, utf8.offset(view.screen, keep + 1) and utf8.offset(view.screen, keep + 1) - 1 or #view.screen)
		emit_action()
		buffer_action()
		if is_final then state.suppress_rescan() end
		local typed = {}
		for index = before + 1, #fixture.batches do
			for _, token in ipairs(fixture.batches[index]) do
				if token.kind == "text" then typed[#typed + 1] = token.value end
			end
		end
		view.screen = view.screen .. table.concat(typed) .. (terminator_spec and terminator_spec.chars or "")
		view.replacements[#view.replacements + 1] = { deletes = deletes, private = is_private }
		return true
	end

	local function add(trigger, output, flags)
		flags = flags or {}
		local admitted, refusal = require("hotstrings.engine.template.entry").admit(fixture.engine,
			{ output = output, template = true, alternatives = flags.alternatives, pick = flags.pick },
			{ os = "macos", executor = true })
		assert(admitted, "template does not compile: " .. tostring(refusal and refusal.reason))
		local compiled = admitted.template
		state.current_group = "group_" .. trigger
		Registry.add(trigger, output, {
			template = compiled, auto_expand = flags.auto == true, is_word = false, is_case_sensitive = true,
			is_case_sensitive_strict = true, final_result = flags.final,
		})
		Registry.sort_mappings()
	end
	local function add_plain(trigger, output, auto)
		state.current_group = "plain_" .. trigger
		Registry.add(trigger, output, { auto_expand = auto == true, is_case_sensitive = true,
			is_case_sensitive_strict = true })
		Registry.sort_mappings()
	end

	--- One keystroke in the order of the tap: end-character entries, then immediate ones.
	local function press(ch)
		state.last_key_time = state.last_key_time + 1
		local previous = state.buffer:sub(-1)
		state.buffer = state.buffer .. ch
		local fired = false
		if Registry.is_terminator(ch) and previous ~= "" then
			for _, m in ipairs(Registry.mappings_for_tail(previous) or {}) do
				if not m.auto then
					fired = Expander.try_terminator_expand(m, ch, 1, false)
					if fired then break end
				end
			end
		end
		if not fired then
			for _, m in ipairs(Registry.mappings_for_tail(ch) or {}) do
				if m.auto then
					fired = Expander.try_auto_expand(m, 1, false)
					if fired then break end
				end
			end
		end
		if not fired then view.screen = view.screen .. ch end
		return fired
	end
	local function type_text(text)
		for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do press(ch) end
	end
	local catalogue_terminator = Registry.is_terminator
	Registry.is_terminator = function(char) return char == " " or catalogue_terminator(char) end
	return { state = state, expander = Expander, registry = Registry, fixture = fixture, view = view, add = add,
		add_plain = add_plain, press = press, type_text = type_text }
end

local function logged(fixture, level)
	local parts = {}
	for _, line in ipairs(fixture.lines) do if line.level == level then parts[#parts + 1] = line.text end end
	return table.concat(parts, "\n")
end

helpers.describe("macOS template expansion: the entry in the registry (template-expansion)", function()
	helpers.it("keeps the output as written, final, with its compiled template (template-expansion)", function()
		local w = world()
		w.add("tpl", "{date}{key:cmd+a}", { auto = true })
		local mapping = w.state.mappings[1]
		helpers.assert_eq(mapping.repl, "{date}{key:cmd+a}", "the braces are the template's, never output tokens")
		helpers.assert_eq(mapping.plain_repl, "{date}{key:cmd+a}")
		helpers.assert_eq(mapping.final_result, true)
		helpers.assert_true(type(mapping.template) == "table" and mapping.template.ok, "the compiled template rides on the mapping")
	end)

	helpers.it("refuses at load a key macOS cannot press and logs the reason once without the output (template-expansion)", function()
		local w = world()
		package.loaded["hotstrings.engine.template.runtime"] = nil
		local Runtime = require("hotstrings.engine.template.runtime")
		local ok, refusal = Runtime.admit(w.fixture.compile("secret{key:f23}"))
		helpers.assert_eq(ok, false)
		helpers.assert_eq(refusal.reason, "unsupported_key")
		local several = { ok = true, results = { w.fixture.compile("a"), w.fixture.compile("{key:f23}") } }
		helpers.assert_eq((Runtime.admit(several)), false, "a key of any result is found")
		helpers.assert_eq((Runtime.admit({ ok = true, results = { w.fixture.compile("a") } })), true)
	end)
end)

helpers.describe("macOS template expansion: through the expander (template-expansion)", function()
	helpers.it("types one of two results, then the other, in random mode (template-expansion)", function()
		local w = world()
		w.add("hey", "Hello", { auto = true, alternatives = { "Hi" }, pick = "random" })
		local seen = {}
		for turn = 1, 4 do
			w.view.screen = ""
			w.type_text("hey")
			w.fixture.timer.run_all()
			seen[turn] = w.view.screen
		end
		helpers.assert_true(seen[1] == "Hello" or seen[1] == "Hi", "one of the results: " .. seen[1])
		helpers.assert_eq(seen[2], seen[1] == "Hello" and "Hi" or "Hello", "never the same twice in a row")
		helpers.assert_eq(seen[3], seen[1])
		helpers.assert_eq(seen[4], seen[2])
	end)

	helpers.it("types the sheet link from the clipboard, replacing the trigger as one transaction (template-expansion)", function()
		local w = world({ desktop = { clipboard_text = function() return "https://docs.google.com/spreadsheets/d/1AbC/edit" end } })
		w.add("@sheet", "https://docs.google.com/spreadsheets/d/{clipboard|between:/d/,/}/", { auto = true })
		w.type_text("see @sheet")
		w.fixture.timer.run_all()
		helpers.assert_eq(w.view.screen, "see https://docs.google.com/spreadsheets/d/1AbC/")
		helpers.assert_eq(w.view.replacements[1].deletes, 5, "the held last key was never on screen")
		helpers.assert_eq(w.view.replacements[1].private, true, "a clipboard value is private for the logs and statistics")
		helpers.assert_eq(w.state.buffer, "", "the buffer is reset like an action entry")
		helpers.assert_true(w.fixture.private_logged:find("@sheet=;", 1, true) ~= nil, "no text reaches the statistics")
	end)

	helpers.it("a date template is not private and survives the end-character path (template-expansion)", function()
		local w = world()
		w.add("td", "{date:YYYY-MM-DD}", {})
		w.type_text("x td ")
		w.fixture.timer.run_all()
		helpers.assert_eq(w.view.screen, "x 2026-12-01 ", "a text-only template lets its end character follow")
		helpers.assert_eq(w.view.replacements[1].private, false)
	end)

	helpers.it("a template that presses keys consumes the end character (template-expansion)", function()
		local w = world()
		w.add("sig", "Best,{enter}Ada{cursor}", {})
		w.type_text("sig ")
		w.fixture.timer.run_all()
		helpers.assert_eq(w.view.screen, "Best,Ada", "no space lands where the caret ended")
		helpers.assert_eq(Fixture.describe_tokens(w.fixture.batches[1]), "text:Best,|key:return|text:Ada")
	end)

	helpers.it("types the key sequence of the worked example (template-expansion)", function()
		local w = world()
		w.add("bj", "bonjour, ça va{key:ctrl+a}{key:ctrl+x}{key:ctrl+v}", { auto = true })
		w.type_text("bj")
		w.fixture.timer.run_all()
		helpers.assert_eq(Fixture.describe_tokens(w.fixture.batches[1]),
			"text:bonjour, ça va|chord:ctrl+a|chord:ctrl+x|chord:ctrl+v")
	end)

	helpers.it("a refusal leaves the trigger as typed and logs one WARNING with the name only (template-expansion)", function()
		local w = world({ desktop = { clipboard_text = function() return "hunter2" end,
			clipboard_holder = function() return "keymap_output" end } })
		w.add("@sheet", "{clipboard}", { auto = true })
		w.type_text("@sheet")
		w.fixture.timer.run_all()
		helpers.assert_eq(w.view.screen, "@sheet", "the trigger stays")
		helpers.assert_eq(#w.view.replacements, 0, "nothing was erased or typed")
		helpers.assert_eq(#w.fixture.batches, 0)
		local warnings = logged(w.fixture, "warn")
		helpers.assert_true(warnings:find("provider_unavailable (clipboard)", 1, true) ~= nil, warnings)
		helpers.assert_true(warnings:find("hunter2", 1, true) == nil)
	end)

	helpers.it("never runs in a secure field and calls no provider (template-expansion)", function()
		local asked = 0
		local w = world({ secure = true, desktop = { clipboard_text = function() asked = asked + 1 return "x" end } })
		w.add("@sheet", "{clipboard}", { auto = true })
		w.type_text("@sheet")
		helpers.assert_eq(w.view.screen, "@sheet")
		helpers.assert_eq(asked, 0)
	end)

	helpers.it("is final, never a cascade link, and never undone by a Backspace (template-expansion)", function()
		local w = world({ desktop = { clipboard_text = function() return "v" end } })
		w.add("@v", "@v{clipboard}", { auto = true })
		w.add_plain("zz", "@v", true)
		w.type_text("zz")
		helpers.assert_eq(w.view.screen, "@v", "zz expanded, the chain did not run the template")
		helpers.assert_nil(w.state.undoable, "no Backspace undo record is kept for a template")
	end)

	helpers.it("counts across expansions and commits only after the sequence ran (template-expansion)", function()
		local w = world({ counters = { ticket = 41 } })
		w.add("tk", "#{counter:ticket}", { auto = true })
		w.type_text("tk")
		helpers.assert_eq(w.view.screen, "#42")
		helpers.assert_eq(w.fixture.counters.next_value("ticket"), 42, "not yet persisted inside the key callback")
		w.fixture.timer.run_all()
		helpers.assert_eq(w.fixture.counters.next_value("ticket"), 43)
		w.type_text(" tk")
		w.fixture.timer.run_all()
		helpers.assert_eq(w.view.screen, "#42 #43")
	end)
end)

helpers.describe("macOS template expansion: slow providers keep the trigger on screen (template-expansion)", function()
	helpers.it("types the trigger back, then erases it and types the address once it is known (template-expansion)", function()
		local answer
		local w = world({ desktop = { run_osascript = function(_, done) answer = done return function() end end } })
		w.add("@dom", "{url|between://,/}", { auto = true })
		w.type_text("a @dom")
		helpers.assert_eq(w.view.screen, "a @dom", "the held key was typed back while the address is fetched")
		helpers.assert_eq(w.view.kept[#w.view.kept], "m")
		w.fixture.timer.run_all(1)
		answer(true, "https://www.example.com/p", "")
		w.fixture.timer.run_all()
		helpers.assert_eq(w.view.screen, "a www.example.com", "the whole trigger was erased and replaced")
		helpers.assert_eq(w.view.replacements[#w.view.replacements].deletes, 4)
	end)

	helpers.it("a refused address leaves the typed trigger and names the permission (template-expansion)", function()
		local w = world({ desktop = { run_osascript = function(_, done)
			done(false, "", "execution error: Not authorized to send Apple events. (-1743)") return function() end end } })
		w.add("@dom", "{url}", { auto = true })
		w.type_text("@dom")
		w.fixture.timer.run_all()
		helpers.assert_eq(w.view.screen, "@dom")
		helpers.assert_true(logged(w.fixture, "warn"):find("permission_missing (url)", 1, true) ~= nil)
	end)

	helpers.it("a key typed while the address is fetched cancels the expansion (template-expansion)", function()
		local answer
		local w = world({ desktop = { run_osascript = function(_, done) answer = done return function() end end } })
		w.add("@dom", "{url}", { auto = true })
		w.type_text("@dom")
		w.fixture.timer.run_all(1)
		w.press("!")
		answer(true, "https://www.example.com/", "")
		w.fixture.timer.run_all()
		helpers.assert_eq(w.view.screen, "@dom!", "nothing was erased")
		helpers.assert_true(logged(w.fixture, "warn"):find("cancelled before it ran: new_input", 1, true) ~= nil)
	end)

	helpers.it("a pause or a stop while the address is fetched cancels the expansion (template-expansion)", function()
		local answer
		local w = world({ desktop = { run_osascript = function(_, done) answer = done return function() end end } })
		w.add("@dom", "{url}", { auto = true })
		w.type_text("@dom")
		w.fixture.timer.run_all(1)
		w.state.processing_paused = true
		answer(true, "https://www.example.com/", "")
		w.fixture.timer.run_all()
		helpers.assert_eq(w.view.screen, "@dom")
		helpers.assert_true(logged(w.fixture, "warn"):find("paused", 1, true) ~= nil)

		local reloaded = world({ desktop = { run_osascript = function(_, done) answer = done return function() end end } })
		reloaded.add("@dom", "{url}", { auto = true })
		reloaded.type_text("@dom")
		reloaded.fixture.timer.run_all(1)
		reloaded.state.lifecycle_generation = reloaded.state.lifecycle_generation + 1
		answer(true, "https://www.example.com/", "")
		reloaded.fixture.timer.run_all()
		helpers.assert_eq(reloaded.view.screen, "@dom")
		helpers.assert_true(logged(reloaded.fixture, "warn"):find("driver_stopped", 1, true) ~= nil)
	end)

	helpers.it("a template that waits is cancelled by the next physical key (template-expansion)", function()
		local w = world()
		w.add("slow", "one{wait:300}two", { auto = true })
		w.type_text("slow")
		w.fixture.timer.run_all(1)
		w.press("x")
		w.fixture.timer.run_all()
		helpers.assert_eq(#w.fixture.batches, 1, "only the first part was typed")
		helpers.assert_true(logged(w.fixture, "warn"):find("cancelled after", 1, true) ~= nil)
	end)

	helpers.it("the terminator path erases the typed-back end character and replays it after text (template-expansion)", function()
		local w = world({ desktop = { run_osascript = function(_, done)
			done(true, "https://www.example.com/", "") return function() end end } })
		w.add("dom", "{url|between://,/}", {})
		w.type_text("a dom ")
		w.fixture.timer.run_all()
		helpers.assert_eq(w.view.screen, "a www.example.com ", "trigger and end character are replaced, the end character follows a text-only template")
		helpers.assert_eq(w.view.replacements[#w.view.replacements].deletes, 4)
	end)
end)
