--- common/layouts/engine/emulation/switch.lua

--- ==============================================================================
--- MODULE: Emulated Layout Switch (Shared)
--- DESCRIPTION:
--- Changes the emulated layout from a key, a gesture or a shortcut: the next or
--- the previous one of the « Layout to emulate » menu, the one used before, or
--- a given one. The layout of the system is another setting and never changes
--- here. macOS and Linux run this module; Windows runs its twin in
--- layouts/engine/keylayout/emulation_switch.ahk, and both replay
--- common/tests/corpus/layouts/emulation_switch_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. The layouts « next » walks are the rows of the menu: « None », the layout
---    in force and the ones chosen last (recents.lua).
--- 2. They are walked in the catalogue's order, never the menu's: each choice
---    moves to the head of the recent ones, so « next » read from that list
---    would only ever alternate between two layouts.
--- 3. One notice names the new layout, or says why nothing changed: the tray is
---    out of sight while one types.
--- 4. The driver's own write and reload are the menu's, so a change made here is
---    the same as one made there.
--- ==============================================================================

local FoldCollation = require("core.text.engine.fold_collation")
local LabelValue = require("core.i18n.engine.label_value")
local Menu = require("layouts.engine.emulation.menu")
local Recents = require("layouts.engine.emulation.recents")

local M = {}

M.NONE = "none"

M.NEXT = "next"
M.PREVIOUS = "previous"
M.LAST = "last"
M.GIVEN = "given"

-- Why nothing changes.
M.ALONE = "alone"
M.ABSENT = "absent"

-- What each reason says to the user.
local REASON_KEYS = { [M.ALONE] = "notify.emulated_layout_alone", [M.ABSENT] = "notify.emulated_layout_absent" }

local PORTS = { "settings", "choose", "read", "shared", "translate", "redraw", "notify" }
-- The driver's own modules, and what the switch asks each.
local OWNERS = { registry = "snapshot", emulation = "reload_if_started" }

local _ports = nil

--- The choice of an id the user can emulate now.
local function offered(catalogue, id)
	for _, choice in ipairs(catalogue) do
		if choice.value == id then return not choice.download_first and choice or nil end
	end
	return nil
end

--- The layouts « next » and « previous » walk.
--- @param catalogue table Array of { value, label, download_first? } (menu.lua catalogue).
--- @param current string The choice in force, "none" when nothing is emulated.
--- @param recents table The layouts chosen last.
--- @return table choices « None » and the menu's quick choices, in the catalogue's order.
function M.ring(catalogue, current, recents)
	local kept = { [M.NONE] = true }
	for _, id in ipairs(Recents.quick(current, recents, function(id) return offered(catalogue, id) ~= nil end)) do
		kept[id] = true
	end
	local choices = {}
	for _, choice in ipairs(catalogue) do
		if kept[choice.value] then choices[#choices + 1] = choice end
	end
	return choices
end

--- The layout a request changes to.
--- @param request string "next", "previous", "last" or "given".
--- @param state table { catalogue, current, recents } as M.ring takes them.
--- @param id string|nil The layout a "given" request names.
--- @return table|nil choice nil when nothing changes.
--- @return string|nil reason "alone": there is no other layout; "absent": the given one cannot be emulated.
function M.target(request, state, id)
	if request == M.GIVEN then
		local choice = offered(state.catalogue, id)
		if choice == nil then return nil, M.ABSENT end
		return choice
	end
	if request == M.LAST then
		for _, recent in ipairs(state.recents) do
			local choice = recent ~= state.current and offered(state.catalogue, recent)
			if choice then return choice end
		end
		if state.current ~= M.NONE then return offered(state.catalogue, M.NONE) end
		return nil, M.ALONE
	end
	if request ~= M.NEXT and request ~= M.PREVIOUS then
		error("unknown emulated layout request: " .. tostring(request), 2)
	end
	local ring = M.ring(state.catalogue, state.current, state.recents)
	if #ring < 2 then return nil, M.ALONE end
	local step = request == M.NEXT and 1 or -1
	for position, choice in ipairs(ring) do
		if choice.value == state.current then return ring[(position - 1 + step) % #ring + 1] end
	end
	error("the layout in force is missing from its own menu: " .. tostring(state.current))
end

--- Takes what the driver owns, once its menu can be drawn again. A menu that
--- starts again gives its own preferences, which replace those of the former one.
--- @param ports table {
---   settings() -> settings.lua's resolve result, choose(id) -> committed: the menu's write,
---   registry = the driver's layout registry, emulation = its layout emulation,
---   read(path) and shared(relative) as core/text/engine/fold_collation.lua takes them,
---   translate(key) -> string, redraw() draws the menu again, notify(text, level) }
function M.install(ports)
	if type(ports) ~= "table" then error("the emulated layout switch needs its ports", 2) end
	for _, name in ipairs(PORTS) do
		if type(ports[name]) ~= "function" then error("the emulated layout switch needs its " .. name .. " port", 2) end
	end
	for owner, operation in pairs(OWNERS) do
		if type(ports[owner]) ~= "table" or type(ports[owner][operation]) ~= "function" then
			error("the emulated layout switch needs its " .. owner, 2)
		end
	end
	_ports = ports
end

--- Forgets the ports (test seam).
function M._reset_for_test() _ports = nil end

local function installed()
	return _ports or error("the emulated layout switch is not installed", 3)
end

--- The rows of the « Layout to emulate » menu.
local function catalogue_now(ports, settings)
	return Menu.catalogue({ t = ports.translate, settings = settings, snapshot = ports.registry.snapshot(),
		fold = FoldCollation.load(ports.read, ports.shared) })
end

--- The layouts a binding may name, « None » first.
--- @return table choices Array of { value, label }.
function M.choices()
	local ports = installed()
	local choices = {}
	for _, choice in ipairs(catalogue_now(ports, ports.settings())) do
		if not choice.download_first then choices[#choices + 1] = { value = choice.value, label = choice.label } end
	end
	return choices
end

--- Changes the emulated layout and says which one is now in force.
--- @param request string "next", "previous", "last" or "given".
--- @param id string|nil The layout a "given" request names.
--- @return boolean changed Whether the asked layout is in force.
function M.run(request, id)
	local ports = installed()
	local t, settings = ports.translate, ports.settings()
	local current = settings.id or M.NONE
	local choice, reason = M.target(request, { current = current, recents = settings.recents,
		catalogue = catalogue_now(ports, settings) }, id)
	if choice == nil then
		ports.notify(t(REASON_KEYS[reason]), "warning")
		return false
	end
	local notice = LabelValue.compose(t, t("onboarding.layout.emulated_layout"), choice.label)
	if choice.value ~= current then
		if ports.choose(choice.value) ~= true then
			ports.notify(t("menu.layout.emulation_not_saved"), "error")
			return false
		end
		local reloaded = ports.emulation.reload_if_started()
		ports.redraw()
		if reloaded == false then
			ports.notify(notice .. " — " .. t("menu.layout.emulation_failed"), "error")
			return false
		end
	end
	ports.notify(notice, "info")
	return true
end

return M
