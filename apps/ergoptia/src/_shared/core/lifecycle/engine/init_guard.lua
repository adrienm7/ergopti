--- _shared/core/lifecycle/engine/init_guard.lua

--- ==============================================================================
--- MODULE: Init Guard
--- DESCRIPTION:
--- The refusal a stateful module gives when one of its public functions runs
--- before the module was initialised: one error line naming the caller, and a
--- false answer the caller returns at once.
---
--- FEATURES & RATIONALE:
--- 1. One spelling on both Lua drivers: macOS and Linux each carried the same
---    guard in a dozen modules, a copy per file, which the shared-literal
---    inventory counted as duplicated logic.
--- 2. The caller names its own logger, log tag, initialiser and missing
---    dependency, so each module's error line reads exactly as it did.
--- ==============================================================================

local M = {}

--- Answers whether a module is ready, logging the refusal when it is not.
--- @param logger table The calling module's logger (its error method is used).
--- @param tag string The calling module's log tag.
--- @param ready any Truthy once the module holds what the caller needs.
--- @param func_name string The public function that was called.
--- @param initialiser string The function that should have run first, e.g. "M.init()".
--- @param missing string What is missing, as the error line words it.
--- @return boolean True when ready.
function M.ready(logger, tag, ready, func_name, initialiser, missing)
	if ready then return true end
	logger.error(tag, "'%s' called before %s — %s.", func_name, initialiser, missing)
	return false
end

return M
