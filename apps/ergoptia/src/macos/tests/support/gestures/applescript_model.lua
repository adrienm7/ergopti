--- tests/support/gestures/applescript_model.lua

--- ==============================================================================
--- MODULE: AppleScript Model
--- DESCRIPTION:
--- Runs the AppleScript sources of the system actions on a modeled Mac: a table
--- of applications, windows, disks, Finder selection, input volume and appearance.
--- A test therefore reads what a script did to the machine, never its text.
---
--- FEATURES & RATIONALE:
--- 1. Strict: an unknown sentence, an unknown variable, an unclosed block or a
---    word of one application said to another stops the script, as osascript does.
--- 2. Small: it knows the sentences these scripts need and nothing else. A script
---    that says something new fails until the model learns it on purpose.
--- 3. The answer is printed as osascript prints it: plain text, or with `-ss` the
---    source form, where a text is quoted and a list keeps its braces.
--- ==============================================================================

local M = {}

local evaluate

--- Stops a script the way osascript does.
local function refuse(format, ...)
	error("AppleScript: " .. string.format(format, ...), 0)
end

--- Requires the application a sentence belongs to.
local function in_application(state, name)
	if state.told[#state.told] ~= name then refuse("%s is not told this", name) end
	return state.mac
end

--- Keeps the items of a list that satisfy a property.
local function where(items, property)
	local kept = {}
	for _, item in ipairs(items) do
		if item[property] then kept[#kept + 1] = item end
	end
	return kept
end





-- ==============================
-- ==============================
-- ======= 1/ Expressions =======
-- ==============================
-- ==============================

--- Each expression: its pattern, then its value from the captures.
local EXPRESSIONS = {
	{ "^(%d+)$", function(_, digits) return tonumber(digits) end },
	{ '^"([^"]*)"$', function(_, text) return text end },
	{ "^{}$", function() return {} end },
	{ "^{(.+)}$", function(state, item) return { evaluate(state, item) } end },
	{ "^%((.+)%)$", function(state, inner) return evaluate(state, inner) end },
	{ "^every application process whose visible is true$", function(state)
		return where(in_application(state, "System Events").processes, "visible")
	end },
	{ "^first application process whose frontmost is true$", function(state)
		return where(in_application(state, "System Events").processes, "frontmost")[1] or refuse("no process is frontmost")
	end },
	{ "^every window of (%a+)$", function(state, name) return evaluate(state, name).windows end },
	{ "^bundle identifier of (%a+)$", function(state, name) return evaluate(state, name).bundle_id end },
	{ "^unix id of (%a+) as text$", function(state, name) return tostring(evaluate(state, name).pid) end },
	{ "^get volume settings$", function(state) return state.mac end },
	{ "^input volume of (%b())$", function(state, settings) return evaluate(state, settings).input_volume end },
	{ "^every disk whose ejectable is true$", function(state)
		return where(in_application(state, "Finder").disks, "ejectable")
	end },
	{ "^count of (%a+)$", function(state, name) return #evaluate(state, name) end },
	{ "^get selection$", function(state) return in_application(state, "Finder").selection end },
	{ "^insertion location as alias$", function(state) return in_application(state, "Finder").folder end },
	{ "^POSIX path of (%b())$", function(state, item) return evaluate(state, item) end },
	{ "^(%a+) as alias$", function(state, name) return evaluate(state, name) end },
	{ "^(%a+) > (%d+)$", function(state, name, limit) return evaluate(state, name) > tonumber(limit) end },
	{ '^(%a+) is ("[^"]*")$', function(state, name, text) return evaluate(state, name) == evaluate(state, text) end },
	{ "^(%a+)$", function(state, name)
		if state.variables[name] == nil then refuse("the variable %s is not defined", name) end
		return state.variables[name]
	end },
}

--- Splits an expression at its joining signs, outside quotes and brackets.
local function joined_parts(text)
	local parts, depth, quoted, from = {}, 0, false, 1
	for at = 1, #text do
		local char = text:sub(at, at)
		if char == '"' then quoted = not quoted
		elseif not quoted and char == "(" then depth = depth + 1
		elseif not quoted and char == ")" then depth = depth - 1
		elseif not quoted and depth == 0 and char == "&" then
			parts[#parts + 1] = text:sub(from, at - 1)
			from = at + 1
		end
	end
	parts[#parts + 1] = text:sub(from)
	return parts
end

--- Evaluates one expression.
evaluate = function(state, text)
	local parts = joined_parts(text)
	if #parts > 1 then
		local joined = {}
		for index, part in ipairs(parts) do joined[index] = tostring(evaluate(state, part)) end
		return table.concat(joined)
	end
	text = text:match("^%s*(.-)%s*$")
	for _, rule in ipairs(EXPRESSIONS) do
		local captures = { text:match(rule[1]) }
		if captures[1] then return rule[2](state, table.unpack(captures)) end
	end
	return refuse("cannot read '%s'", text)
end





-- =============================
-- =============================
-- ======= 2/ Statements =======
-- =============================
-- =============================

--- Each statement: its pattern, then its effect.
local STATEMENTS = {
	{ '^set value of attribute "AXMinimized" of (%a+) to true$', function(state, name)
		in_application(state, "System Events")
		local window = evaluate(state, name)
		if window.fixed then refuse("this window cannot be minimized") end
		window.minimized = true
	end },
	{ "^set volume input volume (%d+)$", function(state, level) state.mac.input_volume = tonumber(level) end },
	{ "^set dark mode to not dark mode$", function(state)
		in_application(state, "appearance preferences").dark = not state.mac.dark
	end },
	{ "^set end of (%a+) to (.+)$", function(state, list, value)
		table.insert(evaluate(state, list), evaluate(state, value))
	end },
	{ "^set (%a+) to (.+)$", function(state, name, value) state.variables[name] = evaluate(state, value) end },
	{ "^eject (%a+)$", function(state, name)
		in_application(state, "Finder")
		local disk = evaluate(state, name)
		if disk.busy then refuse("the disk %s is in use", disk.name) end
		disk.ejected = true
	end },
	{ "^empty trash$", function(state) in_application(state, "Finder").trash = {} end },
	{ "^quit$", function(state)
		for _, process in ipairs(state.mac.processes) do
			if "id " .. process.bundle_id == state.told[#state.told] then process.asked_to_quit = true end
		end
	end },
	{ "^return (.+)$", function(state, value) state.returned = { evaluate(state, value) } end },
}

--- Runs one plain statement; returns true once the script has answered.
local function perform(state, line)
	local condition, action = line:match("^if (.+) then (.+)$")
	if condition then return evaluate(state, condition) == true and perform(state, action) end
	local application, spoken = line:match('^tell application "([^"]+)" to (.+)$')
	if not application then
		application, spoken = line:match('^tell application (id "[^"]+") to (.+)$')
		application = application and application:gsub('"', "")
	end
	if application then
		table.insert(state.told, application)
		local answered = perform(state, spoken)
		table.remove(state.told)
		return answered
	end
	for _, rule in ipairs(STATEMENTS) do
		local captures = { line:match(rule[1]) }
		if captures[1] then
			rule[2](state, table.unpack(captures))
			return state.returned ~= nil
		end
	end
	return refuse("cannot do '%s'", line)
end

--- Each block: its opening, then how its body runs.
local BLOCKS = {
	{ '^tell application "System Events" to tell appearance preferences$', "end tell", function(state, body)
		table.insert(state.told, "appearance preferences")
		body()
		table.remove(state.told)
	end },
	{ '^tell application "([^"]+)"$', "end tell", function(state, body, application)
		table.insert(state.told, application)
		body()
		table.remove(state.told)
	end },
	{ "^repeat with (%a+) in (.+)$", "end repeat", function(state, body, name, list)
		for _, item in ipairs(evaluate(state, list)) do
			state.variables[name] = item
			body()
		end
	end },
	{ "^try$", "end try", function(state, body)
		local told = #state.told
		if not pcall(body) then
			while #state.told > told do table.remove(state.told) end
		end
	end },
	{ "^if (.+) then$", "end if", function(state, body, condition)
		if evaluate(state, condition) == true then body() end
	end },
}

--- Reads lines into nested blocks, so a missing or an extra end is refused
--- before anything runs.
local function parse(lines, at, closing)
	local nodes = {}
	while at <= #lines do
		local line = lines[at]
		if line == closing then return nodes, at + 1 end
		if line:find("^end ") then refuse("unexpected '%s'", line) end
		at = at + 1
		local node = { line = line }
		for _, block in ipairs(BLOCKS) do
			local captures = { line:match(block[1]) }
			if captures[1] then
				node.run, node.captures = block[3], captures
				node.body, at = parse(lines, at, block[2])
				break
			end
		end
		if line ~= "" then nodes[#nodes + 1] = node end
	end
	if closing then refuse("'%s' is missing", closing) end
	return nodes, at
end

--- Runs a list of nodes until one of them answers.
local function run_nodes(state, nodes)
	for _, node in ipairs(nodes) do
		if state.returned then return end
		if node.run then
			node.run(state, function() run_nodes(state, node.body) end, table.unpack(node.captures))
		else
			perform(state, node.line)
		end
	end
end





-- =========================
-- =========================
-- ======= 3/ Answer =======
-- =========================
-- =========================

--- Writes a value in source form.
local function source_form(value)
	if type(value) == "string" then return '"' .. value:gsub('[\\"]', "\\%0") .. '"' end
	if type(value) ~= "table" then return tostring(value) end
	local items = {}
	for index, item in ipairs(value) do items[index] = source_form(item) end
	return "{" .. table.concat(items, ", ") .. "}"
end

--- Runs one script on a Mac.
--- @param mac table The modeled machine, changed in place.
--- @param source string
--- @param recompilable boolean Whether the answer is printed in source form.
--- @return boolean ok
--- @return string answer What osascript prints, or why it stopped.
function M.run(mac, source, recompilable)
	local lines = {}
	for line in (source .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line:match("^%s*(.-)%s*$") end
	local state = { mac = mac, told = {}, variables = {} }
	local ok, err = pcall(function() run_nodes(state, (parse(lines, 1))) end)
	if not ok then return false, tostring(err) end
	if not state.returned then return true, "" end
	local value = state.returned[1]
	if recompilable then return true, source_form(value) end
	return true, type(value) == "table" and table.concat(value, ", ") or tostring(value)
end

return M
