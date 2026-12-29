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
--- 2. The loaders register a personal file through `registered`: a damaged
---    line costs only itself, is told by its number and stays in the file.
--- 3. The user's copy of a shipped category, an extension pack and a file an
---    extension binds load the same way; one nothing can be read from leaves
---    the shipped category in its place.
--- 4. A stretch is read behind the metadata and its section header only. The
---    whole of what was kept is read once more at the end, and if that refuses,
---    the file is gone through again behind everything kept.
--- 5. Only a damaged file is stood in for: a missing one stays refused.
--- 6. This module touches no file and no desktop: a driver gives `M.new` the
---    ports that read, find the shipped catalogue and notify.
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

--- @param numbers table Line numbers.
--- @return string The first of them, for a log line.
local function told(numbers)
	local text = table.concat(numbers, ", ", 1, math.min(#numbers, MAX_TOLD_LINES))
	if #numbers > MAX_TOLD_LINES then text = text .. " and " .. (#numbers - MAX_TOLD_LINES) .. " more" end
	return text
end

--- @param key string Translation key.
--- @param values table The values of its numbered placeholders.
--- @param send function The driver's notice.
--- @return boolean shown
local function tell_user(key, values, send)
	local ok, sent = pcall(function()
		return send((require("core.i18n.engine.i18n").get(key):gsub("{(%d)}", values)))
	end)
	if ok and sent == true then return true end
	Logger.error(LOG, "The notice about a damaged hotstring file could not be shown.")
	return false
end

--- Tells the user once which lines of a file are left out, never their text. The
--- same lines are not told again at each reload; a repaired file forgets them.
local function announce(state, path, numbers)
	local list = numbers and #numbers > 0 and told(numbers) or nil
	if list == nil or list == state.announced[path] then
		state.announced[path] = list
		return
	end
	local shown = table.concat(numbers, ", ", 1, math.min(#numbers, MAX_TOLD_LINES))
	if #numbers > MAX_TOLD_LINES then shown = shown .. ", …" end
	local values = { ["1"] = path:match("[^/]*$"), ["2"] = shown }
	if tell_user("dialog.hotstrings.lines_left_out", values, state.ports.send) then state.announced[path] = list end
end

--- Tells the user once that nothing of a file can be read.
local function announce_file(state, path)
	if state.announced[path] == "file" then return end
	if tell_user("dialog.hotstrings.file_left_out", { ["1"] = path:match("[^/]*$") }, state.ports.send) then
		state.announced[path] = "file"
	end
end

--- @see registered in the object M.new returns.
local function registered(state, path, projection)
	local document, numbers = projection, projection and projection.refused_lines
	if not projection then
		local content, status = state.ports.read(path)
		local _
		document, _, numbers = M.parse(status == "ok" and content or nil)
	end
	if document and numbers and #numbers > 0 then
		Logger.error(LOG, "Personal hotstrings: line(s) %s cannot be read and are left out; the others load.",
			told(numbers))
	end
	return true, document, document ~= nil, numbers
end

--- @param path string
--- @return string path Without its "folder/.." detours.
local function collapsed(path)
	local count
	repeat path, count = path:gsub("/[^/]+/%.%./", "/", 1) until count == 0
	return path
end

--- @return string|nil root The shipped catalogue folder, with its final slash.
local function shipped_root(state)
	local root = state.ports.shipped_root()
	return root and collapsed(root:gsub("/+$", "") .. "/")
end

--- Whether a file is one of this build's own, which is read as a whole.
local function is_shipped(state, path)
	local root = shipped_root(state)
	return root ~= nil and collapsed(path):sub(1, #root) == root
end

--- The shipped file of a category: its own name, or <language>/<stem>.
--- @param path string The user's file.
--- @param category string|nil Runtime category; nil for the file's stem.
--- @return string|nil
local function counterpart(state, path, category)
	local root = shipped_root(state)
	category = category or path:match("([^/]+)%.toml$")
	if not root or not category then return nil end
	for _, name in ipairs({ category, (category:gsub("_", "/", 1)) }) do
		local _, status = state.ports.read(root .. name .. ".toml")
		if status == "ok" then return root .. name .. ".toml" end
	end
	return nil
end

--- @return boolean Whether lines were left out and not one hotstring remains.
local function carries_nothing(document, numbers)
	if not document then return true end
	if not numbers or #numbers == 0 then return false end
	for _, section in pairs(document.sections or {}) do
		if type(section) == "table" and section.entries and #section.entries > 0 then return false end
	end
	return true
end

--- What a file this build did not ship gives the registry; not committed when it
--- gives nothing to register, so that what the driver can put in its place stays.
local function admitted(state, category, path, projection, refuse_empty)
	local _, document, _, numbers = registered(state, path, type(projection) == "table" and projection or nil)
	if carries_nothing(document, numbers) and refuse_empty then
		announce(state, path, numbers)
		return true, nil, false
	end
	if not document or (carries_nothing(document, numbers) and counterpart(state, path, category)) then
		return true, nil, false
	end
	announce(state, path, numbers)
	return true, document, true
end

--- A missing file is a broken installation, not a damaged one.
local function is_missing(state, path)
	local _, status = state.ports.read(path)
	return status == "absent"
end

--- @see stand_in in the object M.new returns.
local function stand_in(state, category, path, parse)
	local shipped = not is_shipped(state, path) and not is_missing(state, path) and counterpart(state, path, category)
	if not shipped then return nil end
	local ok, document, committed = pcall(parse, shipped)
	if not ok or committed ~= true then return nil end
	Logger.error(LOG, "'%s' cannot be read: the shipped category is used instead.", path:match("[^/]*$"))
	announce_file(state, path)
	return document
end

--- @see read in the object M.new returns.
local function read(state, category, path, parse, refuse_empty)
	local ok, document, committed = pcall(parse, path)
	if is_shipped(state, path) then return ok, document, committed end
	return admitted(state, category, path, ok and committed == true and document or nil, refuse_empty)
end

--- What a broken bound file still gives: the sections that read.
local function damaged_bound(state, source, whole)
	local _, document, _, numbers = registered(state, source.path, whole)
	local names = {}
	for _, name in ipairs(source.sections) do
		if document and (document.sections or {})[name] then names[#names + 1] = name end
	end
	if document then announce(state, source.path, numbers)
	else announce_file(state, source.path) end
	local refusal = #names < #source.sections
		and "cannot parse the bound file '" .. source.path .. "': the category keeps its own sections." or nil
	return document or {}, names, refusal
end

--- @see bound in the object M.new returns.
local function bound(state, source, parse)
	local ok, data, committed = pcall(parse, source.path)
	local whole = ok and committed == true and type(data) == "table" and data or nil
	if whole and not whole.refused_lines then return whole, source.sections end
	if not whole and is_missing(state, source.path) then
		return nil, nil, "cannot parse the bound file '" .. source.path .. "': the file is missing."
	end
	return damaged_bound(state, source, whole)
end

--- The reading of the files a driver registers, over that driver's ports.
--- @param ports table { read = function(path) -> content, status ("ok" when read),
---   shipped_root = function() -> folder|nil of the shipped catalogue,
---   exists = function(path) -> boolean, send = function(text) -> boolean shown }.
--- @return table The reading object.
function M.new(ports)
	for _, name in ipairs({ "read", "shipped_root", "send" }) do
		assert(type(ports) == "table" and type(ports[name]) == "function",
			"readable_source.new needs the '" .. name .. "' port")
	end
	local state = { ports = ports, announced = {} }
	local reading = {}

	--- What a personal file gives those who only read it: every line but the damaged
	--- ones, each told by its number, never by its text. Nothing is written.
	--- @param path string The user's file.
	--- @param projection table|nil The reader's document, when it accepted the file.
	--- @return boolean ok Always true: this call replaces the reader's.
	--- @return table|nil document nil when nothing of the file can be read.
	--- @return boolean committed Whether there is a document.
	--- @return table|nil numbers The lines left out of the document.
	function reading.registered(path, projection) return registered(state, path, projection) end

	--- Reads one catalogue file for a registry: a shipped one as a whole, any other
	--- line by line.
	--- @param category string|nil Runtime category.
	--- @param path string
	--- @param parse function The reader's parse(path).
	--- @param refuse_empty boolean|nil Whether a file damage left without a hotstring
	---   stays uncommitted: the driver holds a healthy version, or can do without it.
	--- @return boolean ok
	--- @return table|nil document
	--- @return boolean committed
	function reading.read(category, path, parse, refuse_empty) return read(state, category, path, parse, refuse_empty) end

	--- The shipped category that takes the place of a file nothing can be read from.
	--- @return table|nil document nil when the category is not a shipped one.
	function reading.stand_in(category, path, parse) return stand_in(state, category, path, parse) end

	--- `read`, else the shipped category.
	function reading.load(category, path, parse)
		local ok, document, committed = read(state, category, path, parse)
		if committed ~= true then
			local shipped = stand_in(state, category, path, parse)
			if shipped then return true, shipped, true end
		end
		return ok, document, committed
	end

	--- A file an extension binds into a shipped category. A healthy one must carry
	--- every bound section; a broken one gives what reads, and the category keeps
	--- its own sections for the rest.
	--- @param source table { path, sections }.
	--- @param parse function The reader's parse(path).
	--- @return table|nil document nil when the file is missing: the caller refuses.
	--- @return table|nil names The sections to take from it.
	--- @return string|nil refusal What the caller logs when a section cannot be taken.
	function reading.bound(source, parse) return bound(state, source, parse) end

	return reading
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

--- Why an editor opened on a file refuses to save over it. A damaged file stays
--- refused until its line is corrected, so the text names that line; only a file
--- without a fault is said to be held by another program.
--- @param content string|nil The bytes the editor opened on.
--- @param translate function translate(key) -> text.
--- @return string
function M.save_refusal(content, translate)
	if type(content) ~= "string" then return translate("editor.hotstrings.err_write") end
	local _, _, numbers = M.parse(content)
	if numbers[1] then return (translate("editor.hotstrings.err_file_line"):gsub("{1}", tostring(numbers[1]))) end
	local valid, document = pcall(function() return require("core.text.engine.toml_codec").decode(content) end)
	return translate(valid and type(document) ~= "table" and "editor.hotstrings.err_file_invalid"
		or "editor.hotstrings.err_write")
end

return M
