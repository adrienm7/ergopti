--- platform/focus/atspi/named_field.lua

--- ==============================================================================
--- MODULE: Field Named By Its Focus Event (Linux)
--- DESCRIPTION:
--- Reads the focused field of a window of Chrome from its last focus event instead of a
--- walk of the window. Its page keeps a field focused while the address bar has the focus,
--- and a large page holds more nodes than a walk may read, each one asked at each change.
---
--- WHY CHROME ALONE:
--- Watched on a real one (Chromium 159, 2026-12-31): each change of focus sends one event
--- for the object that has it, in the order they happen, and a page that moves its own
--- focus behind the address bar or a dialog sends none. Other toolkits name containers
--- too, so their windows are walked.
--- ==============================================================================

local M = {}

local ROLE_PASSWORD = 40
local TOOLKIT = "Chromium"

--- Whether an object below a node has the focus, nil when it cannot be told.
local function holds_focus(backend, node, depth, budget)
	local children = depth > 0 and backend.children(node)
	if type(children) ~= "table" then return nil end
	local found = false
	for _, child in ipairs(children) do
		if found == false then
			budget.nodes = budget.nodes - 1
			local focused = budget.nodes >= 0 and backend.focused(child)
			if focused == true then
				found = true
			elseif focused == nil or budget.nodes < 0 then
				found = nil
			else
				found = holds_focus(backend, child, depth - 1, budget)
			end
		end
		backend.release(child)
	end
	return found
end

--- Whether a node is in a window, below no password field.
local function is_inside(backend, node, window, depth)
	local owned, inside = {}, false
	for _ = 1, depth do
		node = backend.parent(node)
		if node == nil then break end
		owned[#owned + 1] = node
		inside = node == window
		if inside or backend.role(node) == ROLE_PASSWORD then break end
	end
	for _, ancestor in ipairs(owned) do backend.release(ancestor) end
	return inside
end

--- Reads the named object when the window is Chrome's and the object has its focus.
--- @param backend table The accessibility reads of atspi_focus.lua.
--- @param node any The object of the last focus event.
--- @param window any The active window.
--- @param limits table { depth, nodes } Bounds of the reads, as the walk's.
--- @return number|nil role nil when the window is another toolkit's, or the object has not the
---   focus, holds the object that has it, or is elsewhere.
--- @return table|nil identity
function M.read(backend, node, window, limits)
	if backend.toolkit(window) ~= TOOLKIT or backend.focused(node) ~= true then return nil end
	local role = backend.role(node)
	if type(role) ~= "number" or holds_focus(backend, node, limits.depth, { nodes = limits.nodes }) ~= false
		or not is_inside(backend, node, window, limits.depth) then return nil end
	local identity = backend.identity(node)
	if type(identity) ~= "table" then return nil end
	return role, identity
end

return M
