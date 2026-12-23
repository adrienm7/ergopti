--- _shared/updater/engine/minimum_system.lua

--- ==============================================================================
--- MODULE: Minimum System of a Release (Shared Lua)
--- DESCRIPTION:
--- Reads the oldest system a release runs on from its notes and compares it with
--- the running one, so an installed version neither offers nor installs a release
--- its own system cannot run. The line is written at publication from the app's
--- declared floors (_shared/updater/data/minimum_system.json).
---
--- FEATURES & RATIONALE:
--- 1. One line, two sources: the same text stands in the Markdown body of the
---    GitHub API and in the escaped HTML of the public Atom feed.
--- 2. Offered as before when unsure: a release without the line (every one before
---    it existed), a name this version does not know and a system whose version
---    cannot be read withhold nothing.
--- 3. PURE Lua (LuaJIT and 5.4): the driver injects the reader of its version.
---    The page and AHK ports replay the same minimum_system_vectors.json.
--- ==============================================================================

local M = {}

-- Pinned to minimum_system.json by test-minimum-system.cjs; read by
-- every version already installed, so never renamed.
M.LABEL = "Minimum system:"
M.MACOS = "macOS"
M.WEBKITGTK = "WebKitGTK"

local VERSION = "^%d+[%.%d]*$"





-- ===================================
-- ===================================
-- ======= 1/ Reading the Line =======
-- ===================================
-- ===================================

--- Whether the label at a position opens its line or its HTML paragraph: a
--- sentence that quotes it does not count.
--- @param text string
--- @param at number Position of the label.
--- @return boolean
local function opens_line(text, at)
	local before = text:sub(math.max(1, at - 4), at - 1)
	return before == "" or before:match("[\r\n>]$") ~= nil or before == "&gt;"
end

--- Reads the floors a release's notes state.
--- @param text any Release notes: Markdown, HTML or escaped HTML.
--- @return table floors name -> version, empty when the notes state none.
function M.parse(text)
	local floors = {}
	if type(text) ~= "string" then return floors end
	local from = 1
	while true do
		local first, last = text:find(M.LABEL, from, true)
		if not first then return floors end
		if opens_line(text, first) then
			-- The page's feed reader escapes the dots as Markdown
			local line = text:sub(last + 1):match("^[^\r\n<&]*"):gsub("\\", "")
			for entry in line:gmatch("[^,]+") do
				local name, version = entry:match("^%s*(%w+) (%S+)%s*$")
				if name and version:match(VERSION) then floors[name] = version end
			end
			return floors
		end
		from = last + 1
	end
end

--- The line that states some floors, for a list copy that keeps no notes.
--- @param floors table name -> version, as parse() returns it.
--- @return string|nil line Nil when there is none.
function M.line(floors)
	local entries = {}
	for name, version in pairs(floors) do entries[#entries + 1] = name .. " " .. version end
	if #entries == 0 then return nil end
	table.sort(entries)
	return M.LABEL .. " " .. table.concat(entries, ", ")
end





-- ========================================
-- ========================================
-- ======= 2/ Comparing the Systems =======
-- ========================================
-- ========================================

--- Whether a dotted version is below another, missing parts counting as zero.
--- @param current string
--- @param minimum string
--- @return boolean
local function is_below(current, minimum)
	local left, right = current:gmatch("%d+"), minimum:gmatch("%d+")
	while true do
		local a, b = left(), right()
		if a == nil and b == nil then return false end
		local x, y = tonumber(a or "0"), tonumber(b or "0")
		if x ~= y then return x < y end
	end
end

--- Why this system cannot run a release, or nil when it can or nothing says so.
--- @param text any The release's notes.
--- @param name string M.MACOS or M.WEBKITGTK.
--- @param current any The running version, nil when it cannot be read.
--- @return table|nil refusal { name, minimum, current }
function M.refusal(text, name, current)
	if type(current) ~= "string" or not current:match(VERSION) then return nil end
	local minimum = M.parse(text)[name]
	if not minimum or not is_below(current, minimum) then return nil end
	return { name = name, minimum = minimum, current = current }
end

return M
