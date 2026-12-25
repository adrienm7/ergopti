--- tests/unit/hotstrings/engine/dynamic/rules_engine/test_rules_lifecycle.lua

--- ==============================================================================
--- MODULE: Dynamic Rules Lifecycle
--- DESCRIPTION:
--- What a start refuses or undoes, what a stop answers, and when a change of
--- rules, data or magic key is refused because the tooltip cannot be revoked.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.hotstrings.config_reader_doubles")

local STAR = "\u{2605}"

local function world()
	local w = { errors = {}, warns = {}, debugs = {}, registered = 0, invalidations = 0 }
	local logger = helpers.make_logger_stub()
	logger.error = Doubles.collect(w.errors)
	logger.warn = Doubles.collect(w.warns)
	logger.debug = Doubles.collect(w.debugs)
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.i18n.engine.locale"] = { get = function() return "" end }
	package.loaded["menu.engine.manifest_menu"] = { get_dynamic_hotstring_families = function()
		if w.families_fail then error("no manifest") end
		return {}
	end }
	package.loaded["hotstrings.engine.expander.language_filter"] = { runs = function() return true end }
	package.loaded["layouts.engine.layers.terminators"] = {
		matches_magic_event = function(char, trigger) w.trigger = trigger return char == trigger end }
	package.loaded["hotstrings.engine.dynamic.user_code"] = { request = function() return false end,
		preview = function() return nil end }
	package.loaded["hotstrings.engine.dynamic.core"] = nil
	package.loaded["hotstrings.engine.dynamic.rules_engine"] = nil
	package.loaded["hotstrings.engine.dynamic.resolution_owner"] = nil
	w.shared = require("hotstrings.engine.dynamic.core")
	w.engine = require("hotstrings.engine.dynamic.rules_engine")
	w.keymap = {
		invalidate_hotstring_preview = function()
			w.invalidations = w.invalidations + 1
			if w.fence == "throw" then error("fence") end
			return w.fence ~= false
		end,
		registry_transaction = function(_, fn) return fn() end,
		register_lua_group = function() end, set_group_context = function() end, add = function() end,
		sort_mappings = function() end, set_post_load_hook = function() end,
		register_interceptor = function(fn) w.registered = w.registered + 1 w.intercept = fn end,
		register_preview_provider = function(fn) w.registered = w.registered + 1 w.preview = fn end,
	}
	function w.suffixes()
		local out = {}
		for _, rule in ipairs(w.shared.get_rules()) do out[#out + 1] = rule.suffix end
		return table.concat(out, ",")
	end
	function w.press(buffer, chars)
		return w.intercept({}, buffer, { chars = chars or STAR, flags = {} })
	end
	return w
end

helpers.describe("dynamic rules lifecycle: start (dynamic-rules-start)", function()
	helpers.it("needs a keymap with a registry transaction (dynamic-rules-start)", function()
		local w = world()
		helpers.assert_eq(w.engine.start(nil), false)
		helpers.assert_eq(w.engine.start("keymap"), false)
		helpers.assert_eq(w.engine.start({}), false)
		helpers.assert_eq(w.registered, 0)
		helpers.assert_true(w.errors[1]:find("Keymap module missing", 1, true) ~= nil)
		helpers.assert_true(w.errors[3]:find("registry transaction missing", 1, true) ~= nil)
	end)

	helpers.it("registers once, with the built-in date rules (dynamic-rules-start)", function()
		local w = world()
		helpers.assert_eq(w.engine.start(w.keymap), true)
		helpers.assert_eq(w.suffixes(), "td,dt,date")
		helpers.assert_eq(w.engine.start(w.keymap), true)
		helpers.assert_eq(w.registered, 2)
		helpers.assert_eq(w.suffixes(), "td,dt,date")
		helpers.assert_eq(w.engine.start({ registry_transaction = function() end }), false)
		helpers.assert_true(w.errors[#w.errors]:find("different keymap", 1, true) ~= nil)
	end)

	helpers.it("refuses a start from inside a start (dynamic-rules-start)", function()
		local w = world()
		local nested
		w.keymap.register_interceptor = function() nested = w.engine.start(w.keymap) end
		helpers.assert_eq(w.engine.start(w.keymap), true)
		helpers.assert_eq(nested, false)
		helpers.assert_true(w.errors[1]:find("in progress", 1, true) ~= nil)
	end)

	helpers.it("undoes every failed step and can start again (dynamic-rules-start)", function()
		local cases = {
			{ "register_interceptor", function() return false end, "interceptor registration" },
			{ "register_interceptor", false, "interceptor registration" },
			{ "register_preview_provider", function() return false end, "preview-provider registration" },
			{ "register_preview_provider", function() error("secret") end, "preview-provider registration" },
			{ "registry_transaction", function(_, fn) fn() return false end, "keymap registry transaction" },
			{ "registry_transaction", function() return nil end, "keymap registry transaction" },
			{ "register_lua_group", function() return false end, "keymap registry transaction" },
			{ "set_post_load_hook", function() return false end, "keymap registry transaction" },
			{ "families", nil, "section metadata preparation" },
		}
		for index, case in ipairs(cases) do
			local w = world()
			w.engine.add_rule("own", "mine", function() return "x" end)
			local name, replacement = case[1], case[2]
			local kept = w.keymap[name]
			if name == "families" then w.families_fail = true
			elseif replacement == false then w.keymap[name] = nil
			else w.keymap[name] = replacement end
			helpers.assert_eq(w.engine.start(w.keymap), false, "case " .. index)
			helpers.assert_eq(w.suffixes(), "own", "case " .. index)
			helpers.assert_true(w.errors[#w.errors]:find("rolled back after " .. case[3], 1, true) ~= nil,
				"case " .. index .. ": " .. w.errors[#w.errors])
			if w.intercept then helpers.assert_eq(w.press("own"), nil, "inert") end
			if w.preview then helpers.assert_eq(w.preview("own"), nil, "inert") end
			w.families_fail = false
			w.keymap[name] = kept
			helpers.assert_eq(w.engine.start(w.keymap), true, "case " .. index)
		end
	end)

	helpers.it("fails when the resolver reporter does not commit (dynamic-rules-start)", function()
		for _, answer in ipairs({ false, "none" }) do
			local w = world()
			local real = w.shared.set_resolver_error_reporter
			if answer == "none" then w.shared.set_resolver_error_reporter = nil
			else w.shared.set_resolver_error_reporter = function(reporter)
				if reporter then return false end return real(nil) end
			end
			helpers.assert_eq(w.engine.start(w.keymap), false)
		end
		local stuck = world()
		stuck.shared.set_resolver_error_reporter = function() return false end
		helpers.assert_eq(stuck.engine.start(stuck.keymap), false)
		local text = table.concat(stuck.errors, "\n")
		helpers.assert_true(text:find("could not clear its resolver reporter", 1, true) ~= nil, text)
	end)
end)

helpers.describe("dynamic rules lifecycle: start, part 2 (dynamic-rules-start)", function()
	helpers.it("a start overtaken by a stop does not commit (dynamic-rules-start)", function()
		local w = world()
		w.keymap.set_post_load_hook = function() w.engine.stop() end
		helpers.assert_eq(w.engine.start(w.keymap), false)
		helpers.assert_eq(w.press("td"), nil)
		local late = world()
		late.keymap.registry_transaction = function(_, fn) fn() late.engine.stop() return true end
		helpers.assert_eq(late.engine.start(late.keymap), false)
		local replaced = world()
		local second = {}
		for key, value in pairs(replaced.keymap) do second[key] = value end
		local nested
		replaced.keymap.registry_transaction = function(_, fn)
			replaced.engine.stop()
			nested = replaced.engine.start(second)
			return false
		end
		helpers.assert_eq(replaced.engine.start(replaced.keymap), false)
		helpers.assert_eq(nested, true)
		helpers.assert_true(table.concat(replaced.errors, "\n"):find("Stale rules-engine start", 1, true) ~= nil)
		helpers.assert_eq(replaced.suffixes(), "td,dt,date", "the newer start keeps its rules")
	end)
end)

helpers.describe("dynamic rules lifecycle: changes and stop (dynamic-rules-stop)", function()
	helpers.it("adds a rule only when the preview could be revoked (dynamic-rules-stop)", function()
		local w = world()
		local function r() return "x" end
		helpers.assert_eq(w.engine.add_rule("ab", "mine", r), true)
		helpers.assert_eq(w.engine.add_rule("", "mine", r), false)
		w.engine.start(w.keymap)
		for _, fence in ipairs({ false, "throw" }) do
			w.fence = fence
			helpers.assert_eq(w.engine.add_rule("cd", "mine", r), false)
			helpers.assert_eq(w.engine.inject_data({ phone_number = "07" }), false)
			helpers.assert_eq(w.engine.set_trigger_char("!"), false)
		end
		helpers.assert_true(w.suffixes():find("cd", 1, true) == nil)
		w.press("x")
		helpers.assert_eq(w.trigger, STAR)
		w.fence = true
		w.keymap.invalidate_hotstring_preview = nil
		helpers.assert_eq(w.engine.add_rule("cd", "mine", r), false)
		helpers.assert_true(w.errors[#w.errors]:find("fence is unavailable", 1, true) ~= nil)
	end)

	helpers.it("changes the magic key only to a non-empty string (dynamic-rules-stop)", function()
		local w = world()
		w.engine.start(w.keymap)
		for _, bad in ipairs({ "", 7, false }) do
			helpers.assert_eq(w.engine.set_trigger_char(bad), false)
		end
		helpers.assert_eq(w.engine.set_trigger_char(nil), false)
		w.press("x")
		helpers.assert_eq(w.trigger, STAR)
		helpers.assert_eq(w.engine.set_trigger_char("!"), true)
		w.press("x")
		helpers.assert_eq(w.trigger, "!")
	end)

	helpers.it("removes the rules and goes inert (dynamic-rules-stop)", function()
		local w = world()
		w.engine.start(w.keymap)
		local reporter = "unset"
		local real = w.shared.set_resolver_error_reporter
		w.shared.set_resolver_error_reporter = function(value) reporter = value return real(value) end
		helpers.assert_eq(w.engine.stop(), true)
		helpers.assert_eq(reporter, nil)
		helpers.assert_eq(w.suffixes(), "")
		w.trigger = nil
		helpers.assert_eq(w.press("td"), nil)
		helpers.assert_eq(w.trigger, nil, "a stopped interceptor reads nothing")
		helpers.assert_eq(w.preview("td", true), nil)
		local count = w.invalidations
		helpers.assert_eq(w.engine.stop(), true, "stopping twice is harmless")
		helpers.assert_eq(w.invalidations, count, "no keymap is left to revoke")
		helpers.assert_eq(w.engine.start(w.keymap), true)
		helpers.assert_eq(w.suffixes(), "td,dt,date", "no duplicate after a restart")
	end)

	helpers.it("answers false when the preview or the reporter could not be released (dynamic-rules-stop)", function()
		local w = world()
		w.engine.start(w.keymap)
		w.fence = false
		helpers.assert_eq(w.engine.stop(), false)
		helpers.assert_eq(w.press("td"), nil, "inert anyway")
		helpers.assert_eq(w.suffixes(), "")
		local other = world()
		other.engine.start(other.keymap)
		other.shared.set_resolver_error_reporter = function() return false end
		helpers.assert_eq(other.engine.stop(), false)
	end)
end)

helpers.describe("dynamic rules lifecycle: what a failure is called (dynamic-rules-names)", function()
	helpers.it("names the step that failed (dynamic-rules-names)", function()
		local w = world()
		w.keymap.register_interceptor = function() return false end
		w.engine.start(w.keymap)
		helpers.assert_true(table.concat(w.errors, "\n"):find("start step 'interceptor registration' failed", 1, true) ~= nil,
			w.errors[1])
		local dates = world()
		dates.shared.register_date_rules = function() error("dates") end
		helpers.assert_eq(dates.engine.start(dates.keymap), false)
		helpers.assert_contains(dates.errors[#dates.errors], "rolled back after shared date-rule registration.")
	end)

	helpers.it("hands the registry transaction the name of a missing registration (dynamic-rules-names)", function()
		local w = world()
		local seen
		w.keymap.register_lua_group = nil
		w.keymap.registry_transaction = function(_, fn)
			local ok, failure = pcall(fn)
			seen = tostring(failure)
			return ok
		end
		helpers.assert_eq(w.engine.start(w.keymap), false)
		helpers.assert_eq(seen, "dynamic group registration capability is unavailable")
	end)

	helpers.it("hands a refused mapping up as it was raised (dynamic-rules-names)", function()
		local w = world()
		local seen
		w.keymap.add = function() return false end
		w.keymap.is_section_enabled = function() return true end
		w.keymap.registry_transaction = function(_, fn)
			local ok, failure = pcall(fn)
			seen = tostring(failure)
			return ok
		end
		w.engine.inject_data({ phone_number = "07" })
		helpers.assert_eq(w.engine.start(w.keymap), false)
		helpers.assert_eq(seen:find("prefix mapping registration explicitly refused commitment", 1, true), 1, seen)
	end)

	helpers.it("says a repeated start changed nothing (dynamic-rules-names)", function()
		local w = world()
		w.engine.start(w.keymap)
		w.debugs[#w.debugs + 1] = "mark"
		w.engine.start(w.keymap)
		helpers.assert_contains(table.concat(w.debugs, "\n"):match("mark\n(.*)$"), "already started with this keymap")
	end)

	helpers.it("a start replaced while it committed does not answer as the running one (dynamic-rules-names)", function()
		local w = world()
		local commit = w.keymap.registry_transaction
		local nested
		w.keymap.registry_transaction = function(_, fn)
			fn()
			w.engine.stop()
			w.keymap.registry_transaction = commit
			nested = w.engine.start(w.keymap)
			return true
		end
		helpers.assert_eq(w.engine.start(w.keymap), false)
		helpers.assert_eq(nested, true)
		helpers.assert_eq(w.suffixes(), "td,dt,date", "the replacement keeps its rules")
	end)
end)
