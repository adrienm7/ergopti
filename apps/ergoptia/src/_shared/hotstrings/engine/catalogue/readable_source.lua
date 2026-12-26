--- _shared/hotstrings/engine/catalogue/readable_source.lua

--- ==============================================================================
--- MODULE: What Can Be Read of a Broken Hotstring File (Shared)
--- DESCRIPTION:
--- One line with a quote never closed or a stray bracket makes the reader refuse
--- the whole file. The editors then list what the other lines say, so the user
--- still sees their hotstrings, and save nothing: that line is theirs.
--- ==============================================================================

local M = {}
local Reader = require("core.text.engine.toml_codec.reader")
local RecordScanner = require("core.text.engine.toml_codec.record_scanner")
local Logger = require("core.logger.engine.shim")
local LOG = "hotstrings.readable_source"

-- Written after a record to prove that the record spoils nothing that follows:
-- an entry, then a header the reader must still find.
local NEXT_SECTION = "ergopti_next_section"
local AFTER = '\n"ergopti_next_entry" = { output = "x" }\n[[' .. NEXT_SECTION .. "]]"

--- Whether the lines already kept still read with one more record. The reader is
--- stricter inside a section the metadata lists, so a record is never tried alone.
local function reads(kept, record)
	local before = table.concat(kept, "\n")
	local document, committed = Reader.parse_text(before .. "\n" .. record .. AFTER)
	return committed == true and document.sections[NEXT_SECTION] ~= nil
end

local function is_header(line)
	return line:match("^%s*%[.*%]%s*$") ~= nil or line:match("^%s*%[.*%]%s*#") ~= nil
end

--- The record that starts at one line: the line itself, or the lines a value
--- written over several of them takes, which never go past the next header.
--- @return string|nil record
--- @return integer last Its last line.
local function record_at(lines, first, kept)
	local record = lines[first]
	if reads(kept, record) then return record, first end
	for last = first + 1, #lines do
		if is_header(lines[last]) then break end
		record = record .. "\n" .. lines[last]
		if reads(kept, record) then return record, last end
	end
	return nil, first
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
	local kept, index, left_out = {}, 1, 0
	while index <= #lines do
		local record, last = record_at(lines, index, kept)
		if record then kept[#kept + 1] = record else left_out = left_out + 1 end
		index = last + 1
	end
	local readable, all = Reader.parse_text(table.concat(kept, "\n"))
	if all ~= true then return nil, left_out end
	return readable, left_out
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
