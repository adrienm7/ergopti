--- tests/unit/hotstrings/engine/dynamic/test_dynamic_core.lua

--- ==============================================================================
--- MODULE: Dynamic Hotstrings Orchestration
--- DESCRIPTION:
--- The order in which the three dynamic engines start and stop, what a failed
--- step leaves behind, how a magic-key change reaches both engines, the
--- defaults of each family and the calls forwarded to the menu.
--- ==============================================================================

local helpers = require("tests.helpers")

local FORWARDS = {
	open_editor = "personal.open_editor", enable = "personal.enable", disable = "personal.disable",
	set_enabled = "personal.set_enabled", is_enabled = "personal.is_enabled",
	reload_user_code = "user.reload", set_user_code_enabled = "user.set_enabled",
	user_code_source_path = "user.source_path", user_code_count = "user.count",
	create_user_code_example = "user.create_example", user_code_problem = "user.problem",
	set_user_code_time_activation = "user.set_time_activation", user_code_is_enabled = "user.is_enabled",
	user_code_time_activation = "user.time_activation", user_code_scope_snapshot = "user.scope_snapshot",
	user_code_scope_current = "user.scope_current", user_code_scope_adopt = "user.scope_adopt",
	user_code_scope_restore = "user.scope_restore",
}

--- Loads the core over three recording engines.
local function world()
	local w = { calls = {}, errors = {}, answers = {} }
	local logger = helpers.make_logger_stub()
	logger.error = function(_, format, ...) w.errors[#w.errors + 1] = string.format(format, ...) end
	package.loaded["core.logger.engine.logger"] = logger
	local function engine(name, extra)
		local e = {}
		local methods = { "start", "stop", "inject_data", "open_editor", "enable", "disable", "set_enabled",
			"is_enabled", "reload", "source_path", "count", "create_example", "problem", "set_time_activation",
			"time_activation", "scope_snapshot", "scope_current", "scope_adopt", "scope_restore" }
		for _, method in ipairs(methods) do
			local full = name .. "." .. method
			e[method] = function(...)
				w.calls[#w.calls + 1] = full
				w.args = w.args or {}
				w.args[full] = table.pack(...)
				local answer = w.answers[full]
				if type(answer) == "function" then return answer(...) end
				if answer == nil then return true end
				return answer
			end
		end
		for key, value in pairs(extra or {}) do e[key] = value end
		package.loaded["hotstrings.engine.dynamic." .. (name == "personal" and "personal_info"
			or name == "rules" and "rules_engine" or "user_code")] = e
		return e
	end
	w.personal_key = "#"
	w.personal = engine("personal", {
		get_info = function() return "INFO" end,
		get_trigger_char = function() return w.personal_key end,
		set_trigger_char = function(char)
			w.calls[#w.calls + 1] = "personal.key:" .. char
			if w.answers["personal.key"] == false then return false end
			w.personal_key = char
			return true
		end,
	})
	w.rules = engine("rules", {
		refresh_personal_data = function() end,
		set_trigger_char = function(char)
			w.calls[#w.calls + 1] = "rules.key:" .. char
			if w.answers["rules.key"] then return w.answers["rules.key"](char) end
			return true
		end,
	})
	w.user = engine("user")
	package.loaded["hotstrings.engine.dynamic.init"] = nil
	w.core = require("hotstrings.engine.dynamic.init")
	function w.trace() local t = table.concat(w.calls, ",") w.calls = {} return t end
	return w
end

local STARTS = "personal.start,rules.inject_data,rules.start,user.start"
local STOPS = "user.stop,rules.stop,personal.stop"

helpers.describe("dynamic hotstrings core (dynamic-core)", function()
	helpers.it("starts the engines in order and hands the personal data over (dynamic-core)", function()
		local w = world()
		local keymap = { get_trigger_char = function() return "!" end }
		helpers.assert_eq(w.core.start("/base/", keymap, "/base/p.toml"), true)
		helpers.assert_eq(w.trace(), STARTS)
		local start = w.args["personal.start"]
		helpers.assert_eq(start[1], "/base/")
		helpers.assert_eq(start[2], keymap)
		helpers.assert_eq(start[3], "/base/p.toml")
		helpers.assert_eq(start[4], w.rules.refresh_personal_data)
		helpers.assert_eq(w.args["rules.inject_data"][1], "INFO")
		helpers.assert_eq(w.args["rules.inject_data"][2], "!", "the menu's magic key, not the file's")
		helpers.assert_eq(w.args["rules.start"][1], keymap)
		helpers.assert_eq(w.args["user.start"][1], keymap)
		helpers.assert_eq(#w.errors, 0)
	end)

	helpers.it("falls back to the personal key when the keymap names none (dynamic-core)", function()
		for _, keymap in ipairs({ {}, { get_trigger_char = function() return nil end }, "text" }) do
			local w = world()
			w.core.start("/b/", keymap)
			helpers.assert_eq(w.args["rules.inject_data"][2], "#")
		end
	end)

	helpers.it("owns one keymap until it is stopped (dynamic-core)", function()
		local w = world()
		local keymap = {}
		helpers.assert_eq(w.core.start("/b/", keymap), true)
		w.trace()
		helpers.assert_eq(w.core.start("/b/", keymap), true)
		helpers.assert_eq(w.core.start("/b/", {}), false)
		helpers.assert_eq(w.trace(), "", "nothing restarted")
		helpers.assert_true(w.errors[1]:find("different keymap", 1, true) ~= nil)
		helpers.assert_eq(w.core.stop(), true)
		helpers.assert_eq(w.trace(), STOPS)
		helpers.assert_eq(w.core.start("/b/", {}), true)
	end)

	helpers.it("refuses a start from inside a start (dynamic-core)", function()
		local w = world()
		local nested
		w.answers["personal.start"] = function() nested = w.core.start("/b/", {}) return true end
		helpers.assert_eq(w.core.start("/b/", {}), true)
		helpers.assert_eq(nested, false)
		helpers.assert_true(w.errors[1]:find("another start", 1, true) ~= nil)
	end)

	helpers.it("stops everything after a failed step and allows a retry (dynamic-core)", function()
		local steps = {
			{ "personal.start", STARTS:match("^[^,]+") },
			{ "rules.inject_data", "personal.start,rules.inject_data" },
			{ "rules.start", "personal.start,rules.inject_data,rules.start" },
			{ "user.start", STARTS },
		}
		for _, step in ipairs(steps) do
			for _, failure in ipairs({ false, "yes", function() error("secret") end }) do
				local w = world()
				w.answers[step[1]] = failure
				helpers.assert_eq(w.core.start("/b/", {}), false, step[1])
				helpers.assert_eq(w.trace(), step[2] .. "," .. STOPS, step[1])
				helpers.assert_true(w.errors[1]:find("start step", 1, true) ~= nil, w.errors[1])
				helpers.assert_true(w.errors[1]:find("secret", 1, true) == nil)
				w.answers[step[1]] = nil
				helpers.assert_eq(w.core.start("/b/", {}), true, "retry after " .. step[1])
			end
		end
	end)
end)

helpers.describe("dynamic hotstrings core, part 2 (dynamic-core)", function()
	helpers.it("stays refused while a failed start could not be cleaned up (dynamic-core)", function()
		for _, stuck in ipairs({ { "user.stop", false }, { "rules.stop", false },
			{ "personal.stop", function() error("boom") end } }) do
			local w = world()
			w.answers["rules.start"] = false
			w.answers[stuck[1]] = stuck[2]
			local keymap = {}
			helpers.assert_eq(w.core.start("/b/", keymap), false)
			w.answers = {}
			w.trace()
			helpers.assert_eq(w.core.start("/b/", keymap), false, stuck[1])
			helpers.assert_eq(w.trace(), "")
			helpers.assert_true(w.errors[#w.errors]:find("native cleanup remains owned", 1, true) ~= nil)
			helpers.assert_eq(w.core.stop(), true)
			helpers.assert_eq(w.core.start("/b/", keymap), true)
		end
		local silent = world()
		silent.answers["rules.start"] = false
		silent.answers["personal.stop"] = false
		silent.core.start("/b/", {})
		silent.answers = {}
		helpers.assert_eq(silent.core.start("/b/", {}), true, "the personal tracker answers nothing to stop")
	end)

	helpers.it("answers false while an engine keeps its cleanup (dynamic-core)", function()
		for _, stuck in ipairs({ "user.stop", "rules.stop" }) do
			local w = world()
			w.core.start("/b/", {})
			w.answers[stuck] = false
			w.trace()
			helpers.assert_eq(w.core.stop(), false, stuck)
			helpers.assert_eq(w.trace(), STOPS, "every engine is asked")
			helpers.assert_eq(w.core.start("/b/", {}), false)
			w.answers = {}
			helpers.assert_eq(w.core.stop(), true)
			helpers.assert_eq(w.core.start("/b/", {}), true)
		end
	end)
end)

helpers.describe("dynamic hotstrings core: the magic key and the menu (dynamic-core-menu)", function()
	helpers.it("changes the key of both engines (dynamic-core-menu)", function()
		local w = world()
		helpers.assert_eq(w.core.set_trigger_char("!"), true)
		helpers.assert_eq(w.trace(), "rules.key:!,personal.key:!")
		for _, bad in ipairs({ "", 4 }) do helpers.assert_eq(w.core.set_trigger_char(bad), false) end
		helpers.assert_eq(w.core.set_trigger_char(nil), false)
		helpers.assert_eq(w.trace(), "")
	end)

	helpers.it("changes neither when one side lacks the capability or refuses (dynamic-core-menu)", function()
		for _, side in ipairs({ "rules", "personal" }) do
			local w = world()
			w[side].set_trigger_char = nil
			helpers.assert_eq(w.core.set_trigger_char("!"), false, side)
			helpers.assert_eq(w.trace(), "", side)
		end
		local w = world()
		w.answers["rules.key"] = function() return false end
		helpers.assert_eq(w.core.set_trigger_char("!"), false)
		helpers.assert_eq(w.trace(), "rules.key:!")
	end)

	helpers.it("rolls the rules back when the personal engine refuses (dynamic-core-menu)", function()
		for _, rollback in ipairs({ true, false }) do
			local w = world()
			w.answers["personal.key"] = false
			w.answers["rules.key"] = function(char) return char == "!" or rollback end
			helpers.assert_eq(w.core.set_trigger_char("!"), false)
			helpers.assert_eq(w.trace(), "rules.key:!,personal.key:!,rules.key:#")
			local text = w.errors[#w.errors]
			helpers.assert_true(text:find(rollback and "rollback committed" or "rollback FAILED", 1, true) ~= nil, text)
		end
	end)

	helpers.it("forwards the menu's calls to their engine (dynamic-core-menu)", function()
		local w = world()
		for name, target in pairs(FORWARDS) do
			w.calls = {}
			w.core[name]("arg")
			helpers.assert_eq(w.trace(), target, name)
			helpers.assert_eq(w.args[target][1], "arg", name)
		end
	end)

	helpers.it("defaults every family to its manifest value (dynamic-core-menu)", function()
		local w = world()
		local Manifest = require("menu.engine.manifest_reader")
		local KEY = require("settings._generated.keys").KEY
		local state = w.core.DEFAULT_STATE
		local features = {
			personal_info = "HOTSTRINGS_DYNAMIC_TEXT_EXPANSION_PERSONAL_INFORMATION",
			dynamichotstrings_datefr = "HOTSTRINGS_DYNAMIC_DATE_FR",
			dynamichotstrings_datelongfr = "HOTSTRINGS_DYNAMIC_DATE_LONG_FR",
			dynamichotstrings_date = "HOTSTRINGS_DYNAMIC_DATE",
			dynamichotstrings_phoneprefixes = "HOTSTRINGS_DYNAMIC_PHONE_PREFIXES",
			dynamichotstrings_ssnprefixes = "HOTSTRINGS_DYNAMIC_SSN_PREFIXES",
			dynamichotstrings_ibanprefixes = "HOTSTRINGS_DYNAMIC_IBAN_PREFIXES",
		}
		for field, key in pairs(features) do
			helpers.assert_eq(state[field], Manifest.default_for(KEY[key]).enabled, field)
			helpers.assert_eq(type(state[field]), "boolean", field)
		end
		helpers.assert_eq(state.dynamichotstrings_enabled, Manifest.default_for(KEY.HOTSTRINGS_DYNAMIC_ENABLED))
		helpers.assert_eq(state.dynamichotstrings_user_code_enabled,
			Manifest.default_for(KEY.HOTSTRINGS_DYNAMIC_USER_CODE_ENABLED))
		helpers.assert_eq(state.dynamichotstrings_user_code_time_activation_seconds,
			Manifest.default_for(KEY.HOTSTRINGS_DYNAMIC_USER_CODE_TIME_ACTIVATION_SECONDS))
	end)
end)

helpers.describe("dynamic resolution ownership (dynamic-resolution-owner)", function()
	local function owner()
		package.loaded["hotstrings.engine.dynamic.resolution_owner"] = nil
		return require("hotstrings.engine.dynamic.resolution_owner").new("grp")
	end
	local token = {}
	local function keymap(extra)
		local km = { lifecycle = 1, group = true, section = true }
		km.current_hotstring_lifecycle = function() return km.lifecycle end
		km.is_group_enabled = function(name) assert(name == "grp") return km.group end
		km.is_section_enabled = function(group, section)
			assert(group == "grp" and section == "s") return km.section end
		for key, value in pairs(extra or {}) do km[key] = value end
		return km
	end

	helpers.it("stays current until something it captured changes (dynamic-resolution-owner)", function()
		local o, km = owner(), keymap()
		local r = o.capture(token, km, "*")
		helpers.assert_eq(o.current(r, token, km, "*", "s"), true)
		helpers.assert_eq(o.current(r, token, km, "*", nil), true)
		helpers.assert_eq(o.current(r, {}, km, "*"), false)
		helpers.assert_eq(o.current(r, nil, km, "*"), false)
		helpers.assert_eq(o.current(r, token, keymap(), "*"), false)
		helpers.assert_eq(o.current(r, token, km, "!"), false)
		km.lifecycle = 2
		helpers.assert_eq(o.current(r, token, km, "*"), false)
		km.lifecycle = 1
		km.group = false
		helpers.assert_eq(o.current(r, token, km, "*"), false)
		km.group, km.section = true, false
		helpers.assert_eq(o.current(r, token, km, "*", "s"), false)
		helpers.assert_eq(o.current(r, token, km, "*"), true, "no section, no section switch")
		o.invalidate()
		helpers.assert_eq(o.current(r, token, km, "*"), false)
		helpers.assert_eq(o.current(o.capture(token, km, "*"), token, km, "*"), true)
	end)

	helpers.it("needs no optional keymap capability (dynamic-resolution-owner)", function()
		local o, km = owner(), {}
		local r = o.capture(token, km, "*")
		helpers.assert_eq(o.current(r, token, km, "*", "s"), true)
		local versioned = keymap()
		local held = o.capture(token, versioned, "*")
		versioned.current_hotstring_lifecycle = nil
		helpers.assert_eq(o.current(held, token, versioned, "*"), false, "the revision can no longer be read")
	end)

	helpers.it("rechecks after the switches were consulted (dynamic-resolution-owner)", function()
		for _, hook in ipairs({ "is_group_enabled", "is_section_enabled" }) do
			local o = owner()
			local km = keymap()
			local r = o.capture(token, km, "*")
			km[hook] = function() o.invalidate() return true end
			helpers.assert_eq(o.current(r, token, km, "*", "s"), false, hook)
		end
	end)
end)
