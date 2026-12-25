--- tests/support/diagnostics/swapped_fields.lua

--- ==============================================================================
--- MODULE: Swapped Table Fields
--- DESCRIPTION:
--- Runs a body with some fields of a live table replaced, then puts them back,
--- raising what the body raised.
--- ==============================================================================

--- Temporarily replaces fields of a table.
--- @param target table
--- @param fields table Field name to replacement.
--- @param body function
return function(target, fields, body)
	local saved = {}
	for key, value in pairs(fields) do saved[key] = { rawget(target, key) }; rawset(target, key, value) end
	local ok, err = pcall(body)
	for key, box in pairs(saved) do rawset(target, key, box[1]) end
	if not ok then error(err, 0) end
end
