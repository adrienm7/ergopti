--- _shared/hotstrings/engine/catalogue/readable_source.lua

--- ==============================================================================
--- MODULE: What Can Be Read of a Broken Hotstring File (Shared)
--- DESCRIPTION:
--- One line with a quote never closed or a stray bracket makes the reader refuse
--- the whole file. The editors then list what the other lines say, so the user
--- still sees their hotstrings, and save nothing: that line is theirs.
---
--- FEATURES & RATIONALE:
--- 1. The editors open on the thread that types: the longest stretch that reads
---    is found by halving, so a broken line costs a few reads of the file.
--- 2. A stretch is read behind the metadata and its section header only. The
---    whole of what was kept is read once more at the end, and if that refuses,
---    the file is gone through again behind everything kept.
--- ==============================================================================

local M = {}
local Reader = require("core.text.engine.toml_codec.reader")
local RecordScanner = require("core.text.engine.toml_codec.record_scanner")
local Logger = require("core.logger.engine.shim")
local LOG = "hotstrings.readable_source"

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
--- @return integer left_out
local function gather(lines, full)
	local state = { kept = {}, meta = {}, context = {}, in_meta = true }
	local index, left_out = 1, 0
	local function context() return full and state.kept or state.context end
	while index <= #lines do
		for _ = 1, readable_stretch(lines, index, context()) do
			keep(state, lines[index])
			index = index + 1
		end
		if index > #lines then break end
		local last = value_end(lines, index)
		if last and reads(context(), table.concat(lines, "\n", index, last)) then
			while index <= last do
				keep(state, lines[index])
				index = index + 1
			end
		else
			left_out, index = left_out + 1, index + 1
		end
	end
	return state.kept, left_out
end

--- Parses the lines of a file the reader can read, leaving the others out.
--- @param content string|nil Source bytes the reader or the codec refused.
--- @return table|nil document The reader's projection, to show and never to save.
--- @return integer left_out How many lines it could not read.
function M.parse(content)
	if type(content) ~= "string" then return nil, 0 end
	local whole, committed = Reader.parse_text(content)
	if committed == true then return whole, 0 end
	local lines = {}
	for line in (RecordScanner.unify_breaks(content) .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
	for _, full in ipairs({ false, true }) do
		local kept, left_out = gather(lines, full)
		local readable, all = Reader.parse_text(table.concat(kept, "\n"))
		if all == true then return readable, left_out end
	end
	return nil, 0
end

--- What an editor lists when the codec or the reader refused a file: nil when no
--- line is at fault, so a valid file that failed to parse stays refused.
--- @param content string Source bytes.
--- @param valid boolean Whether the codec accepted them.
--- @param projection table|false The reader's document, when it accepted them.
--- @return table|nil document
function M.opening(content, valid, projection)
	if valid and projection then return projection end
	local readable, left_out = M.parse(content)
	if valid and left_out == 0 then return nil end
	Logger.warn(LOG, "A line of the personal hotstrings cannot be read: the editor lists the others and saves nothing.")
	return readable
end

return M
