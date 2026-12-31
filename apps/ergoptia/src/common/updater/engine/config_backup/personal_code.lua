--- common/updater/engine/config_backup/personal_code.lua

--- ==============================================================================
--- MODULE: Personal Code of a Saved Configuration (Shared)
--- DESCRIPTION:
--- Knows the files of a saved configuration that would run on this computer, and brings
--- them in only when someone agreed. The Windows mirror is windows/updater/engine/config_backup_code.ahk.
---
--- FEATURES & RATIONALE:
--- 1. Only code that differs from what is here, byte for byte, needs an answer. Code only
---    another system runs needs one too: a settings folder shared with a computer of that
---    system would carry it there with nobody asked. The answer is for the code of every system.
--- 2. A person who refuses the code of a file did not agree that its settings start their
---    own code either: a switch that was off stays off.
--- 3. A key bound to an action that starts a program is code too: its value is a line of the
---    settings, named « <binding>__<action> » on every system. The actions are those the
---    catalogue marks `launches`.
--- 4. The result is read again before it is accepted. A spelling the program could read as
---    the switch, and that the writer does not own, refuses the settings.
--- ==============================================================================

local M = {}

local Codec = require("core.text.engine.toml_codec.codec")
local KeyPath = require("core.text.engine.toml_codec.key_path")
local Writer = require("core.text.engine.toml_codec.writer")

--- Reads what personal code is from the shared rules.
--- @param block any The personal_code block.
--- @param extensions table The extensions a backup copies.
--- @param is_name function Whether a value names one folder entry.
--- @param system string "windows", "macos" or "linux": the computer that reads the rules.
--- @return table|nil code { system, extensions = the list of each system, files, settings_file, switches }
--- @return string|nil error
function M.rules(block, extensions, is_name, system)
	local runs = type(block) == "table" and type(block.extensions) == "table" and block.extensions[system]
	if type(runs) ~= "table" or #runs == 0
		or type(block.files) ~= "table" or type(block.switches) ~= "table" or not is_name(block.settings_file) then
		return nil, "config_backup does not say what personal code is"
	end
	for _, listed in pairs(block.extensions) do
		for _, extension in ipairs(listed) do
			if not M.ends_with(extensions, "a" .. extension) then
				return nil, "config_backup copies no file of a code extension"
			end
		end
	end
	for _, file in ipairs(block.files) do
		if not is_name(file) or not M.ends_with(extensions, file) then
			return nil, "config_backup copies no such file of personal code"
		end
	end
	return { system = system, extensions = block.extensions, files = block.files, settings_file = block.settings_file, switches = block.switches }
end

--- Whether a file name ends with one of these extensions.
--- @param extensions table Lowercase, each with its dot.
--- @param name string
--- @return boolean
function M.ends_with(extensions, name)
	local lower = name:lower()
	for _, extension in ipairs(extensions) do
		if #lower > #extension and lower:sub(-#extension) == extension then return true end
	end
	return false
end

--- The last part of a "/"-separated path, in lowercase.
local function name_of(path) return path:match("[^/]*$"):lower() end

--- The systems that run a file, by name; nil when it is no code.
local function runners(code, path)
	local everywhere, found = false, {}
	for _, file in ipairs(code.files) do everywhere = everywhere or name_of(path) == file end
	for system, extensions in pairs(code.extensions) do
		if everywhere or M.ends_with(extensions, path) then found[system] = true end
	end
	return next(found) and found or nil
end

--- Every value whose path is the switch in some letter case.
--- @return table found { { path = string, value = any } }
local function spelled(document, segments)
	local nodes = { { path = "", value = document } }
	for _, segment in ipairs(segments) do
		local deeper = {}
		for _, node in ipairs(nodes) do
			for key, value in pairs(type(node.value) == "table" and node.value or {}) do
				if type(key) == "string" and key:lower() == segment:lower() then
					deeper[#deeper + 1] = { path = node.path .. "." .. key, value = value }
				end
			end
		end
		nodes = deeper
	end
	return nodes
end

--- A settings text after some writes.
--- @return string|nil text, string|nil detail
local function rewritten(text, updates)
	local prepared, refusal, result = Writer.prepare_batch("saved-settings.toml", updates,
		{ read_with_status = function() return text, "ok" end }, { status = "ok", content = text })
	if prepared ~= true then return nil, refusal end
	return result
end

--- The switches that were not on here, each as its segments.
local function switches_to_hold(current, switches)
	local here = current and Codec.decode(current) or {}
	local held = {}
	for _, switch in ipairs(switches) do
		local segments = KeyPath.parse(switch, true)
		local mine = spelled(here, segments)
		if not (#mine == 1 and mine[1].value == true) then held[#held + 1] = segments end
	end
	return held
end

--- The writes that turn off the held switches a document does not already say off.
--- @return table|nil updates, string|nil detail
local function updates_for(document, held)
	local updates = {}
	for _, segments in ipairs(held) do
		for _, found in ipairs(spelled(document, segments)) do
			if found.path ~= "." .. table.concat(segments, ".") then return nil, "a switch has another spelling" end
			if found.value ~= false then
				updates[#updates + 1] = { section = table.concat(segments, ".", 1, #segments - 1),
					key = segments[#segments], value = false }
			end
		end
	end
	return updates
end

--- Turns off what was not already on here.
--- @param incoming string Text of the settings that come in.
--- @param current string|nil Text of the settings of this computer, nil without any.
--- @param switches table Dotted paths of the switches that run personal code.
--- @return string|nil text
--- @return string|nil detail Why these settings cannot be held back.
local function hold_back(incoming, current, switches)
	local document, detail = Codec.decode(incoming)
	if not document then return nil, detail or "unreadable settings" end
	local held = switches_to_hold(current, switches)
	local updates, why = updates_for(document, held)
	if not updates then return nil, why end
	if #updates == 0 then return incoming end
	local text, refusal = rewritten(incoming, updates)
	if not text then return nil, refusal end
	local result = Codec.decode(text)
	local left = result and updates_for(result, held)
	if not left or #left > 0 then return nil, "a switch stayed on" end
	return text
end

--- The actions that start a program.
local function launch_actions()
	local ids = {}
	for id, action in pairs(require("shortcuts.engine.actions.catalogue_data").actions) do
		if action.launches then ids[#ids + 1] = id end
	end
	return ids
end

--- Whether a text could hold such a key. An escape can spell any name.
local function may_launch(text, actions)
	if text:find("\\[uUx]") then return true end
	for _, action in ipairs(actions) do
		if text:find("__" .. action, 1, true) then return true end
	end
	return false
end

--- Adds every value of an action that starts a program, by its rendered path.
local function add_launchers(found, node, segments, actions)
	for key, value in pairs(node) do
		local path = {}
		for index, segment in ipairs(segments) do path[index] = segment end
		path[#path + 1] = key
		for _, action in ipairs(actions) do
			local suffix = "__" .. action
			if type(key) == "string" and #key > #suffix and key:sub(-#suffix) == suffix then
				local parts = {}
				for index, segment in ipairs(path) do parts[index] = tostring(segment) end
				found[KeyPath.render(parts)] = { segments = path, value = value }
			end
		end
		if type(value) == "table" then add_launchers(found, value, path, actions) end
	end
end

--- The values of a settings file that start a program and are not those of this computer.
--- @param text string
--- @param current string|nil The same file here.
--- @return table|nil found Segments of each, nil for a text that may hold some and cannot be read.
local function foreign_launchers(text, current)
	local actions = launch_actions()
	if not may_launch(text, actions) then return {} end
	local document = Codec.decode(text)
	if not document then return nil end
	local found, mine, foreign = {}, {}, {}
	add_launchers(found, document, {}, actions)
	add_launchers(mine, current and Codec.decode(current) or {}, {}, actions)
	for path, launcher in pairs(found) do
		local same = mine[path] ~= nil and type(launcher.value) == "string" and mine[path].value == launcher.value
		if not same then foreign[#foreign + 1] = launcher.segments end
	end
	return foreign
end

--- Takes the foreign values that start a program out of a settings file.
--- @return string|nil text, string|nil detail
local function leave_launchers_out(text, current)
	local foreign = foreign_launchers(text, current)
	if not foreign then return nil, "unreadable settings" end
	if #foreign == 0 then return text end
	local updates = {}
	for _, segments in ipairs(foreign) do
		local parents = {}
		for index = 1, #segments - 1 do
			if type(segments[index]) ~= "string" then return nil, "a key that starts a program is in a list" end
			parents[index] = segments[index]
		end
		updates[#updates + 1] = { section = KeyPath.render(parents), key = segments[#segments], delete = true }
	end
	local kept, why = rewritten(text, updates)
	if not kept then return nil, why end
	local left = foreign_launchers(kept, current)
	if not left or #left > 0 then return nil, "a key that starts a program stayed" end
	return kept
end

--- Notes one file of code that is not already here: this computer runs it, or others do.
local function add_code(found, others, systems, system)
	if systems[system] then found.code = true return end
	for name in pairs(systems) do
		if not others[name] then found.elsewhere[#found.elsewhere + 1] = name end
		others[name] = true
	end
end

--- What files to bring in would run, here or on another system, and that is not already here.
--- @param code table From rules().
--- @param files table { { path = string } }
--- @param incoming function (path) -> string|nil, status
--- @param here function (path) -> string|nil
--- @return table|boolean|nil found { code = whether this computer runs some, elsewhere = the names
---   of the systems that run the rest, launchers = number of keys }, false for nothing, nil when a file cannot be read
--- @return string|nil error
function M.holds(code, files, incoming, here)
	local found, others = { code = false, elsewhere = {}, launchers = 0 }, {}
	for _, file in ipairs(files) do
		local systems, settings = runners(code, file.path), name_of(file.path) == code.settings_file
		if systems or settings then
			local content, status = incoming(file.path)
			if content == nil then return nil, "cannot read " .. file.path .. ": " .. tostring(status) end
			if systems then
				if here(file.path) ~= content then add_code(found, others, systems, code.system) end
			else
				local foreign = foreign_launchers(content, here(file.path))
				found.launchers = found.launchers + (foreign and #foreign or 1)
			end
		end
	end
	table.sort(found.elsewhere)
	return (found.code or #found.elsewhere > 0 or found.launchers > 0) and found
end

--- The settings of somebody else that start nothing here.
--- @return string|nil text, string|nil detail
local function harmless(content, current, switches)
	local held, detail = hold_back(content, current, switches)
	if not held then return nil, detail end
	return leave_launchers_out(held, current)
end

--- What may be brought in, after the answer of the person.
--- @param code table From rules().
--- @param files table { { path = string } }
--- @param copies table The text of each file.
--- @param here function (path) -> string|nil
--- @param with_code boolean|nil The answer, nil when nobody was asked.
--- @return table|nil files, table|string copies or the reason, string|nil detail
function M.admit(code, files, copies, here, with_code)
	local texts = {}
	for index, file in ipairs(files) do texts[file.path] = copies[index] end
	if with_code == true or not M.holds(code, files, function(path) return texts[path] end, here) then
		return files, copies
	end
	if with_code == nil then return nil, "asks-code", "nobody was asked about its personal code" end
	local kept, kept_copies = {}, {}
	for index, file in ipairs(files) do
		if not runners(code, file.path) then
			local content, detail = copies[index], nil
			if name_of(file.path) == code.settings_file then
				content, detail = harmless(content, here(file.path), code.switches)
				if not content then return nil, "code-switch", tostring(detail) end
			end
			kept[#kept + 1], kept_copies[#kept_copies + 1] = file, content
		end
	end
	return kept, kept_copies
end

return M
