--- tests/unit/ai/ui/menu/settings/test_scope_runtime_contract.lua

--- ==============================================================================
--- MODULE: LLM Scope Runtime Contract
--- DESCRIPTION:
--- Pins which values the scope runtime captures, what it publishes to each
--- native owner and in which order, and when it refuses or restores.
--- ==============================================================================

local helpers = require("tests.helpers")
local Manifest = require("menu.engine.manifest_reader")
local Preferences = require("settings.engine.preferences.preferences")
local ConfigKeys = require("settings.engine.keys")

local UNOWNED = {
	llm_backend = true, llm_model_mlx = true, llm_model_ollama = true, llm_active_profile = true,
	llm_user_profiles = true, llm_user_models = true, llm_arrow_nav_enabled = true, llm_enabled = true,
	llm_auto_profile_for_model = true,
}
local EXTRA = { "llm_model", "llm_display_model_name", "llm_backend_name" }

local function copy(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, child in pairs(v) do out[k] = copy(child) end
	return out
end

--- Installs the recording keymap owner of a world.
local function fake_keymap(w, state, event)
	local keymap = {
		get_llm_enabled = function()
			if w.control.get_enabled then return w.control.get_enabled() end
			return w.enabled
		end,
		set_llm_enabled = function(v)
			event("enabled", tostring(v))
			if w.control.set_enabled then return w.control.set_enabled(v) end
			w.enabled = v
			return true
		end,
		get_llm_runtime_setting = function(key)
			w.queried[key] = true
			if w.control.get then return w.control.get(key) end
			return true, copy(w.values[key])
		end,
	}
	local settable = {}
	for key in pairs(state) do settable[key] = true end
	for key in pairs(w.values) do settable[key] = true end
	settable.llm_enabled = nil
	for key in pairs(settable) do
		keymap["set_" .. key] = function(value)
			event("set", key)
			if w.control.set then return w.control.set(key, value) end
			w.values[key] = copy(value)
		end
	end
	keymap.set_llm_configuration_model = function(value)
		event("set", "configuration_model")
		w.values.llm_model = value
	end
	keymap.set_llm_model = function() event("set", "forbidden_model_setter") end
	w.keymap = keymap
end

--- Builds a runtime over recording native owners.
local function world(setup)
	setup = setup or {}
	local w = { logs = {}, labels = {}, events = {}, enabled = setup.enabled ~= false, values = {}, queried = {}, idle = true, control = {} }
	local function event(...) w.events[#w.events + 1] = table.concat({ ... }, ":") end
	w.event = event
	local state = {}
	for _, row in ipairs(Manifest.scope_operations("llm", "clear")) do
		local path = row.section .. "." .. row.key
		local key = Preferences.flat_key_for(path)
		state[key] = copy(Preferences.state_value_for(path, Manifest.default_for(path)))
		w.values[key] = copy(state[key])
	end
	state.llm_enabled = setup.wanted ~= false
	state.llm_model, state.llm_model_power = "old", 2
	state.llm_profile_shortcuts = { basic = { mods = { "ctrl" }, key = "B" } }
	w.values.llm_model, w.values.llm_display_model_name, w.values.llm_backend_name = "old", "Old", "Old backend"
	w.state = state
	w.core = { backend = setup.backend or "ollama", llm_model_ollama = "o", llm_model_mlx = "m",
		active_profile_id = "p", keep = "core" }
	w.shortcuts = { llm_profile_shortcuts = { basic = { mods = { "ctrl" }, key = "B" }, other = { key = "K" } } }
	fake_keymap(w, state, event)
	w.core_owner = {}
	w.shortcut_owner = {}
	local logger = package.loaded["core.logger.engine.logger"]
	logger.callback = function(module, label, fn, ...)
		w.labels[#w.labels + 1] = module .. "/" .. label
		return pcall(fn, ...)
	end
	w.runtime = require("ai.ui.menu.scope_runtime").new({
		state = state,
		keymap = w.keymap,
		core = setmetatable(w.core_owner, { __index = {
			configuration_snapshot = function()
				if w.control.snapshot then return w.control.snapshot() end
				return copy(w.core)
			end,
			apply_configuration = function(c)
				event("core")
				w.applied = c
				if w.control.core then return w.control.core() end
				return true
			end,
		} }),
		idle = function() return w.idle end,
		shortcuts = setmetatable(w.shortcut_owner, { __index = {
			configuration_snapshot = function()
				if w.control.shortcut_snapshot then return w.control.shortcut_snapshot() end
				return copy(w.shortcuts)
			end,
			apply_configuration = function(v)
				event("shortcuts")
				w.published_shortcuts = v
				if w.control.shortcuts then return w.control.shortcuts() end
				return true
			end,
		} }),
		reset_health = function()
			event("health")
			if w.control.health then return w.control.health() end
			return true
		end,
		model_power = function(m) return "power-" .. m end,
		display_model = function(m) return "shown-" .. m end,
		backend_label = function(b) return "label-" .. b end,
	})
	return w
end

local SHARED = { "ai.ui.menu.scope_runtime", "core.logger.engine.logger" }

--- Each case runs over its own logger and module instance.
local function case(name, body)
	helpers.it(name, function()
		helpers.with_fresh_modules(SHARED, function()
			local logger = {}
			for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success", "trace", "done" }) do
				logger[level] = function() end
			end
			package.loaded["core.logger.engine.logger"] = logger
			body()
		end)
	end)
end

local function row(path, value, delete)
	local section, key = path:match("^(.*)%.([^.]+)$")
	return { section = section, key = key, value = value, delete = delete }
end

helpers.describe("LLM scope runtime capture", function()
	case("queries exactly the native settings it owns plus the displayed identity", function()
		local w = world()
		local snapshot = w.runtime.capture()
		helpers.assert_not_nil(snapshot)
		local expected = {}
		for _, key in pairs(w.runtime.fields) do if not UNOWNED[key] then expected[key] = true end end
		for _, key in ipairs(EXTRA) do expected[key] = true end
		for key in pairs(expected) do
			helpers.assert_true(w.queried[key], "queried " .. key)
			helpers.assert_eq(snapshot.values[key].value == nil, w.values[key] == nil, key)
		end
		for key in pairs(w.queried) do helpers.assert_true(expected[key], "not owned: " .. key) end
		helpers.assert_eq(snapshot.enabled, true)
		helpers.assert_eq(snapshot.core.keep, "core")
		helpers.assert_eq(snapshot.values.llm_backend_name.value, "Old backend")
	end)

	case("detaches the captured state from later mutations", function()
		local w = world()
		local snapshot = w.runtime.capture()
		w.state.llm_profile_shortcuts.basic.key = "Z"
		w.state.llm_model_power = 9
		w.state.llm_model = "other"
		helpers.assert_eq(snapshot.state.llm_profile_shortcuts.basic.key, "B")
		helpers.assert_eq(snapshot.state.llm_model_power, 2)
		helpers.assert_eq(snapshot.state.llm_model, "old")
		helpers.assert_eq(snapshot.state.llm_debounce, w.state.llm_debounce)
	end)

	case("answers nothing while busy or while any native owner is unreadable", function()
		local cases = {
			function(w) w.idle = false end, function(w) w.idle = "yes" end,
			function(w) w.control.get_enabled = function() return "on" end end,
			function(w) w.control.shortcut_snapshot = function() return nil end end,
			function(w) w.control.snapshot = function() return "no" end end,
			function(w) w.control.get = function(key)
				if key == "llm_debounce" then return false, 1 end
				return true, 1 end end,
			function(w) w.control.get = function(key)
				if key == "llm_backend_name" then return "yes", "x" end
				return true, 1 end end,
		}
		for i, case in ipairs(cases) do
			local w = world()
			case(w)
			helpers.assert_eq(w.runtime.capture(), nil, "case " .. i)
		end
	end)
end)

helpers.describe("LLM scope runtime apply", function()
	case("refuses before any capture and while busy", function()
		local w = world()
		helpers.assert_eq(w.runtime.apply({}, {}), false)
		helpers.assert_eq(#w.events, 0)
		w.runtime.capture()
		w.idle = false
		helpers.assert_eq(w.runtime.apply({}, {}), false)
		helpers.assert_eq(#w.events, 0)
	end)

	case("publishes suspension, identity, settings, shortcuts, health and posture in order", function()
		local w = world()
		w.state.llm_user_profiles = { { id = "u" } }
		w.runtime.capture()
		helpers.assert_eq(w.runtime.apply({}, { row("llm.trigger.debounce_ms", 900) }), true)
		helpers.assert_eq(w.events[1], "enabled:false")
		helpers.assert_eq(w.events[2], "core")
		local n = #w.events
		helpers.assert_eq(w.events[n - 2], "shortcuts")
		helpers.assert_eq(w.events[n - 1], "health")
		helpers.assert_eq(w.events[n], "enabled:true")
		helpers.assert_eq(w.values.llm_debounce, 0.9)
		helpers.assert_eq(w.state.llm_debounce, 0.9)
		helpers.assert_eq(w.enabled, true)
		helpers.assert_eq(w.applied.keep, "core")
		helpers.assert_eq(w.applied.user_override_backend, true)
		helpers.assert_eq(w.applied.backend, w.state.llm_backend)
		helpers.assert_eq(w.applied.llm_model_mlx, w.state.llm_model_mlx)
		helpers.assert_eq(w.applied.llm_model_ollama, w.state.llm_model_ollama)
		helpers.assert_eq(w.applied.active_profile_id, w.state.llm_active_profile)
		helpers.assert_eq(w.applied[ConfigKeys.LEAF.USER_PROFILES][1].id, "u")
		local forbidden = table.concat(w.events, " ")
		for key in pairs(UNOWNED) do helpers.assert_true(not forbidden:find("set:" .. key .. " ", 1, true), key) end
		helpers.assert_true(not forbidden:find("forbidden_model_setter", 1, true))
	end)

	case("derives the displayed model from the selected backend", function()
		for _, case in ipairs({ { "mlx", "llm_model_mlx" }, { "ollama", "llm_model_ollama" }, { "api", "llm_model_ollama" } }) do
			local w = world()
			w.state.llm_backend, w.state.llm_model_mlx, w.state.llm_model_ollama = case[1], "from-mlx", "from-ollama"
			w.runtime.capture()
			helpers.assert_eq(w.runtime.apply({}, {}), true)
			local model = w.state[case[2]]
			helpers.assert_eq(w.state.llm_model, model, case[1])
			helpers.assert_eq(w.state.llm_model_power, "power-" .. model)
			helpers.assert_eq(w.values.llm_model, model)
			helpers.assert_eq(w.values.llm_display_model_name, "shown-" .. model)
			helpers.assert_eq(w.values.llm_backend_name, "label-" .. case[1])
		end
	end)

	case("enables only when it was enabled and is still wanted", function()
		for _, case in ipairs({ { true, true, true }, { true, false, false }, { false, true, false },
			{ false, false, false } }) do
			local w = world({ enabled = case[1], wanted = case[2] })
			w.runtime.capture()
			helpers.assert_eq(w.runtime.apply({}, {}), true)
			helpers.assert_eq(w.enabled, case[3])
		end
	end)
end)

helpers.describe("LLM scope runtime apply, part 2", function()
	case("applies deleted rows as manifest defaults and profile rows to shortcuts", function()
		local w = world()
		w.state.llm_debounce = 2.5
		w.values.llm_debounce = 2.5
		w.runtime.capture()
		helpers.assert_eq(w.runtime.apply({}, {
			row("llm.trigger.debounce_ms", 1234, true),
			row("llm.profiles.shortcuts.basic.mods", nil, true),
			row("llm.profiles.shortcuts.missing.key", nil, true),
		}), true)
		helpers.assert_eq(w.state.llm_debounce, Manifest.default_for("llm.trigger.debounce_ms") / 1000)
		helpers.assert_eq(w.state.llm_profile_shortcuts.basic.mods, nil)
		helpers.assert_eq(w.state.llm_profile_shortcuts.basic.key, "B")
		helpers.assert_eq(w.published_shortcuts.llm_profile_shortcuts.basic, nil)
		helpers.assert_eq(w.published_shortcuts.llm_profile_shortcuts.other.key, "K")
	end)

	case("accepts a state without any stored profile shortcut", function()
		local w = world()
		w.state.llm_profile_shortcuts = nil
		w.runtime.capture()
		helpers.assert_eq(w.runtime.apply({}, { row("llm.profiles.shortcuts.basic.key", nil, true) }), true)
		helpers.assert_eq(next(w.state.llm_profile_shortcuts), nil)
	end)

	case("rejects a path the scope does not own", function()
		for _, bad in ipairs({
			row("llm.profiles.shortcuts.basic.future", nil, true), row("llm.profiles.shortcuts.basic.key", "x", false),
			row("llm.unknown.thing", 1),
		}) do
			local w = world()
			w.runtime.capture()
			local ok, err = pcall(w.runtime.apply, {}, { bad })
			helpers.assert_eq(ok, false)
			helpers.assert_eq(tostring(err):gsub("^[^\n]-:%d+: ", ""), "unexpected LLM scope path")
			helpers.assert_eq(#w.events, 0)
		end
	end)

	case("keeps the state when any native owner refuses", function()
		local cases = {
			function(w) w.control.set_enabled = function(v) if v == false then return nil end; w.enabled = v; return true end end,
			function(w) w.control.core = function() return "accepted" end end,
			function(w) w.control.set = function() return false end end,
			function(w) w.control.set = function() return nil end end,
			function(w) w.control.set = function(k, v) w.values[k] = v end
				w.control.get = function(k) return false, w.values[k] end end,
			function(w) w.keymap.set_llm_debounce = nil end,
			function(w) w.keymap.set_llm_debounce = function() error("x") end end,
			function(w) w.control.shortcuts = function() return nil end end,
			function(w) w.control.health = function() return 1 end end,
			function(w) w.control.set_enabled = function(v) w.enabled = v; if v then return "ok" end; return true end end,
			function(w) w.control.set_enabled = function(v) if v == false then w.enabled = false end; return true end end,
		}
		for i, case in ipairs(cases) do
			local w = world()
			w.runtime.capture()
			case(w)
			local before = w.state.llm_debounce
			helpers.assert_eq(w.runtime.apply({}, { row("llm.trigger.debounce_ms", 900) }), false, "case " .. i)
			helpers.assert_eq(w.state.llm_debounce, before)
		end
	end)

	case("accepts a nil setter answer when the value really landed, with a detached copy", function()
		local w = world()
		w.control.set = function(key, value)
			w.values[key] = copy(value)
			if type(value) == "table" then value.mutated = true end
		end
		w.runtime.capture()
		helpers.assert_eq(w.runtime.apply({}, {}), true)
		for key, value in pairs(w.state) do
			if type(value) == "table" then helpers.assert_eq(value.mutated, nil, key) end
		end
	end)
end)

helpers.describe("LLM scope runtime native acknowledgements", function()
	case("refuses a missing owner callback without attempting it", function()
		for _, missing in ipairs({
			{ "Scoped prediction suspension", function(w) w.keymap.set_llm_enabled = nil end },
			{ "Scoped dormant identity", function(w) rawset(w.core_owner, "apply_configuration", "none") end },
			{ "Scoped shortcut settlement", function(w) rawset(w.shortcut_owner, "apply_configuration", "none") end },
		}) do
			local w = world()
			w.runtime.capture()
			missing[2](w)
			w.labels = {}
			helpers.assert_eq(w.runtime.apply({}, {}), false)
			for _, label in ipairs(w.labels) do
				helpers.assert_true(label ~= "menu_llm.scope/" .. missing[1], label)
			end
		end
	end)

	case("attempts no native write through a missing setter", function()
		local w = world()
		w.runtime.capture()
		-- The prediction suspension keeps its setter, so the settings are reached
		for _, key in pairs(w.runtime.fields) do
			if key ~= "llm_enabled" then w.keymap["set_" .. key] = nil end
		end
		w.keymap.set_llm_configuration_model = nil
		-- Outside the scope rows, yet applied in the same unordered traversal
		w.keymap.set_llm_display_model_name, w.keymap.set_llm_backend_name = nil, nil
		w.labels = {}
		helpers.assert_eq(w.runtime.apply({}, {}), false)
		for _, label in ipairs(w.labels) do
			helpers.assert_true(label ~= "menu_llm.scope/Scoped native setting", label)
		end
	end)

	case("labels each owner step", function()
		local w = world()
		w.runtime.capture()
		w.labels = {}
		helpers.assert_eq(w.runtime.apply({}, {}), true)
		helpers.assert_eq(w.labels[1], "menu_llm.scope/Scoped prediction suspension")
		helpers.assert_eq(w.labels[2], "menu_llm.scope/Scoped dormant identity")
		helpers.assert_eq(w.labels[3], "menu_llm.scope/Scoped native setting")
		helpers.assert_eq(w.labels[#w.labels - 1], "menu_llm.scope/Scoped shortcut settlement")
		helpers.assert_eq(w.labels[#w.labels], "menu_llm.scope/Scoped prediction posture")
	end)

	case("accepts a setter answering true and refuses false or a raise even when the value landed", function()
		for _, outcome in ipairs({ "true", "false", "raise" }) do
			local w = world()
			w.control.set = function(key, value)
				w.values[key] = copy(value)
				if outcome == "raise" then error("x") end
				return outcome == "true"
			end
			w.runtime.capture()
			helpers.assert_eq(w.runtime.apply({}, {}), outcome == "true", outcome)
		end
	end)

	case("cannot build without a preference owner for every cleared path", function()
		local Real = package.loaded["settings.engine.preferences.preferences"]
		package.loaded["ai.ui.menu.scope_runtime"] = nil
		package.loaded["settings.engine.preferences.preferences"] = { flat_key_for = function() return nil end }
		local ok, err = pcall(function()
			require("ai.ui.menu.scope_runtime").new({ state = {}, core = {}, keymap = {} })
		end)
		package.loaded["settings.engine.preferences.preferences"] = Real
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find(": LLM preference owner missing: llm.", 1, true) ~= nil
			or tostring(err):find("^LLM preference owner missing: llm%.") ~= nil, tostring(err))
	end)
end)

helpers.describe("LLM scope runtime restore", function()
	case("republishes the captured posture and state", function()
		local w = world({ enabled = false })
		local snapshot = w.runtime.capture()
		helpers.assert_eq(w.runtime.apply({}, { row("llm.trigger.debounce_ms", 900) }), true)
		w.events = {}
		w.state.llm_model, w.state.llm_model_power, w.state.llm_profile_shortcuts = "x", 5, {}
		helpers.assert_eq(w.runtime.restore(snapshot), true)
		helpers.assert_eq(w.state.llm_debounce, snapshot.state.llm_debounce)
		helpers.assert_eq(w.state.llm_model, "old")
		helpers.assert_eq(w.state.llm_model_power, 2)
		helpers.assert_eq(w.state.llm_profile_shortcuts.basic.key, "B")
		helpers.assert_eq(w.values.llm_debounce, snapshot.values.llm_debounce.value)
		helpers.assert_eq(w.values.llm_backend_name, "Old backend")
		helpers.assert_eq(w.published_shortcuts.llm_profile_shortcuts.basic.key, "B")
		helpers.assert_eq(w.applied.keep, "core")
		helpers.assert_eq(w.enabled, false)
	end)

	case("leaves the state alone when the native inverse refuses", function()
		local w = world()
		local snapshot = w.runtime.capture()
		w.state.llm_debounce = 7
		w.control.core = function() return false end
		helpers.assert_eq(w.runtime.restore(snapshot), false)
		helpers.assert_eq(w.state.llm_debounce, 7)
	end)
end)
