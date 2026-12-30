--- tests/unit/shortcuts/engine/keyboard/keyboard_shortcuts_desk.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcuts Desk
--- DESCRIPTION:
--- Loads the real configurable-shortcut owner over its native ports only: a
--- registrar, the physical-key and ★ owners, the action catalogue, the timers,
--- the configuration proofs and a recording logger. Every port can be told to
--- refuse, raise or withdraw the module mid-call.
--- ==============================================================================

local helpers = require("tests.helpers")
local UserSlots = require("tests.support.shortcuts.user_slots")
local Json = require("core.text.engine.json")

local M = {}

local ENGINE = "ai.engine.prediction.engine"
local SUBJECT = "shortcuts.engine.keyboard_shortcuts"
local MODULES = {
	SUBJECT, "shortcuts.engine.ai_actions", "shortcuts.engine.refusal_retry", "shortcuts.engine",
	"shortcuts.engine.star_slot", "shortcuts.adapters.physical_shortcut_hook",
	"platform.input.hotkey_registrar", "core.fs.adapters.file_system", "core.fs.engine.paths",
	"core.logger.engine.logger", "core.events.timer_scheduler", "gestures.engine.actions",
	"settings.engine.preferences.preferences", "settings.engine.paths", "menu.engine.manifest_reader",
	"core.fs.adapters.storage", "keyboard.engine.keys.capslock_chord_evidence",
	"core.i18n.engine.i18n", ENGINE,
}

M.KEYS = {
	{ id = "a", label = "A" }, { id = "b", label = "B" }, { id = "space", label = "Space" },
	{ id = "quote" }, { id = "odd_one", label = "Odd" },
}

local function shared_file(relative)
	local file = assert(io.open("../_shared/" .. relative, "rb"))
	local content = file:read("*a")
	file:close()
	return content
end

local function install_registrar(ctx)
	local function acquire(kind, chord, callback, options)
		ctx.hook("bind", chord)
		local record = { chord = chord, callback = callback, options = options, kind = kind,
			enabled = true }
		ctx.binds[#ctx.binds + 1] = record
		if ctx.bind_raises == chord or ctx.bind_raises == true then error("native bind raised") end
		if ctx.bind_refuses == chord or ctx.bind_refuses == true then return nil, ctx.refusal end
		ctx.live[record] = true
		return record
	end
	package.loaded["platform.input.hotkey_registrar"] = {
		OS_REFUSAL = "os refused",
		bind = function(...) return acquire("bind", ...) end,
		bind_capslock_chord = function(...) return acquire("capslock", ...) end,
		unbind = function(handle)
			ctx.unbound[#ctx.unbound + 1] = handle
			ctx.hook("unbind", handle.chord)
			if ctx.unbind_raises then error("native unbind raised") end
			if ctx.unbind_refuses then return false end
			ctx.live[handle] = nil
			return true
		end,
		setEnabled = function(handle, enabled)
			ctx.hook("set_enabled", handle.chord)
			if ctx.enable_raises then error("native enable raised") end
			if ctx.enable_refuses then return false end
			handle.enabled = enabled
			return true
		end,
		physical_identity = function(mods, key)
			if ctx.no_identity then return nil end
			local sorted = {}
			for i, mod in ipairs(mods) do sorted[i] = tostring(mod):lower() end
			table.sort(sorted)
			return table.concat(sorted, "+") .. ":" .. tostring(key):lower()
		end,
		has_physical_conflict = function(mods, native, owner, binding)
			ctx.conflict_query = { mods = mods, native = native, owner = owner, binding = binding }
			return ctx.live_conflict == true
		end,
		replace_physical_claims = function(owner, rows)
			ctx.claims, ctx.claims_owner = rows, owner
			return ctx.claims_refused ~= true
		end,
	}
end

local function install_owners(ctx)
	package.loaded["shortcuts.adapters.physical_shortcut_hook"] = {
		new = function(model)
			ctx.physical_model = model
			ctx.physical_news = ctx.physical_news + 1
			return {
				start = function(spec)
					ctx.physical = spec
					ctx.hook("physical_start")
					if ctx.physical_raises then error("physical start raised") end
					return ctx.physical_refuses ~= true
				end,
				stop = function()
					ctx.physical_stops = ctx.physical_stops + 1
					return ctx.physical_stop_refuses ~= true
				end,
				has_debt = function() return ctx.physical_debt == true end,
			}
		end,
	}
	package.loaded["shortcuts.engine.star_slot"] = {
		start = function(spec)
			ctx.star = spec
			ctx.star_starts = ctx.star_starts + 1
			ctx.hook("star_start")
			return ctx.star_refuses ~= true
		end,
		stop = function()
			ctx.star_stops = ctx.star_stops + 1
			return ctx.star_stop_refuses ~= true
		end,
		reason = function() return ctx.star_reason end,
	}
	package.loaded["shortcuts.engine"] = {
		rebind_for_layout = function()
			ctx.rebinds = ctx.rebinds + 1
			if ctx.rebind_raises then error("rebind raised") end
			return true
		end,
	}
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, callback)
			local timer = { delay = delay, callback = callback }
			ctx.timers[#ctx.timers + 1] = timer
			return timer, true
		end,
		cancel = function(timer) timer.cancelled = true; return true end,
	}
end

local function install_world(ctx, options)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success", "done" }) do
		logger[level] = function(_, template, ...)
			ctx.logs[#ctx.logs + 1] = level .. ": " .. string.format(template, ...)
		end
	end
	logger.callback = function(_, label, fn, ...)
		ctx.callback_labels[#ctx.callback_labels + 1] = label
		return pcall(fn, ...)
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["gestures.engine.actions"] = {
		is_assignable = function(action) return type(action) == "string" and not action:find("^gone") end,
		execute_single = function(action, binding)
			ctx.hook("execute", action)
			ctx.executed[#ctx.executed + 1] = { action, binding }
			if ctx.execute_raises then error("action raised") end
			return ctx.execute_answer
		end,
		capture_parameter_delivery_guard = options.no_parameter_guard == nil and function()
			ctx.hook("capture_parameters")
			return function()
				ctx.hook("parameters")
				return ctx.parameters_answer
			end
		end or nil,
	}
	local catalogue = Json.decode(shared_file("shortcuts/data/actions/modifier_chords.json"))
	catalogue.keys = helpers.deep_copy and helpers.deep_copy(options.keys or M.KEYS)
		or { table.unpack(options.keys or M.KEYS) }
	if options.edit_catalogue then options.edit_catalogue(catalogue) end
	local physical = shared_file("layouts/data/keycodes/physical_keys.json")
	package.loaded["core.fs.engine.paths"] = { shared = function(relative) return relative end }
	package.loaded["core.fs.adapters.file_system"] = {
		read = function(path)
			if path == "shortcuts/data/actions/modifier_chords.json" then
				ctx.catalogue_reads = ctx.catalogue_reads + 1
				if options.catalogue_raw ~= nil then return options.catalogue_raw or nil end
				return Json.encode(catalogue)
			end
			if path == "layouts/data/keycodes/physical_keys.json" then
				ctx.physical_reads = ctx.physical_reads + 1
				if options.physical_raw ~= nil then return options.physical_raw or nil end
				return physical
			end
			return nil
		end,
	}
end

--- Stubs the off-keystroke proofs the preferences owner offers.
local function install_proofs(ctx, Preferences)
	Preferences.capture_source_delivery_guard = function(path)
		ctx.hook("capture_source")
		ctx.source_path = path
		return function()
			ctx.hook("source_guard")
			return ctx.source_answer
		end
	end
	Preferences.capture_disk_agreement_guard = function()
		ctx.hook("capture_disk")
		return function()
			ctx.hook("disk_guard")
			return ctx.disk_answer
		end
	end
	Preferences.source_snapshot = function()
		ctx.hook("snapshot")
		return ctx.snapshot
	end
end

--- Builds the desk for one scenario.
local function run(options, scenario)
	local prior_hs = _G.hs
	helpers.with_fresh_modules(MODULES, function()
		local ctx = {
			logs = {}, callback_labels = {}, binds = {}, live = {}, unbound = {}, executed = {}, timers = {},
			consulted = {}, store = options.store or {}, ai = { on = true }, writes = 0,
			refusal = "no handle", execute_answer = true, parameters_answer = true, source_answer = true,
			disk_answer = true, snapshot = { status = "ok", content = "source-1" },
			physical_news = 0, physical_stops = 0, star_starts = 0, star_stops = 0, rebinds = 0,
			catalogue_reads = 0, physical_reads = 0,
		}
		-- on[name] runs once a port is reached; consulted records the order.
		ctx.on = {}
		ctx.hook = function(name, detail)
			ctx.consulted[#ctx.consulted + 1] = name
			if ctx.on[name] then ctx.on[name](detail) end
		end
		package.loaded[ENGINE] = { get_llm_enabled = function() return ctx.ai.on end }
		install_registrar(ctx)
		install_owners(ctx)
		install_world(ctx, options)
		package.loaded["core.fs.adapters.storage"] = nil
		require("tests.support.layouts.keyboard_config_fixture").install(ctx.store, function()
			ctx.writes = ctx.writes + 1
			ctx.hook("publish")
			if ctx.publish_raises then error("publication refused") end
		end)
		install_proofs(ctx, require("settings.engine.preferences.preferences"))
		package.loaded["settings.engine.paths"].get = function(key)
			ctx.hook("config_path", key)
			return "keyboard-fixture-config"
		end
		local subject
		local ok, err = xpcall(function()
			subject = require(SUBJECT)
			scenario(subject, ctx)
		end, debug.traceback)
		if subject then
			ctx.unbind_refuses, ctx.unbind_raises = false, false
			pcall(subject.stop)
		end
		if not ok then error(err, 0) end
	end)
	_G.hs = prior_hs
end

--- Runs `scenario(subject, ctx)` over fresh real modules and restores them.
--- @param options table|nil { store, keys, catalogue_raw, edit_catalogue,
---   no_parameter_guard, physical_raw, shipped }: `shipped` keeps the emoji
---   combination every install binds, which the other cases do without.
--- @param scenario function
function M.run(options, scenario)
	options = options or {}
	return (options.shipped and run or UserSlots.only(run))(options, scenario)
end

--- The registrar record of a chord, the last bound one.
function M.bound(ctx, chord)
	local found
	for _, record in ipairs(ctx.binds) do
		if record.chord == chord then found = record end
	end
	return found
end

--- Whether a log line contains `needle`.
function M.logged(ctx, needle)
	for _, line in ipairs(ctx.logs) do
		if line:find(needle, 1, true) then return true end
	end
	return false
end

--- Every error and warning line.
function M.problems(ctx)
	local found = {}
	for _, line in ipairs(ctx.logs) do
		if line:find("^error: ") or line:find("^warn: ") then found[#found + 1] = line end
	end
	return found
end

function M.contains(text, needle)
	helpers.assert_true(type(text) == "string" and text:find(needle, 1, true) ~= nil,
		"expected '" .. needle .. "' in: " .. tostring(text))
end

return M
