--- _shared/hotstrings/engine/matcher/insertion_policy.lua

--- ==============================================================================
--- MODULE: Insertion Policy
--- DESCRIPTION:
--- How an expansion's text reaches the application in front: typed, typed one
--- key at a time, or pasted once. The one rule of the three drivers, per
--- application and per text: its length, its line breaks and whether the layout
--- can type it. Windows runs the same rule in
--- hotstrings/engine/matcher/insertion_policy.ahk; insertion_policy_vectors.json
--- pins both.
---
--- FEATURES & RATIONALE:
--- 1. One data file: _shared/hotstrings/data/insertion_policy.json holds the
---    applications (process name on Windows, bundle id on macOS, WM class or
---    app_id on Linux) and the thresholds, projected into insertion_policy_data.lua
---    so the key path never reads a file.
--- 2. A line break is not Enter. An output holds each of its line breaks as an
---    Enter key, which sends the message in a chat application. A text with a
---    line break inside goes out as one paste; where no paste is possible the
---    break is typed with the application's own line-break chord.
--- 3. A plan, never an effect: the clipboard may be borrowed by another family
---    or hold what cannot be put back, so every paste step carries the typed
---    steps to play instead. The driver chooses at the moment of the output.
---
--- Pure: no logger state, no clock, no I/O, no platform call.
--- ==============================================================================

local M = {}

-- How a text step travels.
M.TYPE  = "type"
M.PACED = "paced"
M.PASTE = "paste"

-- The `paste_above` of a host that is never pasted into for its length.
M.NEVER = "never"

M.PLATFORMS = { windows = true, macos = true, linux = true }

-- The chords an application may take as a line break, by the modifier held
-- with Enter.
M.BREAK_MODIFIERS = { enter = false, shift_enter = "shift", alt_enter = "alt", ctrl_enter = "ctrl" }

-- The rule of a driver without an installed policy: types and presses Enter.
M.PLAIN_RULE = {
	id = "plain", paste_above = math.huge, line_breaks = "enter", typed_break = "enter", paced = false,
	key_delay_ms = 0, pre_paste_ms = 0,
}

-- What a run of text and line breaks may do in an application (`line_breaks`).
local LINE_BREAKS = { paste = true, soft = true, enter = true }





-- ===================================
-- ===================================
-- ======= 1/ The policy data ========
-- ===================================
-- ===================================

--- Merges one host's fields over the defaults and reads its platform's values.
--- @param document table The decoded insertion_policy.json.
--- @param host table One entry of `hosts`, or an empty table for the default.
--- @param platform string
--- @return table rule { id, paste_above, line_breaks, typed_break, paced, key_delay_ms, pre_paste_ms }
local function resolve_rule(document, host, platform)
	local function field(name)
		local value = host[name]
		if value == nil then value = document.default[name] end
		return value
	end
	local above = field("paste_above")
	above = type(above) == "table" and above[platform]
	if above == M.NEVER then above = math.huge end
	assert(type(above) == "number" and above >= 0,
		"insertion policy: " .. tostring(host.id) .. " lacks its " .. platform .. " paste_above")
	local typed_break, line_breaks = field("typed_break"), field("line_breaks")
	if type(typed_break) == "table" then typed_break = typed_break[platform] end
	assert(M.BREAK_MODIFIERS[typed_break] ~= nil, "insertion policy: unknown typed_break " .. tostring(typed_break))
	assert(LINE_BREAKS[line_breaks], "insertion policy: unknown line_breaks " .. tostring(line_breaks))
	local paced = field("paced") == true
	return {
		id = host.id or "default", paste_above = above,
		line_breaks = line_breaks, typed_break = typed_break, paced = paced,
		key_delay_ms = paced and document.key_delay_ms or 0, pre_paste_ms = paced and document.pre_paste_ms or 0,
	}
end

--- Builds the policy of one platform.
--- @param document table The decoded insertion_policy.json.
--- @param platform string "windows", "macos" or "linux".
--- @return table policy { rule = fn(identity), plan = fn(identity, parts, typable) }
function M.new(document, platform)
	assert(M.PLATFORMS[platform], "insertion policy: unknown platform " .. tostring(platform))
	assert(type(document) == "table" and type(document.default) == "table" and type(document.hosts) == "table",
		"insertion policy: the document holds no default or no hosts")
	for _, name in ipairs({ "key_delay_ms", "pre_paste_ms" }) do
		assert(type(document[name]) == "number" and document[name] >= 1, "insertion policy: " .. name .. " is missing")
	end
	local default_rule, by_identity = resolve_rule(document, {}, platform), {}
	for _, host in ipairs(document.hosts) do
		assert(type(host.id) == "string" and type(host[platform]) == "table",
			"insertion policy: a host lacks its id or its " .. platform .. " identities")
		local rule = #host[platform] > 0 and resolve_rule(document, host, platform) or nil
		for _, identity in ipairs(host[platform]) do
			local key = identity:lower()
			assert(not by_identity[key], "insertion policy: " .. identity .. " is declared twice")
			by_identity[key] = rule
		end
	end
	local policy = {}

	--- The rule of an application; an unknown one gets the default. A Linux
	--- identity is a WM class or a reverse-DNS app_id, so its last component
	--- answers when the whole identity is not declared; Telegram's own build adds
	--- a hash after the app_id (`org.telegram.desktop._1a2b`).
	--- @param identity string|nil The driver's application identity.
	--- @return table rule
	function policy.rule(identity)
		if type(identity) ~= "string" then return default_rule end
		local key = identity:lower()
		local rule = by_identity[key]
		if not rule and platform == "linux" then
			key = key:gsub("%._%x+$", "")
			rule = by_identity[key] or by_identity[key:match("([^%.]*)$")]
		end
		return rule or default_rule
	end

	--- The steps that insert an output in an application.
	--- @param identity string|nil
	--- @param parts table Ordered { text = s } | { line_break = true } | { key = any }.
	--- @param typable function|nil fn(text) -> boolean: whether the driver can type it.
	--- @return table steps See M.plan.
	function policy.plan(identity, parts, typable)
		return M.plan(policy.rule(identity), parts, typable)
	end

	return policy
end





-- =============================
-- =============================
-- ======= 2/ The plan =========
-- =============================
-- =============================

--- Codepoints of a UTF-8 text.
--- @param text string
--- @return integer
local function length(text)
	return select(2, text:gsub("[^\128-\191]", ""))
end

--- Calls `on_line` for each non-empty line of a text and appends a line-break
--- step between two lines.
--- @param steps table
--- @param rule table
--- @param text string
--- @param on_line function fn(line)
local function each_line(steps, rule, text, on_line)
	local first = true
	for line in (text .. "\n"):gmatch("(.-)\n") do
		if not first then steps[#steps + 1] = { line_break = rule.typed_break } end
		if line ~= "" then on_line(line) end
		first = false
	end
end

--- The typed steps of a text that may hold line breaks.
--- @param rule table
--- @param text string
--- @return table steps
local function typed_steps(rule, text)
	local steps = {}
	each_line(steps, rule, text, function(line)
		steps[#steps + 1] = { text = line, route = rule.paced and M.PACED or M.TYPE }
	end)
	return steps
end

--- Appends the step of one text, pasted for its length, its line breaks or a
--- character no key types.
--- @param steps table
--- @param rule table
--- @param text string Not empty.
--- @param typable function|nil
local function append_text(steps, rule, text, typable)
	local typed = typed_steps(rule, text)
	if #typed == 1 and length(text) <= rule.paste_above and (typable == nil or typable(text) == true) then
		steps[#steps + 1] = typed[1]
	else
		steps[#steps + 1] = { text = text, route = M.PASTE, typed = typed }
	end
end

--- Appends the steps of one run: text and the line breaks inside or after it.
--- @param steps table
--- @param rule table
--- @param text string The run, its line breaks as "\n".
--- @param typable function|nil
local function append_run(steps, rule, text, typable)
	local body, trailing = text, ""
	if rule.line_breaks ~= "soft" then
		-- A single line that ends on Enter presses it: « ls{Enter} » or a search
		-- field. Only a break with text on both sides is a line break here.
		local line, enters = text:match("^([^\n]*)(\n+)$")
		if line then body, trailing = line, enters end
	end
	if body:find("^\n+$") then
		-- Line breaks alone hold no text to lose: the chord types them.
		for _ = 1, #body do steps[#steps + 1] = { line_break = rule.typed_break } end
	elseif rule.line_breaks == "enter" then
		-- The application takes each line on its own.
		each_line(steps, rule, body, function(line) append_text(steps, rule, line, typable) end)
	elseif body ~= "" then
		append_text(steps, rule, body, typable)
	end
	for _ = 1, #trailing do steps[#steps + 1] = { line_break = "enter" } end
end

--- The ordered steps that insert an output.
---
--- A step is one of: `{ text, route = "type" | "paced" }`; `{ text, route = "paste",
--- typed = steps }`, whose `typed` steps are played instead when the clipboard
--- cannot be borrowed; `{ line_break = chord }`, a key of M.BREAK_MODIFIERS; or
--- `{ key }`, handed back as the caller gave it.
--- @param rule table A rule of `policy.rule`.
--- @param parts table Ordered { text = s } | { line_break = true } | { key = any }.
--- @param typable function|nil fn(text) -> boolean.
--- @return table steps
function M.plan(rule, parts, typable)
	assert(type(rule) == "table" and type(parts) == "table", "insertion policy: plan needs a rule and parts")
	local steps, run = {}, {}
	local function flush()
		if #run > 0 then append_run(steps, rule, table.concat(run), typable) end
		run = {}
	end
	for _, part in ipairs(parts) do
		if part.text ~= nil then
			run[#run + 1] = (part.text:gsub("\r\n?", "\n"))
		elseif part.line_break then
			run[#run + 1] = "\n"
		else
			assert(part.key ~= nil, "insertion policy: a part is a text, a line break or a key")
			flush()
			steps[#steps + 1] = { key = part.key }
		end
	end
	flush()
	return steps
end

--- The steps of a text that is no hotstring output (an AI prediction, a
--- transformed selection): each of its line feeds is a line break, the last one
--- included. Nil leaves the text to the driver's own route: in an application
--- where a line break runs a command, only an output the user wrote presses Enter.
--- @param rule table A rule of `policy.rule`.
--- @param text string
--- @param typable function|nil fn(text) -> boolean.
--- @return table|nil steps
function M.plan_text(rule, text, typable)
	if rule.line_breaks == "enter" and text:find("[\r\n]") then return nil end
	local soft = rule.line_breaks == "soft" and rule or setmetatable({ line_breaks = "soft" }, { __index = rule })
	return M.plan(soft, { { text = text } }, typable)
end

--- The parts of a parsed output (send_input.parse_output): its Enter keys are
--- the line breaks the editor and the TOML store that way.
--- @param tokens table Ordered { kind = "text", value } | { kind = "key", id, count }.
--- @return table parts
function M.parts(tokens)
	local parts = {}
	for _, token in ipairs(tokens) do
		if token.kind == "text" then
			parts[#parts + 1] = { text = token.value }
		elseif token.id == "enter" then
			for _ = 1, token.count do parts[#parts + 1] = { line_break = true } end
		else
			parts[#parts + 1] = { key = token }
		end
	end
	return parts
end

--- Whether steps only type text as one plain run: the caller keeps its fast path.
--- @param steps table
--- @return boolean
function M.is_plain(steps)
	return #steps == 0 or (#steps == 1 and steps[1].route == M.TYPE)
end





-- ======================================
-- ======================================
-- ======= 3/ The driver's policy =======
-- ======================================
-- ======================================

-- One policy per platform over the generated data, built once.
local _policies = {}

--- The shipped policy of a platform.
--- @param platform string
--- @return table policy
function M.shipped(platform)
	local policy = _policies[platform]
	if not policy then
		policy = M.new(require("hotstrings.engine.matcher.insertion_policy_data"), platform)
		_policies[platform] = policy
	end
	return policy
end

return M
