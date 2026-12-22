--- _shared/hotstrings/engine/catalogue/palette_catalogue.lua

--- ==============================================================================
--- MODULE: Hotstring Palette Catalogue (Shared)
--- DESCRIPTION:
--- Builds the rows the hotstring palette lists from a driver's live mappings,
--- for the macOS and Linux hosts. A driver registers each hotstring several
--- times (its lower, Title and UPPER case, its no-break-space spelling): the
--- palette lists it once, by the spelling the user wrote.
---
--- FEATURES & RATIONALE:
--- 1. One row per hotstring: the first mapping of a (group, section, folded
---    trigger) wins, which is the source spelling since the drivers register
---    it before its case variants.
--- 2. A private output (personal information such as an IBAN) is never drawn
---    in the window: its row shows a mask, the insertion still types it.
--- 3. Rows that do not type a text (an action, a workflow, a template run at
---    fire time) are left out: the palette inserts text, it does not run them.
--- 4. Ids are positions in this build, so the session admits only a row the
---    page was offered; the host keeps the records to act on.
--- ==============================================================================

local M = {}

-- What a private output shows in the window instead of its text.
M.PRIVATE_MASK = "••••••"
local NO_BREAK_SPACES = { "\194\160", "\226\128\175" }

--- The trigger a mapping is listed under: its no-break spaces read as spaces.
--- @param trigger string
--- @return string
local function folded_trigger(trigger)
	local text = trigger
	for _, space in ipairs(NO_BREAK_SPACES) do text = text:gsub(space, " ") end
	return text:lower()
end

--- Builds the palette rows and the records they name.
--- @param mappings table Array of { trigger, output, group, section?, is_private?,
---   personal?, kind? } where kind is "text" (default), "keys", "action" or "template".
--- @param category_label function (group) -> string, the category's display name.
--- @return table entries Array of { id, trigger, output, category, category_label, personal? }.
--- @return table records Map id -> the mapping it lists.
function M.build(mappings, category_label)
	if type(mappings) ~= "table" or type(category_label) ~= "function" then
		error("The palette catalogue needs the mappings and the category label port.", 2)
	end
	local entries, records, seen, labels = {}, {}, {}, {}
	for _, mapping in ipairs(mappings) do
		local kind = mapping.kind or "text"
		if (kind == "text" or kind == "keys") and type(mapping.trigger) == "string" and mapping.trigger ~= ""
			and type(mapping.output) == "string" then
			local key = tostring(mapping.group) .. "\31" .. tostring(mapping.section) .. "\31" .. folded_trigger(mapping.trigger)
			if not seen[key] then
				seen[key] = true
				local id = "h" .. (#entries + 1)
				if labels[mapping.group] == nil then labels[mapping.group] = category_label(mapping.group) end
				entries[#entries + 1] = {
					id = id,
					trigger = mapping.trigger,
					output = mapping.is_private == true and M.PRIVATE_MASK or mapping.output,
					category = tostring(mapping.group),
					category_label = labels[mapping.group],
					personal = mapping.personal == true or nil,
				}
				records[id] = mapping
			end
		end
	end
	return entries, records
end

--- The categories the rows name, in their first appearance order.
--- @param entries table The rows M.build returned.
--- @return table Array of { id, label }.
function M.categories(entries)
	local list, seen = {}, {}
	for _, entry in ipairs(entries) do
		if not seen[entry.category] then
			seen[entry.category] = true
			list[#list + 1] = { id = entry.category, label = entry.category_label }
		end
	end
	return list
end

--- The ports of one palette session (palette_session.lua), the same on every
--- Lua driver: the rows it lists and what a chosen row does with its mapping.
--- @param host table { query? = the opening filter, mappings() -> the live
---   mappings, category_label(group) -> text, keys() -> the row keys,
---   clipboard = { read_for_preview, write }, past = { searches = array } kept by
---   the driver, type_record(mapping) -> scheduled, open_editor(intent) ->
---   opened, pause(minutes) -> started }.
--- @return table ports
function M.ports(host)
	local entries, records = {}, {}
	return {
		query = host.query,
		entries = function()
			entries, records = M.build(host.mappings(), host.category_label)
			return entries
		end,
		categories = function() return M.categories(entries) end,
		keys = host.keys,
		clipboard = function() return host.clipboard.read_for_preview() end,
		history = function() return host.past.searches end,
		remember = function(searches) host.past.searches = searches end,
		insert = function(entry) return host.type_record(records[entry.id]) end,
		copy = function(entry) return host.clipboard.write(records[entry.id].output) == true end,
		share = function(line) return host.clipboard.write(line) == true end,
		edit = function(entry) return host.open_editor({ kind = "edit", trigger = records[entry.id].trigger }) end,
		create = function(trigger, output)
			return host.open_editor({ kind = "create", trigger = trigger, output = output })
		end,
		pause = host.pause,
		cancel = function() end,
	}
end

return M
