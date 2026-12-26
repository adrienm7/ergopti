--- tests/support/hotstrings/rules_interceptor_world.lua

--- ==============================================================================
--- MODULE: Dynamic Rules Interceptor World
--- DESCRIPTION:
--- The dynamic rules engine started over a recording keymap and a recording
--- desktop, with a way to press the magic key.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- The default magic key.
M.STAR = "\u{2605}"

local STAR = M.STAR

--- Installs the recording collaborators of the rules engine.
local function install_stubs(w, options, logger, note)
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["hotstrings.engine.expander.utils"] = options.utils == false and {} or {
		emit_text = function(text) w.typed[#w.typed + 1] = text return "emitted", text end }
	package.loaded["metrics.engine"] = options.no_metrics and {} or {
		log_private_hotstring = function(trigger, text) w.metrics[#w.metrics + 1] = trigger .. "=" .. text end,
		notify_synthetic = function(...) w.notified = table.pack(...) end,
	}
	package.loaded["platform.input.synthetic_input"] = {
		emit_key_strokes = function(text) w.typed[#w.typed + 1] = "raw:" .. text return options.strokes ~= false end,
		emit_key_stroke = function(_, key) note(key) return options.stroke ~= false end,
	}
	package.loaded["hotstrings.engine.expander.language_filter"] = {
		runs = function(personal) w.asked[#w.asked + 1] = personal return w.lang[personal] end }
	package.loaded["hotstrings.engine.catalogue.app_scope"] = {
		is_personal_rule = function(section) return section == "personal" end }
	package.loaded["layouts.engine.layers.terminators"] = {
		matches_magic_event = function(char, trigger) return char == trigger end }
	package.loaded["diagnostics.engine.hid_diagnostic_mailbox"] = {
		report_resolver_failure = function(rule) w.reported = rule.section return true end }
	package.loaded["hotstrings.engine.dynamic.user_code"] = {
		request = function(buffer) w.requested = buffer return w.user_answer end,
		preview = function(buffer) w.previewed = buffer return w.user_preview end,
	}
	package.loaded["core.i18n.engine.locale"] = { get = function() return "" end }
	package.loaded["menu.engine.manifest_menu"] = { get_dynamic_hotstring_families = function() return {} end }
end

--- A keymap that records what the engine registers and asks of it.
local function recording_keymap(w, options, note)
	local keymap = {
		group_enabled = true,
		invalidate_hotstring_preview = function() return true end,
		registry_transaction = function(_, fn) return fn() end,
		register_lua_group = function() end, set_group_context = function() end, add = function() end,
		sort_mappings = function() end, set_post_load_hook = function() end,
		register_interceptor = function(fn) w.intercept = fn end,
		register_preview_provider = function(fn) w.preview = fn end,
		is_group_enabled = function() return w.keymap.group_enabled end,
		is_section_enabled = function(_, section) return w.sections[section] ~= false end,
		dynamic_rule_within_delay = function(section, elapsed)
			w.delay_args[#w.delay_args + 1] = { section, elapsed }
			return options.expired ~= true
		end,
		owns_visible_magic_action = function(token, buffer) w.lease = { token, buffer } return w.lease_answer end,
		inject_dynamic = function(n_back, result, emit, source, private)
			w.injected[#w.injected + 1] = { n_back = n_back, result = result, source = source, private = private,
				emitted = table.pack(emit()) }
			if options.reject then return false end
			return true
		end,
		suppress_rescan = function() note("suppress") end,
		arm_synthetic = function(n_back, result) note("arm", n_back, result) return "tx" end,
		with_synthetic_transaction = function(tx, fn) note("with", tx) return fn() end,
		finish_synthetic = function(tx) note("finish", tx) if options.close == "throw" then error("close broke", 0) end end,
		cancel_synthetic = function(tx) note("cancel", tx) if options.close == "throw" then error("close broke", 0) end end,
	}
	for _, name in ipairs(options.without or {}) do keymap[name] = nil end
	return keymap
end

--- Loads the rules engine over a recording keymap and desktop.
function M.world(options)
	options = options or {}
	local w = { calls = {}, errors = {}, runs = 0, lang = { [true] = true, [false] = true }, asked = {},
		sections = {}, injected = {}, typed = {}, metrics = {}, delay_args = {} }
	local logger = helpers.make_logger_stub()
	logger.error = function(_, format, ...) w.errors[#w.errors + 1] = string.format(format, ...) end
	local function note(...) w.calls[#w.calls + 1] = table.concat({ ... }, ":") end
	install_stubs(w, options, logger, note)
	package.loaded["hotstrings.engine.dynamic.core"] = nil
	package.loaded["hotstrings.engine.dynamic.rules_engine"] = nil
	package.loaded["hotstrings.engine.dynamic.resolution_owner"] = nil
	w.shared = require("hotstrings.engine.dynamic.core")
	w.engine = require("hotstrings.engine.dynamic.rules_engine")

	local keymap = recording_keymap(w, options, note)
	w.keymap = keymap
	assert(w.engine.start(keymap) == true)
	--- A rule with a counted resolver.
	function w.rule(suffix, section, result)
		assert(w.engine.add_rule(suffix, section, function() w.runs = w.runs + 1 return result or "RESULT" end))
	end
	--- Presses the magic key after `buffer`.
	function w.press(buffer, ctx)
		local event = { getFlags = function() return {} end, getCharacters = function() return STAR end }
		if ctx == false then return w.intercept(event, buffer, nil) end
		return w.intercept(event, buffer, ctx or { chars = STAR, flags = {} })
	end
	return w
end

return M
