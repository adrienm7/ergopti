--- _shared/layouts/engine/emulation/reload.lua

--- ==============================================================================
--- MODULE: Layout Emulation Reload
--- DESCRIPTION:
--- Builds the layout emulation session of the resolved settings: off when no
--- layout is emulated, else the layout's source compiled into a session (and
--- its source records into an extras session). A failure leaves the system
--- layout typing every key and says why.
---
--- FEATURES & RATIONALE:
--- 1. One build on both Lua drivers: the macOS and Linux layout emulations each
---    carried it. Each driver keeps its state, its key codes and what only it
---    adds to the session through two hooks.
--- 2. Pure over the driver's ports: the source, the key codes and the physical
---    key registry come from the driver.
--- ==============================================================================

local Emulation = require("layouts.engine.composer.keylayout_emulation")
local SourceEmulation = require("layouts.engine.composer.source_emulation")
local Settings = require("layouts.engine.emulation.settings")
local ShortcutLayout = require("layouts.engine.emulation.shortcut_layout")

local M = {}

--- Builds the session of the resolved settings.
--- @param deps table The driver's ports { source(id), keycodes(), registry(), shortcut_layouts() }.
--- @param settings table Resolved emulation settings.
--- @param hooks table|nil { configure(options, source) adds session options,
---   status(status, source) completes an active status }.
--- @param logger table The driver's logger.
--- @param tag string The driver's log tag.
--- @return boolean ok False when the layout cannot be emulated.
--- @return table state { session, extras, status = { active, id, error[, …] } }.
function M.build(deps, settings, hooks, logger, tag)
	hooks = hooks or {}
	if not Settings.active(settings) then
		logger.info(tag, "Layout emulation off: the system layout types every key.")
		return true, { status = { active = false, id = settings.id, error = nil } }
	end
	local source, source_err = deps.source(settings.id)
	if source == nil then
		logger.error(tag, "Layout '%s' cannot be emulated: %s — the system layout types every key.",
			settings.id, tostring(source_err))
		return false, { status = { active = false, id = settings.id, error = tostring(source_err) } }
	end
	local extras = nil
	local ok, built = pcall(function()
		local model = Emulation.load(source.text, deps.keycodes(), source.convention, { composer = source.composer })
		local session = Emulation.new_session(model, Emulation.row_map(deps.registry(), require("core.text.engine.json").is_null))
		local options = { base = settings.base, alt_gr = settings.alt_gr, layout = settings.layout,
			number_row = settings.number_row, edges = settings.edges,
			shortcut_cells = ShortcutLayout.cells(settings.shortcut_layout, deps.shortcut_layouts) }
		if hooks.configure then hooks.configure(options, source) end
		Emulation.configure(session, options)
		if source.emulation ~= nil then extras = SourceEmulation.new_session(SourceEmulation.compile(source.emulation)) end
		return session
	end)
	if not ok then
		logger.error(tag, "Layout '%s' cannot be emulated: %s — the system layout types every key.",
			settings.id, tostring(built))
		return false, { status = { active = false, id = settings.id, error = tostring(built) } }
	end
	local status = { active = true, id = settings.id, error = nil }
	if hooks.status then hooks.status(status, source) end
	logger.info(tag, "Layout emulation of '%s' on (base %s, AltGr %s, source records %s).", settings.id,
		tostring(settings.base), tostring(settings.alt_gr), tostring(extras ~= nil))
	return true, { session = built, extras = extras, status = status }
end

return M
