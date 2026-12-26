--- hotstrings/ui/hotstring_editor/save_validation.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Save Validation
--- DESCRIPTION:
--- Validates the complete bridge document before conversion can discard fields,
--- and keeps the drafts a refused save did not turn into hotstrings.
--- ==============================================================================

local ActionEntry = require("hotstrings.engine.matcher.action_entry")
local Json = require("core.text.engine.json")

local M = {}
local BOOLEAN_FIELDS = { "is_word", "auto_expand", "is_case_sensitive", "final_result", "is_case_sensitive_strict" }

--- Checks a dense sequence without trusting the length of a sparse table.
--- @param value any Candidate sequence.
--- @return boolean dense
local function is_sequence(value)
	if type(value) ~= "table" then return false end
	local count, length = 0, #value
	for key in pairs(value) do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > length then return false end
		count = count + 1
	end
	return count == length
end

--- Rejects malformed data as one document, never as a partial successful save.
--- @param data any Native bridge save payload.
--- @return boolean valid
--- @return string? reason Fixed diagnostic category, never payload content.
function M.validate(data)
	if type(data) ~= "table" then return false, "document" end
	if not is_sequence(data.sections_order) then return false, "section order" end
	if type(data.sections) ~= "table" then return false, "section map" end
	local seen = {}
	for _, name in ipairs(data.sections_order) do
		if type(name) ~= "string" or name == "" then return false, "section name" end
		if name ~= "-" then
			if seen[name] then return false, "duplicate section" end
			seen[name] = true
			local section = data.sections[name]
			if type(section) ~= "table" then return false, "section" end
			if section.description ~= nil and type(section.description) ~= "string" then return false, "description" end
			if not is_sequence(section.entries) then return false, "entry sequence" end
			for _, entry in ipairs(section.entries) do
				if type(entry) ~= "table" or type(entry.trigger) ~= "string" or type(entry.output) ~= "string" then
					return false, "entry"
				end
				for _, flag in ipairs(BOOLEAN_FIELDS) do
					if entry[flag] ~= nil and type(entry[flag]) ~= "boolean" then return false, "entry flag" end
				end
				if entry.template ~= nil and type(entry.template) ~= "boolean" then return false, "entry flag" end
				if entry.enabled ~= nil and type(entry.enabled) ~= "boolean" then return false, "entry flag" end
				local priority = entry.priority
				if priority ~= nil and (type(priority) ~= "number" or priority ~= priority or math.abs(priority) == math.huge) then
					return false, "priority"
				end
				local _, action_refusal = ActionEntry.fields(entry)
				if action_refusal then return false, "action" end
			end
		end
	end
	for name in pairs(data.sections) do
		if not seen[name] then return false, "unlisted section" end
	end
	return true
end

--- The drafts file the page asks to write, holding again every draft of the
--- present one that the new text drops. The page forgets a draft as soon as it
--- has sent its save; used while that save is refused, the only copy stays.
--- @param current string The present drafts file.
--- @param proposed string The text the page sends.
--- @return string text `proposed` itself when it drops nothing or either is no drafts file.
local function keep_drafts(current, proposed)
	local before, after = Json.decode_lossless(current), Json.decode_lossless(proposed)
	if not (type(before) == "table" and Json.is_array(before.drafts)
		and type(after) == "table" and Json.is_array(after.drafts)) then return proposed end
	local function identity(draft) return tostring(draft.at) .. "\0" .. tostring(draft.section) end
	local present, drafts, restored = {}, {}, false
	for _, draft in ipairs(after.drafts) do
		present[identity(draft)] = true
		drafts[#drafts + 1] = draft
	end
	for _, draft in ipairs(before.drafts) do
		if not present[identity(draft)] then
			drafts[#drafts + 1] = draft
			restored = true
		end
	end
	if not restored then return proposed end
	after.drafts = Json.array(drafts)
	return Json.encode(after)
end

--- Writes the drafts file the page sends.
--- @param files table The file system adapter.
--- @param path string The drafts file.
--- @param text string The text the page sends.
--- @param keep boolean Whether the last save was refused, so no draft may leave.
--- @return boolean written
function M.write_drafts(files, path, text, keep)
	if keep then
		local current, status = files.read_with_status(path)
		if status == "ok" then text = keep_drafts(current, text) end
	end
	return files.write(path, text) == true
end

return M
