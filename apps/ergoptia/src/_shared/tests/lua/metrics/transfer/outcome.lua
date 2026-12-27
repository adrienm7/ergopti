--- _shared/tests/lua/metrics/transfer/outcome.lua

--- ==============================================================================
--- MODULE: Transfer Job Answer
--- DESCRIPTION:
--- What a statistics transfer job answers, for the contracts that run one with a
--- runner that calls back at once.
--- ==============================================================================

--- Starts a job and returns its one answer.
--- @param helpers table The driver's test helpers.
--- @param start function The job, taking its arguments and then its callback.
--- @return any The result.
--- @return any The reason of a refusal.
return function(helpers, start, ...)
	local called, result, reason = 0, nil, nil
	local args = { ... }
	args[#args + 1] = function(value, why) called, result, reason = called + 1, value, why end
	start((table.unpack or unpack)(args))
	helpers.assert_eq(called, 1, "a job answers once")
	return result, reason
end
