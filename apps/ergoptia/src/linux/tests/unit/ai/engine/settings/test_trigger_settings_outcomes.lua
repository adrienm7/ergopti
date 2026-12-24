--- tests/unit/ai/engine/settings/test_trigger_settings_outcomes.lua

--- ==============================================================================
--- MODULE: LLM Trigger Settings Outcomes (Linux)
--- DESCRIPTION:
--- Drives the trigger settings owner over recording preference, logger and
--- outdated-entry ports: ranges, the closed exclusion policy, which writer
--- receives what, and what a refused or superseded write leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keys = require("settings.engine.keys").KEY
local NEVER = require("ai.engine.request_plan.debounce").NEVER_MS

local NAME = "ai.engine.settings.trigger_settings"
local function path(name) return "llm.trigger." .. name end
local APPS = path("disabled_apps")

local function preferences(stored)
	local port = { stored = stored or {}, calls = {}, accept = true }
	local function log(...) port.calls[#port.calls + 1] = { ... } end
	local function write()
		if port.during_write then port.during_write() end
		return port.accept
	end
	function port.get(key) log("get", key); return port.stored[key] end
	function port.get_with_status(key)
		log("get_with_status", key)
		if port.status then return port.stored[key], port.status end
		return port.stored[key], port.stored[key] == nil and "absent" or "ok"
	end
	function port.set(key, value) log("set", key, value); return write() end
	function port.set_with_notice(key, value, notice)
		log("set_with_notice", key, value, notice)
		if port.notify then notice() end
		return write()
	end
	function port.set_many(values, source, admission) log("set_many", values, source, admission); return write() end
	function port.set_many_with_notice(values, source, admission, notice)
		log("set_many_with_notice", values, source, admission, notice)
		if port.notify then notice.acknowledge() end
		return write()
	end
	function port.mark_config_read(document, key, mark, accepts)
		if document[key] ~= nil and accepts(document[key]) then mark(key) end
	end
	function port.writes()
		local out = {}
		for _, call in ipairs(port.calls) do if call[1]:match("^set") then out[#out + 1] = call end end
		return out
	end
	return port
end

local function with(options, body)
	local outdated, logger = "settings.engine.migration.outdated", "core.logger.engine.shim"
	local names = { NAME, outdated, logger, "ai.engine.preferences", "menu.engine.manifest_reader" }
	local previous, preload = {}, package.preload["ai.engine.preferences"]
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local world = { reports = {}, errors = {}, warnings = {} }
	world.port = preferences(options.stored)
	package.loaded[outdated] = { REFUSED = "refused",
		report = function(key, detail) world.reports[#world.reports + 1] = { key, detail } end }
	package.loaded[logger] = setmetatable({
		error = function(_, message) world.errors[#world.errors + 1] = message end,
		warn = function(_, message) world.warnings[#world.warnings + 1] = message end,
	}, { __index = function() return function() end end })
	if options.manifest then package.loaded["menu.engine.manifest_reader"] = options.manifest end
	if options.no_storage then
		package.loaded["ai.engine.preferences"] = nil
		package.preload["ai.engine.preferences"] = function() error("no storage") end
	else
		package.loaded["ai.engine.preferences"] = options.storage_value or world.port
	end
	package.loaded[NAME] = nil
	local ok, err = xpcall(function() body(require(NAME), world.port, world) end, debug.traceback)
	package.preload["ai.engine.preferences"] = preload
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

local function it(name, options, body)
	helpers.it(name, function() with(options, body) end)
end

helpers.describe("trigger settings: accepted values", function()
	it("accepts both ends of each range and refuses one step outside", {}, function(trigger, port)
		for _, case in ipairs({ { "debounce_ms", 50, 10000 }, { "min_request_interval_ms", 0, 10000 } }) do
			local name, low, high = case[1], case[2], case[3]
			helpers.assert_eq(trigger.set(name, low), true, name)
			helpers.assert_eq(trigger.set(name, high), true, name)
			helpers.assert_eq(trigger.set(name, low - 1), false, name)
			helpers.assert_eq(trigger.set(name, high + 1), false, name)
			helpers.assert_eq(trigger.set(name, low + 0.5), false, name)
			helpers.assert_eq(trigger.set(name, tostring(high)), false, name)
			helpers.assert_eq(trigger.bounds(name), { min = low, max = high })
		end
		helpers.assert_eq(#port.writes(), 4)
	end)

	it("accepts never for the debounce only", {}, function(trigger)
		helpers.assert_eq(trigger.NEVER_MS, NEVER)
		helpers.assert_eq(trigger.set("debounce_ms", NEVER), true)
		helpers.assert_eq(trigger.set("min_request_interval_ms", NEVER), false)
		helpers.assert_eq(trigger.is_never("debounce_ms", NEVER), true)
		helpers.assert_eq(trigger.is_never("debounce_ms", 500), false)
		helpers.assert_eq(trigger.is_never("min_request_interval_ms", NEVER), false)
		helpers.assert_eq(trigger.is_never("after_hotstring", nil), false)
		helpers.assert_eq(trigger.is_never("nope", nil), false)
	end)

	it("accepts only the manifest's enum values", {}, function(trigger)
		helpers.assert_eq(trigger.set("while_hotstring_tooltip", "both"), true)
		helpers.assert_eq(trigger.set("while_hotstring_tooltip", "wait"), true)
		helpers.assert_eq(trigger.set("while_hotstring_tooltip", "never"), false)
	end)

	it("refuses an enum whose values are unavailable", { manifest = {
		default_for = function() return "wait" end,
		find_entry_by_path = function() return {} end,
	} }, function(trigger, _, world)
		helpers.assert_eq(trigger.set("while_hotstring_tooltip", "wait"), false)
		helpers.assert_true(world.errors[1]:find("Manifest values", 1, true) ~= nil)
	end)

	it("offers detached presets for numbers only", {}, function(trigger)
		local presets = trigger.presets("debounce_ms")
		helpers.assert_eq(presets, { 50, 100, 200, 300, 500, 750, 1000, 2000 })
		presets[1] = 1
		helpers.assert_eq(trigger.presets("debounce_ms")[1], 50)
		helpers.assert_eq(trigger.presets("min_request_interval_ms"), { 0, 100, 200, 300, 500, 750, 1000, 2000, 5000 })
		helpers.assert_eq(trigger.presets("after_hotstring"), {})
		helpers.assert_eq(trigger.presets("nope"), {})
		helpers.assert_nil(trigger.bounds("after_hotstring"))
		helpers.assert_nil(trigger.bounds("nope"))
	end)

	it("answers nil and writes nothing for an unknown setting", {}, function(trigger, port)
		helpers.assert_nil(trigger.get("nope"))
		local accepted, reason = trigger.set_with_reason_notice("nope", 1)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(reason, "invalid")
		helpers.assert_eq(#port.calls, 0)
	end)

	it("offers nothing when the manifest default is missing or mistyped", { manifest = {
		default_for = function(key) if key == Keys.LLM_TRIGGER_DEBOUNCE_MS then return "soon" end error("no default") end,
	} }, function(trigger, port)
		helpers.assert_nil(trigger.get("debounce_ms"))
		helpers.assert_nil(trigger.get("after_hotstring"))
		helpers.assert_eq(trigger.set("debounce_ms", 500), false)
		helpers.assert_eq(trigger.toggle("after_hotstring"), false)
		helpers.assert_eq(#port.writes(), 0)
		helpers.assert_eq(trigger.reload_configuration(), false)
	end)
end)

helpers.describe("trigger settings: reads", function()
	it("serves a stored value from the cache after one read", { stored = { [path("debounce_ms")] = 300 } },
		function(trigger, port)
			helpers.assert_eq(trigger.get("debounce_ms"), 300)
			port.stored[path("debounce_ms")] = 750
			helpers.assert_eq(trigger.get("debounce_ms"), 300)
			helpers.assert_eq(port.calls, { { "get", path("debounce_ms") } })
		end)

	it("caches the shipped value for an absent entry without reporting", {}, function(trigger, port, world)
		helpers.assert_eq(trigger.get("debounce_ms"), 500)
		helpers.assert_eq(trigger.get("debounce_ms"), 500)
		helpers.assert_eq(#port.calls, 1)
		helpers.assert_eq(#world.reports, 0)
	end)

	it("reports a refused stored value", { stored = { [path("debounce_ms")] = 3 } }, function(trigger, _, world)
		helpers.assert_eq(trigger.get("debounce_ms"), 500)
		helpers.assert_eq(world.reports, { { path("debounce_ms"), "refused" } })
	end)

	it("serves shipped values without storage", { no_storage = true }, function(trigger)
		helpers.assert_eq(trigger.get("debounce_ms"), 500)
		local accepted, reason = trigger.set_with_reason_notice("debounce_ms", 300)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(reason, "unconfirmed")
	end)

	it("hands out detached exclusion lists", { stored = { [APPS] = { "one", "two" } } }, function(trigger)
		local first = trigger.get("disabled_apps")
		helpers.assert_eq(first, { "one", "two" })
		first[1] = "changed"
		local second = trigger.disabled_apps()
		helpers.assert_eq(second, { "one", "two" })
		second[2] = "changed"
		helpers.assert_eq(trigger.get("disabled_apps"), { "one", "two" })
		helpers.assert_eq(trigger.is_app_disabled("one"), true)
		helpers.assert_eq(trigger.is_app_disabled("three", true), false)
	end)
end)

helpers.describe("trigger settings: unreadable exclusions suppress typing requests", function()
	local function suppressed(trigger, port, world)
		helpers.assert_eq(trigger.is_app_disabled("any", true), true)
		helpers.assert_eq(trigger.is_app_disabled("any", false), false)
		helpers.assert_eq(trigger.is_app_disabled("any"), false)
		helpers.assert_eq(trigger.get("disabled_apps"), {})
		helpers.assert_eq(trigger.disabled_apps(), {})
		helpers.assert_true(#world.errors + #world.warnings > 0, "the refusal is logged")
		port.status, port.stored[APPS] = nil, nil
		port.get_with_status = function() return nil, "absent" end
		helpers.assert_eq(trigger.is_app_disabled("any", true), true, "suppressed until a reload")
	end

	it("without storage", { no_storage = true }, suppressed)
	it("with a storage that is not a table", { storage_value = true }, suppressed)

	it("without a classified reader", {}, function(trigger, port, world)
		port.get_with_status = nil
		suppressed(trigger, port, world)
		helpers.assert_eq(#port.calls, 0, "no unclassified read")
	end)

	it("when the classified read raises", {}, function(trigger, port, world)
		port.get_with_status = function() error("unreadable") end
		suppressed(trigger, port, world)
		helpers.assert_eq(#world.reports, 0, "an unreadable file is not an outdated entry")
	end)

	for _, case in ipairs({
		{ "an invalid status", "invalid", nil }, { "an unknown status", "partial", nil },
		{ "a refused stored list", "ok", { "one", "one" } }, { "a stored value of the wrong type", "ok", "one" },
	}) do
		it("with " .. case[1], { stored = { [APPS] = case[3] } }, function(trigger, port, world)
			port.status = case[2]
			suppressed(trigger, port, world)
			helpers.assert_eq(world.reports, { { APPS, "refused" } })
		end)
	end

	it("but an absent list admits everything", {}, function(trigger, _, world)
		helpers.assert_eq(trigger.is_app_disabled("any", true), false)
		helpers.assert_eq(#world.reports, 0)
	end)

	it("and a cache holding no list suppresses only typing requests", {}, function(trigger)
		trigger.restore_configuration({ values = { disabled_apps = "broken" }, defaults = {} })
		helpers.assert_eq(trigger.is_app_disabled("any", true), true)
		helpers.assert_eq(trigger.is_app_disabled("any"), false)
	end)
end)

helpers.describe("trigger settings: exclusion lists", function()
	it("normalises and merges before storing", {}, function(trigger, port)
		helpers.assert_eq(trigger.set_disabled_apps({ " one ", "one", "two" }), true)
		helpers.assert_eq(port.writes(), { { "set", APPS, { "one", "two" } } })
		helpers.assert_eq(trigger.is_app_disabled("two"), true)
	end)

	it("forwards a retained source and admission", {}, function(trigger, port)
		local source, admission = {}, function() return true end
		helpers.assert_eq(trigger.set_disabled_apps({ "one" }, source, admission), true)
		local call = port.writes()[1]
		helpers.assert_true(call[1] == "set_many" and call[3] == source and call[4] == admission)
	end)

	it("refuses lists with holes, foreign keys, unusable entries or too many", {}, function(trigger, port)
		local many = {}
		for index = 1, 201 do many[index] = "app" .. index end
		for _, apps in ipairs({ { [1] = "one", [3] = "two" }, { "one", extra = true }, { [1.5] = "one" },
			{ [0] = "one" }, { "one", "" }, { 5 }, many, "one" }) do
			helpers.assert_eq(trigger.set_disabled_apps(apps), false)
		end
		helpers.assert_eq(#port.writes(), 0)
		many[201] = nil
		helpers.assert_eq(trigger.set_disabled_apps(many), true)
	end)

	it("refuses to store an unnormalised list directly", {}, function(trigger, port)
		for _, apps in ipairs({ { " one " }, { "one", "one" }, { 5 }, { [2] = "one" } }) do
			helpers.assert_eq(trigger.set("disabled_apps", apps), false)
		end
		helpers.assert_eq(#port.writes(), 0)
	end)

	it("stores a detached copy of the list", {}, function(trigger)
		local apps = { "one" }
		trigger.set("disabled_apps", apps)
		apps[1] = "two"
		helpers.assert_eq(trigger.get("disabled_apps"), { "one" })
	end)
end)

helpers.describe("trigger settings: writes", function()
	local KEY_MS = path("debounce_ms")

	it("persists, publishes only the written value and reads the others again",
		{ stored = { [path("min_request_interval_ms")] = 100 } }, function(trigger, port)
			trigger.get("min_request_interval_ms")
			port.stored[path("min_request_interval_ms")] = 200
			helpers.assert_eq(trigger.set("debounce_ms", 300), true)
			helpers.assert_eq(port.writes(), { { "set", KEY_MS, 300 } })
			helpers.assert_eq(trigger.get("debounce_ms"), 300)
			helpers.assert_eq(trigger.get("min_request_interval_ms"), 200)
		end)

	it("keeps the live value when the write is refused", {}, function(trigger, port)
		port.accept = 1
		local accepted, reason = trigger.set_with_reason_notice("debounce_ms", 300)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(reason, "unconfirmed")
		helpers.assert_eq(trigger.get("debounce_ms"), 500)
	end)

	it("toggles a switch and refuses to toggle a number", {}, function(trigger, port)
		helpers.assert_eq(trigger.toggle("after_hotstring"), true)
		helpers.assert_eq(trigger.get("after_hotstring"), false)
		helpers.assert_eq(trigger.toggle("debounce_ms"), false)
		helpers.assert_eq(#port.writes(), 1)
	end)

	it("refuses an incomplete guarded write", {}, function(trigger, port)
		local source, admission = {}, function() end
		for _, case in ipairs({ { nil, admission }, { "source", nil }, { source, true } }) do
			helpers.assert_eq(trigger.set("debounce_ms", 300, case[1], case[2]), false)
		end
		port.set_many = nil
		helpers.assert_eq(trigger.set("debounce_ms", 300, source, admission), false)
		helpers.assert_eq(#port.writes(), 0)
	end)

	it("accepts a retained source without admission", {}, function(trigger, port)
		local source = {}
		helpers.assert_eq(trigger.set("debounce_ms", 300, source), true)
		local call = port.writes()[1]
		helpers.assert_eq(call[1], "set_many")
		helpers.assert_eq(call[2], { [KEY_MS] = 300 })
		helpers.assert_true(call[3] == source)
	end)

	it("reports whether this exact write showed a notice", {}, function(trigger, port)
		local committed, noticed = trigger.set_with_notice("debounce_ms", 300)
		helpers.assert_eq(committed, true)
		helpers.assert_eq(noticed, false)
		local call = port.writes()[1]
		helpers.assert_true(call[1] == "set_with_notice" and call[2] == KEY_MS and call[3] == 300)
		port.notify = true
		local _, again = trigger.set_with_notice("debounce_ms", 750)
		helpers.assert_eq(again, true)
	end)

	it("carries source, admission and receipt for a menu choice", {}, function(trigger, port)
		local source, admission = {}, function() return true end
		local committed, reason, noticed = trigger.set_with_reason_notice("debounce_ms", 300, source, admission)
		helpers.assert_eq(committed, true)
		helpers.assert_nil(reason)
		helpers.assert_eq(noticed, false)
		local call = port.writes()[1]
		helpers.assert_eq(call[1], "set_many_with_notice")
		helpers.assert_true(call[3] == source and call[4] == admission and call[5].admit == admission)
		port.notify = true
		local _, _, again = trigger.set_with_reason_notice("debounce_ms", 750, source, admission)
		helpers.assert_eq(again, true)
	end)

	it("forwards a caller's notice with its retained source", {}, function(trigger, port)
		local source, admission, notice = {}, function() end, {}
		helpers.assert_eq(trigger.set_with_source_notice("debounce_ms", 300, source, admission, notice), true)
		local call = port.writes()[1]
		helpers.assert_true(call[1] == "set_many_with_notice" and call[3] == source and call[5] == notice)
	end)

	it("drops the cache instead of publishing when the guard says no", { stored = { [KEY_MS] = 200 } },
		function(trigger, port)
			trigger.get("debounce_ms")
			helpers.assert_eq(trigger.set_with_source_notice("debounce_ms", 300, nil, nil, nil, function() return false end), true)
			port.stored[KEY_MS] = 750
			helpers.assert_eq(trigger.get("debounce_ms"), 750)
		end)

	it("leaves a cache replaced or changed during the write alone", {}, function(trigger, port)
		local values = { debounce_ms = 200 }
		port.during_write = function() trigger.restore_configuration({ values = values, defaults = {} }) end
		helpers.assert_eq(trigger.set("debounce_ms", 300), true)
		helpers.assert_eq(trigger.get("debounce_ms"), 200)
		port.during_write = function() values.debounce_ms = 1000 end
		helpers.assert_eq(trigger.set("debounce_ms", 300), true)
		helpers.assert_eq(trigger.get("debounce_ms"), 1000)
	end)
end)

helpers.describe("trigger settings: configuration ports", function()
	it("marks only accepted trigger leaves", {}, function(trigger)
		local marked = {}
		trigger.mark_config_reads({ [Keys.LLM_TRIGGER_DEBOUNCE_MS] = 1, [Keys.LLM_TRIGGER_AFTER_HOTSTRING] = false },
			function(key) marked[key] = true end)
		helpers.assert_eq(marked, { [Keys.LLM_TRIGGER_AFTER_HOTSTRING] = true })
	end)

	it("reloads, then restores the captured cache and defaults", { stored = { [path("debounce_ms")] = 200 } },
		function(trigger, port)
			trigger.get("debounce_ms")
			local snapshot = trigger.configuration_snapshot()
			port.stored = { [path("debounce_ms")] = 750 }
			helpers.assert_eq(trigger.reload_configuration(), true)
			helpers.assert_eq(trigger.get("debounce_ms"), 750)
			helpers.assert_eq(trigger.restore_configuration(snapshot), true)
			helpers.assert_eq(trigger.get("debounce_ms"), 200)
			trigger.restore_configuration({ values = {}, defaults = { debounce_ms = 1000 } })
			port.stored = {}
			helpers.assert_eq(trigger.get("debounce_ms"), 1000)
			trigger._reset()
			helpers.assert_eq(trigger.get("debounce_ms"), 500)
		end)
end)

helpers.describe("trigger settings: sparse lists, diagnostics and cost", function()
	it("refuses a list whose length matches its key count without being dense", {}, function(trigger, port)
		for _, extra in ipairs({ "extra", 5, 1.5, 0 }) do
			local apps = { nil, "two" }
			apps[extra] = "one"
			helpers.assert_eq(#apps, 2, "fixture: a border past the hole")
			helpers.assert_eq(trigger.set_disabled_apps(apps), false, tostring(extra))
		end
		helpers.assert_eq(#port.writes(), 0)
	end)

	it("hands the writer its own copy of the list", {}, function(trigger, port)
		local apps = { "one" }
		trigger.set("disabled_apps", apps)
		helpers.assert_true(port.writes()[1][3] ~= apps)
		helpers.assert_eq(port.writes()[1][3], apps)
	end)

	it("refuses an enum whose manifest entry is missing", { manifest = {
		default_for = function() return "wait" end,
		find_entry_by_path = function() return nil end,
	} }, function(trigger)
		helpers.assert_eq(trigger.set("while_hotstring_tooltip", "wait"), false)
	end)

	it("logs an unknown setting name", {}, function(trigger, _, world)
		trigger.get("nope")
		helpers.assert_true(world.errors[1]:find("Unknown trigger setting", 1, true) ~= nil)
	end)

	it("asks the manifest for a default only once", { manifest = (function()
		local manifest = { calls = 0 }
		manifest.default_for = function() manifest.calls = manifest.calls + 1; return 500 end
		return manifest
	end)() }, function(trigger)
		local manifest = require("menu.engine.manifest_reader")
		manifest.calls = 0
		trigger.set("debounce_ms", 300)
		trigger.set("debounce_ms", 200)
		helpers.assert_eq(manifest.calls, 1)
	end)

	it("indexes one published exclusion list once", { stored = { [APPS] = { "one" } } }, function(trigger)
		local identity = require("ai.engine.policy.app_identity")
		local original, builds = identity.exclusion_index, 0
		identity.exclusion_index = function(apps) builds = builds + 1; return original(apps) end
		local ok, err = pcall(function()
			trigger.is_app_disabled("one")
			trigger.is_app_disabled("two")
			helpers.assert_eq(builds, 1, "a keystroke does not rebuild the index")
			trigger.set_disabled_apps({ "two" })
			helpers.assert_eq(trigger.is_app_disabled("two"), true)
			helpers.assert_eq(trigger.is_app_disabled("one"), false)
			helpers.assert_eq(builds, 2)
		end)
		identity.exclusion_index = original
		if not ok then error(err, 0) end
	end)
end)
