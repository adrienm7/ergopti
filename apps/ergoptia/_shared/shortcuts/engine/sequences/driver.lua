--- _shared/shortcuts/engine/sequences/driver.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Driver Composition
--- DESCRIPTION:
--- Builds the sequence session of a Lua driver from its decoded config.toml
--- and its native effects: the which-key text and the unknown-continuation
--- notice are composed here, once, from the shared display; the driver only
--- says how to show a text, run an action and press a chord.
---
--- FEATURES & RATIONALE:
--- 1. macOS and Linux differ in how they read keys and show text, not in what
---    they say: one composition keeps the two drivers' words identical.
--- 2. Every effect is injected and checked at build time (fail fast).
--- ==============================================================================

local Config = require("shortcuts.engine.sequences.config")
local Display = require("shortcuts.engine.sequences.display")
local Session = require("shortcuts.engine.sequences.session")

local M = {}

local REQUIRED = {
	"driver", "decoded", "manifest_default", "manifest_rows", "modifier_tap_max_ms", "now", "schedule", "execute",
	"replay", "show_text", "hide_text", "notify", "translate", "action_label", "logger", "tag",
}

--- Builds a session.
--- @param spec table { driver, decoded, slots?, manifest_default(key), manifest_rows(section), modifier_tap_max_ms,
---   now(), schedule(fn, delay_ms), execute(action, binding_id), replay(step), show_text(title, body),
---   hide_text(), notify(title, message), translate(key), action_label(action), logger, tag }.
--- @return table session
--- @return table options The engine options read from the configuration.
function M.session(spec)
	assert(type(spec) == "table", "sequence driver: spec required")
	for _, name in ipairs(REQUIRED) do
		assert(spec[name] ~= nil, "sequence driver: missing " .. name)
	end
	local options = Config.options(spec.decoded, {
		driver = spec.driver, slots = spec.slots, manifest_default = spec.manifest_default,
		manifest_rows = spec.manifest_rows,
	})
	options.modifier_tap_max_ms = spec.modifier_tap_max_ms
	local leader = options.leader ~= "" and options.leader or nil
	local t = spec.translate
	local function keys(path)
		return Display.path(spec.driver, path, t, leader)
	end
	local session = Session.new(options, {
		tag = spec.tag,
		logger = spec.logger,
		now = spec.now,
		schedule = spec.schedule,
		fire = spec.execute,
		replay = spec.replay,
		hints_on = function(entries, path)
			local lines = {}
			for index, entry in ipairs(entries) do
				lines[index] = Display.hint_line(spec.driver, entry, t, spec.action_label)
			end
			spec.show_text(Display.fill(t("shortcut_sequences.waiting"), { keys = keys(path) }), table.concat(lines, "\n"))
		end,
		hide_hints = spec.hide_text,
		report_unknown = function(path)
			spec.notify(t("menu.shortcuts.sequences"), Display.fill(t("shortcut_sequences.unknown"), { keys = keys(path) }))
		end,
	})
	return session, options
end

--- The keyboard slots already assigned, which a first step may not take.
--- @return table slots Sorted slot ids bound to an action.
function M.assigned_slots()
	local slots = {}
	local ok, assignments = pcall(function() return require("shortcuts.engine.keyboard_shortcuts").get_assignments() end)
	if ok and type(assignments) == "table" then
		for slot, action in pairs(assignments) do
			if action ~= "none" then slots[#slots + 1] = slot end
		end
	end
	table.sort(slots)
	return slots
end

--- The lifecycle owner of a driver adapter: one session at a time.
--- @param spec table { tag, logger, required = { dependency names }, build = function(deps) -> session }.
--- @return table owner { start(deps), reload(), stop(), session(), deps() }.
function M.owner(spec)
	assert(type(spec) == "table" and type(spec.build) == "function" and type(spec.required) == "table",
		"sequence driver: owner spec required")
	local session, deps = nil, nil
	local owner = {}

	--- Starts the adapter; a second start is refused.
	function owner.start(given)
		if session ~= nil then error("shortcut sequences: start() called twice", 2) end
		for _, name in ipairs(spec.required) do
			assert(type(given) == "table" and type(given[name]) == "function",
				"shortcut sequences: missing dependency " .. name)
		end
		spec.logger.start(spec.tag, "Starting the shortcut sequences…")
		deps = given
		local built, result = pcall(spec.build, deps)
		if not built then
			deps = nil
			error("shortcut sequences: " .. tostring(result), 0)
		end
		session = result
		spec.logger.success(spec.tag, "Shortcut sequences started (%d first step(s)).", #session:first_steps())
	end

	--- Rebuilds the session after a configuration change.
	function owner.reload()
		if session == nil then return end
		session:stop()
		session = spec.build(deps)
		spec.logger.debug(spec.tag, "Shortcut sequences reloaded (%d first step(s)).", #session:first_steps())
	end

	--- Stops the adapter; start() may run again.
	function owner.stop()
		if session == nil then return end
		session:stop()
		session, deps = nil, nil
		spec.logger.info(spec.tag, "Shortcut sequences stopped.")
	end

	function owner.session() return session end
	function owner.deps() return deps end
	return owner
end

return M
