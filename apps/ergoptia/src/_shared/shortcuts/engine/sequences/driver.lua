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

--- What the tap-holds take from the lone modifier taps, for the editor.
--- @param modifiers table Array of { role, key } (key: the tap-hold key id, nil when it has none).
--- @param claims function (key) -> whether the tap-hold engine runs that key's taps.
--- @param label function (key) -> what one tap runs, nil when only a dance does.
--- @return table claimed Array of { role, key, label? }.
--- @return table free_roles The roles with at least one key left free.
function M.claimed_modifiers(modifiers, claims, label)
	local claimed, free, seen = {}, {}, {}
	for _, modifier in ipairs(modifiers) do
		if modifier.key ~= nil and claims(modifier.key) == true then
			claimed[#claimed + 1] = { role = modifier.role, key = modifier.key, label = label(modifier.key) }
		elseif not seen[modifier.role] then
			seen[modifier.role] = true
			free[#free + 1] = modifier.role
		end
	end
	table.sort(free)
	return claimed, free
end

--- The lifecycle owner of a driver adapter: one session at a time.
--- @param spec table { tag, logger, required = { dependency names }, build = function(deps) -> session }.
--- @return table owner { start(deps), reload(), stop(), suspend(on), session(), deps() }.
function M.owner(spec)
	assert(type(spec) == "table" and type(spec.build) == "function" and type(spec.required) == "table",
		"sequence driver: owner spec required")
	local session, deps, suspended = nil, nil, false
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
		session, deps, suspended = nil, nil, false
		spec.logger.info(spec.tag, "Shortcut sequences stopped.")
	end

	--- Lets every key through, or reads them again: the editor records keys that
	--- a running shortcut would otherwise take.
	--- @param on boolean
	function owner.suspend(on)
		if on and session ~= nil then session:cancel() end
		suspended = on == true
	end

	--- The running session, nil while there is none or it is suspended.
	function owner.session() return not suspended and session or nil end
	function owner.deps() return deps end
	return owner
end

--- What a window that draws the shortcuts reads (listing.lua), refused ones included.
--- @param driver string "macos" or "linux".
--- @param owner table The adapter's M.owner().
--- @param manifest table The driver's manifest reader.
--- @param read_config function () -> decoded config.toml, read only while nothing runs;
---   raises on an unreadable file.
--- @return table rows
function M.list(driver, owner, manifest, read_config)
	local session = owner.session()
	local options = session and session.options or Config.options((read_config()), {
		driver = driver, slots = M.assigned_slots(), manifest_default = manifest.default_for,
		manifest_rows = manifest.declared_section_entries,
	})
	return require("shortcuts.engine.sequences.listing").list(options, session ~= nil and owner.deps().active())
end

--- The ports of the sequence editor that read the same modules on every Lua driver.
--- @param driver string "macos" or "linux".
--- @param sequences table The driver's running shortcuts (suspend).
--- @param manifest table The driver's manifest reader.
--- @param layout_pairs function|nil () -> the modifier pairs the system switches the
---   keyboard layout with; nil on macOS, which does it with a key of its own.
--- @return table ports { driver, slots, manifest_default, manifest_rows, presets, suspend, layout_switch }.
function M.editor_ports(driver, sequences, manifest, layout_pairs)
	return {
		driver = driver,
		slots = M.assigned_slots,
		manifest_default = manifest.default_for,
		manifest_rows = manifest.declared_section_entries,
		presets = function(key) return manifest.find_declared_entry_by_path(key).preset_values end,
		suspend = sequences.suspend,
		layout_switch = function() return { pairs = layout_pairs and layout_pairs() or {}, stopped = false } end,
	}
end

return M
