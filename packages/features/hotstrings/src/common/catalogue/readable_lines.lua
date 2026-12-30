--- _shared/hotstrings/engine/catalogue/readable_lines.lua

--- ==============================================================================
--- MODULE: The Lines That Read in a Damaged Hotstring File (Shared)
--- DESCRIPTION:
--- Splits a text the reader refuses into the document its other lines give and the
--- numbers of the lines left out. readable_source.lua registers and tells them.
---
--- FEATURES & RATIONALE:
--- 1. The editors open on the thread that types: the longest stretch that reads
---    is found by halving, so a broken line costs a few reads of the file.
--- 2. A stretch is read behind the metadata and its section header only. The
---    whole of what was kept is read once more at the end, and if that refuses,
---    the file is gone through again behind everything kept.
--- 3. A pure function of the text: no file, no log, no desktop.
--- ==============================================================================

local M = {}
local Reader = require("core.text.engine.toml_codec.reader")
local RecordScanner = require("core.text.engine.toml_codec.record_scanner")

-- A value left open is looked for no further than this.
local MAX_RECORD_LINES = 200

-- Written after a record to prove that the record spoils nothing that follows:
-- an entry, then a header the reader must still find.
local NEXT_SECTION = "ergopti_next_section"
local AFTER = '\n"ergopti_next_entry" = { output = "x" }\n[[' .. NEXT_SECTION .. "]]"
--- Whether some lines read after their context. The reader is stricter inside a
--- section the metadata lists, so a line is never tried alone.
local function reads(context, text)
	local document, committed = Reader.parse_text(table.concat(context, "\n") .. "\n" .. text .. AFTER)
	return committed == true and document.sections[NEXT_SECTION] ~= nil
end

local function is_header(line)
	return line:match("^%s*%[.*%]%s*$") ~= nil or line:match("^%s*%[.*%]%s*#") ~= nil
end

--- Keeps a line that reads, and follows which lines the next ones depend on.
local function keep(state, line)
	state.kept[#state.kept + 1] = line
	if is_header(line) then
		state.in_meta = line:match("^%s*%[%[?_meta[%]%.]") ~= nil
		state.context = { table.concat(state.meta, "\n"), line }
		if state.in_meta then state.meta[#state.meta + 1] = line end
	elseif state.in_meta then
		state.meta[#state.meta + 1] = line
		state.context[#state.context + 1] = line
	end
end

--- How many lines from `first` read together: all of them, else by halving.
local function readable_stretch(lines, first, context)
	local low, high = 0, #lines - first + 1
	if reads(context, table.concat(lines, "\n", first)) then return high end
	while high - low > 1 do
		local middle = math.floor((low + high) / 2)
		if reads(context, table.concat(lines, "\n", first, first + middle - 1)) then low = middle else high = middle end
	end
	return low
end

--- The last line of the value a line leaves open: an array, an inline table or a
--- triple-quoted text. nil when the line opens none, or none closes it.
local function value_end(lines, first)
	local depth, quote = RecordScanner.advance(lines[first], 0, nil)
	if depth <= 0 and quote == nil then return nil end
	for last = first + 1, math.min(#lines, first + MAX_RECORD_LINES - 1) do
		depth, quote = RecordScanner.advance(lines[last], depth, quote)
		if depth <= 0 and quote == nil then return last end
	end
	return nil
end

--- @param lines table The physical lines.
--- @param full boolean Read each stretch behind everything kept.
--- @return table kept
--- @return table kept_at The number of each kept line in the file.
--- @return table left_out The numbers of the lines left out.
local function gather(lines, full)
	local state = { kept = {}, meta = {}, context = {}, in_meta = true }
	local index, kept_at, left_out = 1, {}, {}
	local function context() return full and state.kept or state.context end
	while index <= #lines do
		for _ = 1, readable_stretch(lines, index, context()) do
			kept_at[#kept_at + 1] = index
			keep(state, lines[index])
			index = index + 1
		end
		if index > #lines then break end
		local last = value_end(lines, index)
		if last and reads(context(), table.concat(lines, "\n", index, last)) then
			while index <= last do
				kept_at[#kept_at + 1] = index
				keep(state, lines[index])
				index = index + 1
			end
		else
			left_out[#left_out + 1], index = index, index + 1
		end
	end
	return state.kept, kept_at, left_out
end

--- Parses the lines of a file the reader can read, leaving the others out.
--- @param content string|nil Source bytes the reader or the codec refused.
--- @return table|nil document The reader's projection, to show and never to save.
--- @return integer left_out How many lines it could not read.
--- @return table numbers Every line missing from the document, in file order.
--- @return string|nil text The lines the document was read from.
function M.parse(content)
	if type(content) ~= "string" then return nil, 0, {} end
	local whole, committed = Reader.parse_text(content)
	if committed == true then return whole, 0, whole.refused_lines or {}, content end
	local lines = {}
	for line in (RecordScanner.unify_breaks(content) .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
	for _, full in ipairs({ false, true }) do
		local kept, kept_at, left_out = gather(lines, full)
		local text = table.concat(kept, "\n")
		local readable, all = Reader.parse_text(text)
		if all == true then
			local numbers = {}
			for _, line in ipairs(left_out) do numbers[#numbers + 1] = line end
			for _, line in ipairs(readable.refused_lines or {}) do numbers[#numbers + 1] = kept_at[line] end
			table.sort(numbers)
			return readable, #left_out, numbers, text
		end
	end
	return nil, 0, {}
end

return M
