--- hotstrings/engine/catalogue/declared_order.lua

--- ==============================================================================
--- MODULE: Declared Order of a Category's Sections
--- DESCRIPTION:
--- A layout extension supplies some sections of a bundled category from its own file.
--- This puts their mappings where the category declares the section, whatever the
--- order in which the files were read.
--- ==============================================================================

local M = {}

--- Puts the sections an extension supplies where the category declares them. A tie between
--- two triggers goes to the first registered, and macOS and Windows register them there.
--- @param mappings table Mappings in the order of their sources.
--- @param categories table Categories by id, each with its declared `sections_order`.
--- @param sources table Loaded sources: paths, or tables whose `only_sections` names the
---   sections of `category` the file supplies.
--- @return table The mappings, those of a joined category together at its first one's place.
function M.apply(mappings, categories, sources)
	local joined = {}
	for _, source in ipairs(sources) do
		if type(source) == "table" and source.only_sections and source.category then joined[source.category] = true end
	end
	if next(joined) == nil then return mappings end
	local held = {}
	for _, mapping in ipairs(mappings) do
		if joined[mapping.group] then
			local sections = held[mapping.group] or {}
			held[mapping.group] = sections
			sections[mapping.section] = sections[mapping.section] or {}
			table.insert(sections[mapping.section], mapping)
		end
	end
	local ordered = {}
	local function take(group, section)
		for _, mapping in ipairs(held[group][section] or {}) do ordered[#ordered + 1] = mapping end
		held[group][section] = nil
	end
	for _, mapping in ipairs(mappings) do
		local group = mapping.group
		if not held[group] then
			ordered[#ordered + 1] = mapping
		elseif held[group][mapping.section] then
			for _, section in ipairs(categories[group].sections_order) do take(group, section) end
			-- A section its file declares in no order keeps the place it had.
			take(group, mapping.section)
		end
	end
	return ordered
end

return M
