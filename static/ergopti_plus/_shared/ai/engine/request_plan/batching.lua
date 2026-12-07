--- _shared/ai/engine/request_plan/batching.lua

--- ==============================================================================
--- MODULE: LLM Request Plan — Batching
--- DESCRIPTION:
--- Decides how many backend calls one prediction request takes: a batch profile
--- asks once for every variant, any other profile asks once per variant, one
--- after another. The rule is the one the shared prompt selector applies
--- (ai/engine/settings/profile_selector.lua: a batch prompt is a batch only above one
--- prediction), so the prompt asked for and the calls made cannot disagree.
---
--- FEATURES & RATIONALE:
--- 1. Pure: the profile's flag and the requested count in, a plan out.
--- 2. The per-call token multiplier comes from the same plan, so the budget of a
---    batch grows with its variants and a sequential variant keeps its own.
--- 3. llm.generation.sequential_mode is an input of the plan on every driver
---    (PPT-03, decided by the maintainer on 2026-11-19): `concurrent` says
---    whether the calls of one request may overlap, false when the switch is on,
---    when there is a single call and when the profile asks for a batch.
--- 4. The backend is an input too: `concurrent` is true only for a backend of
---    _shared/ai/data/inference.json candidates.concurrent_backends (Ollama), which
---    every driver then sends all the candidates' requests at once. Three
---    requests in a row cost three full latencies before the last candidate;
---    at once, they share the cached prompt prefix and the server's parallel
---    slots. M.backend_overlaps reads that list, so the drivers cannot differ.
---
--- Pinned by _shared/tests/corpus/llm/request_plan_batching_vectors.json.
--- ==============================================================================

local M = {}




-- =================================
-- =================================
-- ======= 1/ Public API ===========
-- =================================
-- =================================

--- Whether a backend serves the calls of one request concurrently.
--- @param candidates table The `candidates` section of _shared/ai/data/inference.json.
--- @param backend string The backend kind ("ollama", "mlx", "remote", ...).
--- @return boolean
function M.backend_overlaps(candidates, backend)
	if type(candidates) ~= "table" or type(candidates.concurrent_backends) ~= "table" then
		error("the candidates policy needs a concurrent_backends list", 2)
	end
	if type(backend) ~= "string" or backend == "" then error("backend must be a non-empty string", 2) end
	for _, name in ipairs(candidates.concurrent_backends) do
		if name == backend then return true end
	end
	return false
end

--- Plans the backend calls of one prediction request.
--- @param batch_profile boolean Whether the profile asks for a batch.
--- @param requested number Predictions the request asks for (at least 1).
--- @param sequential_mode boolean llm.generation.sequential_mode.
--- @param overlaps boolean Whether the backend serves calls concurrently (M.backend_overlaps).
--- @return table plan { mode = "batch"|"sequential", calls = number, per_call = number, concurrent = boolean }
function M.plan(batch_profile, requested, sequential_mode, overlaps)
	if type(batch_profile) ~= "boolean" then error("batch_profile must be a boolean", 2) end
	if type(requested) ~= "number" or requested ~= requested or requested < 1 or requested % 1 ~= 0 then
		error("requested must be a whole number from 1", 2)
	end
	if type(sequential_mode) ~= "boolean" then error("sequential_mode must be a boolean", 2) end
	if type(overlaps) ~= "boolean" then error("overlaps must be a boolean", 2) end
	if batch_profile and requested > 1 then
		return { mode = "batch", calls = 1, per_call = requested, concurrent = false }
	end
	return { mode = "sequential", calls = requested, per_call = 1,
		concurrent = requested > 1 and not sequential_mode and overlaps }
end

return M
