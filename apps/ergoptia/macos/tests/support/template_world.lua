--- tests/support/template_world.lua

--- ==============================================================================
--- MODULE: Template Expansion World (macOS suite)
--- DESCRIPTION:
--- The real registry and the real expander over a virtual screen, with the template
--- executor of template_fixture.lua installed: what the template expansion tests type
--- into and read back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.template_fixture")

local M = {}

--- Loads the real registry and expander over fresh modules.
--- @param fixture table From template_fixture.lua.
--- @return table state
--- @return table Registry
--- @return table Expander
local function load_expander(fixture)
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
	return state, Registry, Expander
end

--- The virtual screen: what the text field holds, erased and typed into.
--- @return table view { screen, replacements, kept }
local function screen_over(fixture, state, Expander)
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
	return view
end

--- The functions that add entries to the registry.
--- @return function add (trigger, output, { auto, final, alternatives, pick }) A template.
--- @return function add_plain (trigger, output, auto) A plain text.
local function adders_to(fixture, state, Registry)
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
	return add, add_plain
end

--- The functions that type into the screen.
--- @return function press (character) -> consumed
--- @return function type_text (text)
local function typist_over(view, state, Registry, Expander)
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
	return press, type_text
end

--- Builds the registry, the expander and the executor over a virtual screen.
--- @param options table|nil Fixture options (desktop, secure, counters, fence).
--- @return table world { state, expander, registry, fixture, screen = fn() -> text, press = fn(ch) -> consumed, deletes }
function M.new(options)
	local fixture = Fixture.build(helpers, options)
	local state, Registry, Expander = load_expander(fixture)
	local view = screen_over(fixture, state, Expander)
	local add, add_plain = adders_to(fixture, state, Registry)
	local press, type_text = typist_over(view, state, Registry, Expander)
	local catalogue_terminator = Registry.is_terminator
	Registry.is_terminator = function(char) return char == " " or catalogue_terminator(char) end
	return { state = state, expander = Expander, registry = Registry, fixture = fixture, view = view, add = add,
		add_plain = add_plain, press = press, type_text = type_text }
end

return M
