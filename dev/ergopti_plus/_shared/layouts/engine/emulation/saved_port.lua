--- _shared/layouts/engine/emulation/saved_port.lua

--- ==============================================================================
--- MODULE: Saved Layout Sources Port (Shared)
--- DESCRIPTION:
--- The port the « Layout to emulate » menu (layouts/engine/emulation/menu.lua)
--- reads the layouts saved from the layout editor through, on macOS and Linux:
--- the list the picker shows (read from the driver's layout registry at each
--- opening) and the choice of one, which stores what the editor compiled from
--- it in the composer's slot, then makes the composed layout the emulated one
--- with the menu's own write. Windows does the same in
--- windows/layouts/ui/menu/layout.ahk.
---
--- FEATURES & RATIONALE:
--- 1. Fail fast: a registry without the saved-source operations or the
---    composer's settings raises when the menu is built, never a picker that
---    silently lacks the user's layouts.
--- 2. The composer's store answers at once (its writes are synchronous); an
---    answer that does not come before the call returns is a defect it raises.
--- ==============================================================================

local M = {}

--- Builds the port.
--- @param registry table The driver's layout registry (saved_sources,
---   emulate_saved_source, composer_settings).
--- @param choose function choose(id) -> committed: the menu's write of the emulated layout.
--- @return table port { list, choose, composer_id }
function M.new(registry, choose)
	if type(registry) ~= "table" or type(registry.saved_sources) ~= "function"
		or type(registry.emulate_saved_source) ~= "function" or type(registry.composer_settings) ~= "function" then
		error("saved_port.new: the layout registry has no saved layout source operations", 2)
	end
	if type(choose) ~= "function" then error("saved_port.new: the menu's choose is required", 2) end
	local composer, composer_err = registry.composer_settings()
	if not composer then error("saved_port.new: the composer settings are unreadable: " .. tostring(composer_err), 2) end
	return {
		composer_id = composer.id,
		list = function() return registry.saved_sources() end,
		--- Emulates one saved source.
		--- @param file string The source's file name.
		--- @return boolean committed
		choose = function(file)
			local settled, stored, id = false, false, nil
			registry.emulate_saved_source(file, function(ok, _code, _detail, stored_id)
				settled, stored, id = true, ok == true, stored_id
			end)
			if not settled then error("saved_port: the composer's store did not answer at once", 0) end
			-- The registry logged why the source could not be stored; the picker says it.
			if not stored then return false end
			return choose(id) == true
		end,
	}
end

return M
