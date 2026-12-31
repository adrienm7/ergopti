--- hotstrings/ui/hotstring_editor/page_preferences.lua

--- ==============================================================================
--- MODULE: Hotstring Editor — Preferences of the Page
--- DESCRIPTION:
--- What the personal hotstrings' page asks its host to keep, its values before
--- any choice, and what each of them may hold: the page is the least trusted
--- thing on the other side of the bridge.
--- ==============================================================================

local M = {}

--- The preferences the page may change.
M.KEYS = { "view", "side_form", "auto_close", "default_section" }

local KINDS = { view = "string", side_form = "boolean", auto_close = "boolean", default_section = "string" }

--- The preferences of a page nobody has set yet.
--- @param trigger_char string The magic key the page shows.
--- @return table
function M.new(trigger_char)
	return {
		trigger_char    = trigger_char,
		-- How the page draws its list: it knows the displays (common/ui/hotstring_editor/
		-- look/views.js), and draws its first one for a name it does not know.
		view            = "",
		-- Whether a wide window shows the form beside the list.
		side_form       = true,
		auto_close      = false,
		-- None: the first section.
		default_section = nil,
	}
end

--- Takes one value, when the preference may hold it.
--- @param prefs table The preferences, changed in place.
--- @param key string The preference.
--- @param value any Its new value.
--- @return boolean True when it was taken.
function M.take(prefs, key, value)
	local kind = KINDS[key]
	if not kind then return false end
	if type(value) ~= kind and not (key == "default_section" and value == nil) then return false end
	prefs[key] = value
	return true
end

return M
