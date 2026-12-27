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
--- 2. The loaders register a personal file through `M.registered`: a damaged
---    line costs only itself, is told by its number and stays in the file.
--- 3. A stretch is read behind the metadata and its section header only. The
---    whole of what was kept is read once more at the end, and if that refuses,
---    the file is gone through again behind everything kept.
--- ==============================================================================

local M = {}
local Reader = require("core.text.engine.toml_codec.reader")
local RecordScanner = require("core.text.engine.toml_codec.record_scanner")
local _ok_logger, Logger = pcall(require, "core.logger.engine.logger")
if not _ok_logger or type(Logger) ~= "table" then Logger = require("core.logger.engine.shim") end
local LOG = "hotstrings.readable_source"

-- A value left open is looked for no further than this.
local MAX_RECORD_LINES = 200

-- Written after a record to prove that the record spoils nothing that follows:
-- an entry, then a header the reader must still find.
local NEXT_SECTION = "ergopti_next_section"
local AFTER = '\n"ergopti_next_entry" = { output = "x" }\n[[' .. NEXT_SECTION .. "]]"
-- A file damaged throughout is told by its first line numbers only.
local MAX_TOLD_LINES = 20
-- The lines already told to the user, by file.
local announced = {}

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
function M.parse(content)
	if type(content) ~= "string" then return nil, 0, {} end
	local whole, committed = Reader.parse_text(content)
	if committed == true then return whole, 0, whole.refused_lines or {} end
	local lines = {}
	for line in (RecordScanner.unify_breaks(content) .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
	for _, full in ipairs({ false, true }) do
		local kept, kept_at, left_out = gather(lines, full)
		local readable, all = Reader.parse_text(table.concat(kept, "\n"))
		if all == true then
			local numbers = {}
			for _, line in ipairs(left_out) do numbers[#numbers + 1] = line end
			for _, line in ipairs(readable.refused_lines or {}) do numbers[#numbers + 1] = kept_at[line] end
			table.sort(numbers)
			return readable, #left_out, numbers
		end
	end
	return nil, 0, {}
end

--- @param numbers table Line numbers.
--- @return string The first of them, for a log line.
local function told(numbers)
	local text = table.concat(numbers, ", ", 1, math.min(#numbers, MAX_TOLD_LINES))
	if #numbers > MAX_TOLD_LINES then text = text .. " and " .. (#numbers - MAX_TOLD_LINES) .. " more" end
	return text
end

--- Tells the user once which lines of a file are left out, never their text. The
--- same lines are not told again at each reload; a repaired file forgets them.
--- @param path string
--- @param numbers table|nil
--- @param send function The driver's notice.
local function announce(path, numbers, send)
	local list = numbers and #numbers > 0 and told(numbers) or nil
	if list == nil or list == announced[path] then
		announced[path] = list
		return
	end
	local values = { ["1"] = path:match("[^/]*$"), ["2"] = list }
	local ok, sent = pcall(function()
		return send((require("core.i18n.engine.i18n").get("dialog.hotstrings.lines_left_out"):gsub("{(%d)}", values)))
	end)
	if ok and sent == true then announced[path] = list
	else Logger.error(LOG, "The notice about the lines left out could not be shown.") end
end

--- What a personal file gives those who only read it: every line but the damaged ones,
--- each told by its number, never by its text. Nothing is written.
--- @param path string The user's file.
--- @param projection table|nil The reader's document, when it accepted the file.
--- @param send function|nil function(text) -> boolean, the driver's notice; nil for a
---   reader that shows the damaged lines itself.
--- @return boolean ok Always true: this call replaces the reader's.
--- @return table|nil document nil when nothing of the file can be read.
--- @return boolean committed Whether there is a document.
function M.registered(path, projection, send)
	local document, numbers = projection, projection and projection.refused_lines
	if not projection then
		local content, status = require("core.text.engine.toml_codec.writer").read_classified(path)
		local _
		document, _, numbers = M.parse(status == "ok" and content or nil)
	end
	if document and numbers and #numbers > 0 then
		Logger.error(LOG, "Personal hotstrings: line(s) %s cannot be read and are left out; the others load.",
			told(numbers))
	end
	if document and send then announce(path, numbers, send) end
	return true, document, document ~= nil
end

--- What an editor lists when the codec or the reader refused a file: nil when no
--- line is at fault, so a valid file that failed to parse stays refused.
--- @param content string Source bytes.
--- @param valid boolean Whether the codec accepted them.
--- @param projection table|false The reader's document, when it accepted them.
--- @return table|nil document
function M.opening(content, valid, projection)
	if valid and projection then return projection end
	local readable, left_out, numbers = M.parse(content)
	if valid and left_out == 0 then return nil end
	Logger.warn(LOG, "Line(s) %s of the personal hotstrings cannot be read: the editor lists the others and saves nothing.",
		told(numbers))
	return readable
end

return M
