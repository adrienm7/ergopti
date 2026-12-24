--- _shared/hotstrings/engine/template/init.lua

--- ==============================================================================
--- MODULE: Hotstring Output Templates
--- DESCRIPTION:
--- The shared, pure engine of `template = true` hotstring entries. A driver
--- builds one engine from the decoded registry
--- (`_shared/hotstrings/data/template_variables.json`), compiles each entry's
--- `output` when it loads (a refusal keeps the entry out and is shown once), and
--- at expansion time resolves the providers the template needs, renders it to
--- an operation list, executes the operations through its own output path and
--- persists the returned `commits`.
---
--- FEATURES & RATIONALE:
--- 1. One grammar and one registry for macOS, Linux, Windows and the editor:
---    the JavaScript port (_shared/ui/hotstring_template.js) and the AutoHotkey
---    port replay `_shared/tests/corpus/hotstrings/template_vectors.json`.
--- 2. Providers are injected; the engine never reads the clipboard, the clock
---    or the filesystem, so it is testable without an operating system.
--- 3. Async providers fit: `requirements` lists what to fetch, the driver
---    fetches it however it must, then `render` runs synchronously on the
---    fetched values (see `values_provider`).
---
--- Contract: packages/features/hotstrings/docs/hotstring-templates.md.
--- Pure: no logger, no clock, no platform, runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Registry = require("hotstrings.engine.template.registry")
local Parser = require("hotstrings.engine.template.parser")
local Renderer = require("hotstrings.engine.template.renderer")

local M = {}

--- The reasons a provider may refuse with (`secure_field`, `cancelled`, ...).
M.PROVIDER_REFUSALS = Renderer.PROVIDER_REFUSALS

--- Builds an engine over a decoded registry.
--- @param data table The decoded `template_variables.json`.
--- @return table engine { registry, limits, compile, requirements, render }
function M.new(data)
	local registry = Registry.index(data)
	local engine = { registry = registry, limits = registry.limits }

	--- Parses an entry's output.
	--- @param template string
	--- @param options table|nil { os = "windows"|"macos"|"linux" }
	--- @return table compiled { ok = true, nodes } or { ok = false, reason, pos, name }
	function engine.compile(template, options)
		assert(type(template) == "string", "template output must be a string")
		local result = Parser.parse(registry, template, options)
		assert(result.ok or registry.parse_refusal[result.reason], "template parser returned an unknown reason")
		return result
	end

	--- The provider calls to resolve before `render`.
	--- @param compiled table A successful `compile` result.
	--- @return table requirements { { name, argument }... }
	--- @return boolean acts True when the template presses keys or touches the desktop.
	function engine.requirements(compiled)
		return Renderer.requirements(registry, compiled.nodes)
	end

	--- The provider calls a preview needs: only values already in memory.
	--- @param compiled table A successful `compile` result.
	--- @return table requirements { { name, argument }... }
	function engine.preview_requirements(compiled)
		return (Renderer.requirements(registry, compiled.nodes, true))
	end

	--- One line that shows what a template would type now. A variable the registry marks
	--- `preview = "name"` (a password, a random draw, a counter, the selection) shows its
	--- name between ‹ › instead of a value, and nothing is counted or drawn.
	--- @param compiled table A successful `compile` result.
	--- @param env table As for `render`.
	--- @return string|nil text nil when the template would be refused.
	--- @return string|nil reason The render refusal.
	function engine.preview(compiled, env)
		local result = Renderer.render(registry, compiled.nodes, setmetatable({ preview = true }, { __index = env }))
		if not result.ok then return nil, result.reason end
		return Renderer.describe(result.ops)
	end

	--- Whether a template draws a secret (a password): the driver then keeps its
	--- text out of the statistics, the histories and the AI context.
	--- @param compiled table A successful `compile` result.
	--- @return boolean
	function engine.is_secret(compiled)
		return compiled.secret == true
	end

	--- Renders a compiled template.
	--- @param compiled table A successful `compile` result.
	--- @param env table See packages/features/hotstrings/docs/hotstring-templates.md, "The env contract".
	--- @return table result { ok = true, ops, commits } or { ok = false, reason, name }
	function engine.render(compiled, env)
		local result = Renderer.render(registry, compiled.nodes, env)
		assert(result.ok or registry.render_refusal[result.reason], "template renderer returned an unknown reason")
		return result
	end

	return engine
end

--- The key a prefetched provider value is stored under.
--- @param name string
--- @param argument string|nil
--- @return string
function M.provider_key(name, argument)
	return name .. ":" .. (argument or "")
end

--- An `env.provider` that serves values a driver fetched beforehand.
--- @param values table key (see `provider_key`) -> { value = string } or { reason = string }
--- @return function provider
function M.values_provider(values)
	return function(name, argument)
		local entry = values[M.provider_key(name, argument)]
		if entry == nil then return nil, "unavailable" end
		return entry.value, entry.reason
	end
end

return M
