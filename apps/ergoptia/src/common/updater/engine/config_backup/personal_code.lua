--- common/updater/engine/config_backup/personal_code.lua

--- ==============================================================================
--- MODULE: Personal Code of a Saved Configuration (Shared)
--- DESCRIPTION:
--- Knows the files of a saved configuration that would run on this computer, and brings
--- them in only when someone agreed. The Windows mirror is windows/updater/engine/config_backup.ahk.
---
--- FEATURES & RATIONALE:
--- 1. Only code that differs from what is here, byte for byte, needs an answer.
--- 2. A person who refuses the code of a file did not agree that its settings start their
---    own code either: a switch that was off stays off.
--- 3. The result is read again before it is accepted. A spelling the program could read as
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
--- @return table|nil code { extensions, settings_file, switches }
--- @return string|nil error
function M.rules(block, extensions, is_name)
	if type(block) ~= "table" or type(block.extensions) ~= "table" or #block.extensions == 0
		or type(block.switches) ~= "table" or not is_name(block.settings_file) then
		return nil, "config_backup does not say what personal code is"
	end
	for _, extension in ipairs(block.extensions) do
		if not M.ends_with(extensions, "a" .. extension) then
			return nil, "config_backup copies no file of a code extension"
		end
	end
	return { extensions = block.extensions, settings_file = block.settings_file, switches = block.switches }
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
	local prepared, refusal, text = Writer.prepare_batch("saved-settings.toml", updates,
		{ read_with_status = function() return incoming, "ok" end }, { status = "ok", content = incoming })
	if prepared ~= true then return nil, refusal end
	local result = Codec.decode(text)
	local left = result and updates_for(result, held)
	if not left or #left > 0 then return nil, "a switch stayed on" end
	return text
end

--- Whether files to bring in hold code that is not already here.
--- @param code table From rules().
--- @param files table { { path = string } }
--- @param incoming function (path) -> string|nil, status
--- @param here function (path) -> string|nil
--- @return boolean|nil holds
--- @return string|nil error
function M.holds(code, files, incoming, here)
	for _, file in ipairs(files) do
		if M.ends_with(code.extensions, file.path) then
			local content, status = incoming(file.path)
			if content == nil then return nil, "cannot read " .. file.path .. ": " .. tostring(status) end
			if here(file.path) ~= content then return true end
		end
	end
	return false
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
		local content = copies[index]
		if file.path:lower() == code.settings_file then
			local held, detail = hold_back(content, here(code.settings_file), code.switches)
			if not held then return nil, "code-switch", tostring(detail) end
			content = held
		end
		if not M.ends_with(code.extensions, file.path) then
			kept[#kept + 1], kept_copies[#kept_copies + 1] = file, content
		end
	end
	return kept, kept_copies
end

return M
