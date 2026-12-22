--- _shared/hotstrings/engine/template/renderer.lua

--- ==============================================================================
--- MODULE: Hotstring Template Renderer
--- DESCRIPTION:
--- Renders a parsed template into the ordered OPERATION LIST a driver executes:
--- `{ text = ... }`, `{ key = "ctrl+a" }`, `{ wait = ms }`, `{ paste = ... }`,
--- `{ notify = ... }`, `{ beep = true }`, `{ open = url }`, `{ workflow = id }` and a
--- final `{ cursor = true, after = ... }`. Variables come from an injected `env`
--- (the providers of the driver), never from the operating system, so the same
--- renderer runs unchanged in the macOS, Linux and Windows drivers and in the
--- tests.
---
--- FEATURES & RATIONALE:
--- 1. Fail fast: a value that is unavailable or empty cancels the whole
---    expansion with one closed-vocabulary reason; nothing is rendered halfway.
--- 2. Bounded: output size, operation count, wait total, value size and the
---    regex budget come from the registry's limits.
--- 3. Side effects are returned, not performed: a counter's next value is a
---    `commits` entry the driver persists only after the operations ran.
---
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Util = require("hotstrings.engine.template.util")
local Calc = require("hotstrings.engine.template.calc")
local Datetime = require("hotstrings.engine.template.datetime")
local Filters = require("hotstrings.engine.template.filters")
local Generators = require("hotstrings.engine.template.generators")

local M = {}

local PROVIDER_VARIABLES = {
	clipboard = true, selection = true, url = true, title = true, app = true, user = true, host = true,
	locale = true, lang = true, battery = true,
}
local CLOCK_FORMATS = {
	weekday = "dddd", day = "DD", month = "MM", year = "YYYY", hour = "HH", minute = "mm", second = "ss",
	week = "WW", quarter = "Q", day_of_year = "DDD",
}
-- Variables drawn from the operating system's cryptographic generator.
local RANDOM_TEXTS = { password = true, short_id = true, hex_id = true }
-- Around the name of a variable a preview does not read.
local PREVIEW_OPEN, PREVIEW_CLOSE = "‹", "›"
local PROVIDER_REFUSALS = {
	permission_missing = "permission_missing", no_browser_url = "no_browser_url", secure_field = "secure_field",
	cancelled = "cancelled",
}
--- The refusals a provider may report, as the render refusal each becomes: the
--- vocabulary a driver reads instead of retyping a reason.
M.PROVIDER_REFUSALS = PROVIDER_REFUSALS
local SCHEME_PATTERN = "^%a[%w+.-]*://"





-- =============================================
-- =============================================
-- ======= 1/ Context ==========================
-- =============================================
-- =============================================

--- Aborts the render with one refusal (caught by `M.render`).
local function refuse(reason, name)
	error({ refusal = { ok = false, reason = reason, name = name } }, 0)
end

local function flush_text(context)
	if #context.pending == 0 then return end
	local text = table.concat(context.pending)
	context.pending = {}
	context.ops[#context.ops + 1] = { text = text }
	if #context.ops > context.limits.max_operations then refuse("too_many_operations") end
end

local function push(context, operation)
	flush_text(context)
	context.ops[#context.ops + 1] = operation
	if #context.ops > context.limits.max_operations then refuse("too_many_operations") end
end

local function emit_text(context, text)
	if text == "" then return end
	context.chars = context.chars + Util.length(text)
	if context.chars > context.limits.output_max_chars then refuse("output_too_long") end
	context.pending[#context.pending + 1] = text
	if context.cursor then context.after[#context.after + 1] = text end
end





-- =============================================
-- =============================================
-- ======= 2/ Values ===========================
-- =============================================
-- =============================================

--- Reads one provider value; a missing value is a refusal with its reason.
local function provider(context, name, argument)
	local value, reason = context.env.provider(name, argument)
	if value == nil then
		refuse(PROVIDER_REFUSALS[reason] or "provider_unavailable", name)
	end
	if type(value) ~= "string" then error("template provider " .. name .. " returned a " .. type(value), 0) end
	if Util.length(value) > context.limits.value_max_chars then refuse("value_too_long", name) end
	return value
end

--- The host of a URL.
local function domain_of(address)
	local rest = address:gsub(SCHEME_PATTERN, "")
	local host = rest:match("^[^/?#]*")
	host = host:gsub("^.*@", ""):gsub(":%d+$", "")
	return host
end

--- The format of a date style: the driver language's date, its short time, or both.
local function style_format(locale, name, style)
	if name == "time" then return locale.time[style] end
	return name == "date" and locale.date[style] or locale.date[style] .. " " .. locale.time.short
end

local function clock(context, node, token_text)
	local now = context.env.now
	assert(type(now) == "table", "template env.now is required for date and time variables")
	local registry = context.registry
	local time = Datetime.shift(now, node.date and node.date.offsets)
	local locale = assert(registry.data.locales[context.lang], "template env.lang names no driver language")
	local tokens = node.date and node.date.tokens
	if not tokens then
		local style = node.date and node.date.style
		tokens = Datetime.parse_format(style and style_format(locale, node.name, style) or token_text
			or registry.data.default_formats[node.name], registry)
	end
	return Datetime.format(time, tokens, locale)
end

local function lorem(context, count)
	local words = context.registry.data.lorem_words
	local out = {}
	for index = 1, count do out[index] = words[(index - 1) % #words + 1] end
	local text = table.concat(out, " ")
	return text:sub(1, 1):upper() .. text:sub(2) .. "."
end

--- The unfiltered value of a variable node.
local function raw_value(context, node)
	local name, env = node.name, context.env
	assert(not node.category, "a draw is resolved by the driver, never rendered")
	if PROVIDER_VARIABLES[name] then return provider(context, name, nil) end
	if name == "domain" then return domain_of(provider(context, "url", nil)) end
	if name == "clipboard_history" then return provider(context, name, string.format("%d", node.n)) end
	if name == "pi" then return provider(context, name, node.field) end
	if name == "file" then return provider(context, name, node.path) end
	if name == "os" then return env.os end
	if name == "date" or name == "time" or name == "datetime" then return clock(context, node) end
	if CLOCK_FORMATS[name] then return clock(context, node, CLOCK_FORMATS[name]) end
	if name == "timestamp" then return string.format("%d", env.timestamp) end
	if name == "uuid" then return env.uuid() end
	if RANDOM_TEXTS[name] then
		return Generators.text(context.registry, env, name, node.n, function() refuse("provider_unavailable", name) end)
	end
	if name == "random" then return string.format("%d", env.random(node.min, node.max)) end
	if name == "counter" then
		local value = context.counters[node.name_arg]
		if value == nil then
			value = env.counter(node.name_arg)
			if value == nil then refuse("counter_unavailable", node.name_arg) end
			context.counters[node.name_arg] = value
			context.commits[#context.commits + 1] = { counter = node.name_arg, value = value }
		end
		return string.format("%d", value)
	end
	if name == "lorem" then return lorem(context, node.n) end
	if name == "calc" then
		local result = Calc.run(node.expression, context.registry.limits.calc_integer_max)
		if not result then refuse("calc_error", name) end
		return result
	end
	if name == "choose" or name == "random_choice" then
		return node.options[env.random(1, #node.options)]
	end
	if name == "get" then
		local value = context.locals[node.name_arg]
		if value == nil then refuse("unset_variable", node.name_arg) end
		return value
	end
	refuse("provider_unavailable", name)
end

--- Evaluates a variable with its filters.
--- @param lenient boolean|nil True in a condition: an empty value is a value.
--- @return string value
--- @return table|nil sink The last filter when it is `paste` or `open`.
local function evaluate(context, node, lenient)
	local variable = context.registry.var[node.name]
	-- A preview names what it must not read or draw: a password, a counter, the selection.
	if context.env.preview and variable.preview == "name" then return PREVIEW_OPEN .. node.name .. PREVIEW_CLOSE, nil end
	local raw = raw_value(context, node)
	local value = raw
	-- A calculation writes its decimals with a dot until a filter rewrites it.
	local filter_context = { lang = context.lang, mark = node.name == "calc" and "dot" or nil }
	local has_default, has_hide, sink = false, false, nil
	for _, filter in ipairs(node.filters) do
		if filter.name == "default" then has_default = true end
		if filter.name == "hide" then has_hide = true end
	end
	if variable.text and raw == "" and not has_default and not lenient then refuse("empty_value", node.name) end
	for _, filter in ipairs(node.filters) do
		local name = filter.name
		if filter.sink then sink = filter
		elseif name == "default" then if value == "" then value = filter.text end
		elseif name == "or_raw" then if value == "" then value = raw end
		elseif name == "hide" then value = ""
		elseif name == "store" then context.locals[filter.name_arg] = value
		else
			local result, reason = Filters.apply(context.registry, filter, value, filter_context)
			if result == nil then refuse(reason or "provider_unavailable", node.name) end
			value = result
			filter_context.mark = nil
		end
	end
	if variable.text and value == "" and not has_default and not has_hide and not lenient then
		refuse("empty_value", node.name)
	end
	return value, sink
end





-- =============================================
-- =============================================
-- ======= 3/ Operations =======================
-- =============================================
-- =============================================

--- Resolves a parsed chord to its portable text for one OS.
local function chord_text(registry, parsed, os)
	local resolution = assert(registry.data.chord_modifiers[os], "template env os has no chord modifiers").resolve
	local resolved = {}
	for modifier in pairs(parsed.modifiers) do resolved[resolution[modifier] or modifier] = true end
	local parts = {}
	for _, modifier in ipairs(registry.data.modifier_order) do
		if resolved[modifier] then parts[#parts + 1] = modifier end
	end
	parts[#parts + 1] = parsed.key
	return table.concat(parts, "+")
end

local function wait(context, milliseconds)
	context.waited = context.waited + milliseconds
	if context.waited > context.limits.max_wait_total_ms then refuse("wait_too_long") end
	push(context, { wait = milliseconds })
end

local render_list

--- Whether a condition holds.
local function condition_holds(context, condition)
	local value = evaluate(context, condition.subject, true)
	local operator = condition.operator
	if operator == nil then return value ~= "" end
	if operator == "=" then return value == condition.value end
	if operator == "!=" then return value ~= condition.value end
	return condition.value == "" or value:find(condition.value, 1, true) ~= nil
end

local function execute(context, node)
	local name = node.name
	if name == "key" then
		local text = chord_text(context.registry, node.chord, context.env.os)
		for _ = 1, node.chord.count do push(context, { key = text }) end
	-- `{enter}` is a line break, which a chat application must not take as « send »;
	-- `{key:enter}` presses the key everywhere.
	elseif name == "enter" then push(context, { key = name, line_break = true })
	elseif name == "tab" then push(context, { key = name })
	elseif name == "space" then emit_text(context, " ")
	elseif name == "type" then emit_text(context, node.text)
	elseif name == "paste" then push(context, { paste = node.text })
	elseif name == "wait" or name == "sleep" then wait(context, node.ms)
	elseif name == "notify" then push(context, { notify = node.text })
	elseif name == "beep" then push(context, { beep = true })
	elseif name == "open" then push(context, { open = node.url })
	elseif name == "workflow" then push(context, { workflow = node.workflow })
	elseif name == "cursor" then
		context.cursor = true
	elseif name == "set" then context.locals[node.name_arg] = node.text
	else
		local value, sink = evaluate(context, node, false)
		if sink and sink.name == "paste" then
			if value ~= "" then push(context, { paste = value }) end
		elseif sink then
			if not value:match("^https?://[^%s]+$") then refuse("bad_url", node.name) end
			push(context, { open = value })
		else
			emit_text(context, value)
		end
	end
end

render_list = function(context, list)
	for _, node in ipairs(list) do
		if node.t == "text" then emit_text(context, node.s)
		elseif node.t == "repeat" then
			for _ = 1, node.n do render_list(context, node.body) end
		elseif node.t == "if" then
			render_list(context, condition_holds(context, node.condition) and node.yes or node.no)
		else
			execute(context, node)
		end
	end
end





-- =============================================
-- =============================================
-- ======= 4/ Public API =======================
-- =============================================
-- =============================================

--- What a preview shows for an operation that types no text.
local PREVIEW_MARKS = { enter = "↵", tab = "⇥" }

--- The one-line preview of an operation list: its text, Enter and Tab as signs, any
--- other key or effect in brackets.
--- @param ops table
--- @return string
function M.describe(ops)
	local out = {}
	for index, op in ipairs(ops) do
		local shown = op.text or op.paste or ""
		if op.key then shown = PREVIEW_MARKS[op.key] or "[" .. op.key .. "]"
		elseif op.open or op.workflow then shown = "[" .. (op.open or op.workflow) .. "]" end
		out[index] = shown:gsub("\r?\n", PREVIEW_MARKS.enter):gsub("\t", PREVIEW_MARKS.tab)
	end
	return table.concat(out)
end

--- Renders parsed nodes into the operation list.
--- @param registry table From `registry.index`.
--- @param nodes table The `nodes` of a successful parse.
--- @param env table The injected providers (see packages/features/hotstrings/docs/hotstring-templates.md).
--- @return table result { ok = true, ops, commits } or { ok = false, reason, name }
function M.render(registry, nodes, env)
	assert(type(env) == "table" and type(env.os) == "string" and type(env.provider) == "function",
		"template env needs os and provider")
	local context = {
		registry = registry, env = env, limits = registry.limits, ops = {}, pending = {}, chars = 0,
		lang = env.lang or registry.data.default_language, locals = {}, counters = {}, commits = {}, waited = 0, cursor = false, after = {},
	}
	local ok, failure = pcall(function()
		render_list(context, nodes)
		flush_text(context)
		if context.cursor then push(context, { cursor = true, after = table.concat(context.after) }) end
	end)
	if ok then return { ok = true, ops = context.ops, commits = context.commits } end
	if type(failure) == "table" and failure.refusal then return failure.refusal end
	error(failure, 0)
end

--- The provider calls a parsed template needs, so a driver can resolve them
--- (asynchronously if it must) before the synchronous render.
--- @param registry table From `registry.index`.
--- @param nodes table
--- @param preview boolean|nil True lists only what a preview may read.
--- @return table requirements { { name, argument }... } in first-use order.
--- @return boolean acts True when the template presses keys or touches the desktop.
function M.requirements(registry, nodes, preview)
	local seen, list, acts = {}, {}, false
	local function need(name, argument)
		local key = name .. ":" .. (argument or "")
		if not seen[key] then
			seen[key] = true
			list[#list + 1] = { name = name, argument = argument }
		end
	end
	local function visit_variable(node)
		local name = node.name
		if preview and registry.var[name].preview == "name" then return end
		if PROVIDER_VARIABLES[name] then need(name, nil)
		elseif name == "domain" then need("url", nil)
		elseif name == "clipboard_history" then need(name, string.format("%d", node.n))
		elseif name == "pi" then need(name, node.field)
		elseif name == "file" then need(name, node.path) end
		if name == "key" or name == "enter" or name == "tab" or name == "paste" or name == "open"
			or name == "workflow" or name == "notify" or name == "beep" then acts = true end
		for _, filter in ipairs(node.filters) do if filter.sink then acts = true end end
	end
	local function visit(list_of_nodes)
		for _, node in ipairs(list_of_nodes) do
			if node.t == "var" then visit_variable(node)
			elseif node.t == "repeat" then visit(node.body)
			elseif node.t == "if" then
				visit_variable(node.condition.subject)
				visit(node.yes)
				visit(node.no)
			end
		end
	end
	visit(nodes)
	return list, acts
end

return M
