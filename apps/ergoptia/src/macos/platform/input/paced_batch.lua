--- platform/input/paced_batch.lua

--- ==============================================================================
--- MODULE: Paced Batch (macOS)
--- DESCRIPTION:
--- What prepare_collected_paced (synthetic_input.lua) asks of a paced batch and how
--- much of it is paced: its erases alone, for a terminal, or every key pair, for an
--- application that loses fast keys. Pure arithmetic: no event and no timer.
--- synthetic_input.lua requires it inline, being at Lua's limit of 200 locals.
--- ==============================================================================

local M = {}

--- Refuses a pacing request no owner can run.
--- @param delete_pairs number Zero only for a wholly paced batch.
--- @param delay_us number
--- @param erase_settle_us number|nil
function M.require_valid(delete_pairs, delay_us, erase_settle_us)
	assert(erase_settle_us == nil or (type(erase_settle_us) == "number" and erase_settle_us >= 0),
		"adapters.synthetic_input.prepare_collected_paced: the erase settle must not be negative")
	assert(type(delete_pairs) == "number" and delete_pairs >= (erase_settle_us and 0 or 1)
		and delete_pairs == math.floor(delete_pairs),
		"adapters.synthetic_input.prepare_collected_paced: delete_pairs must be a positive integer")
	assert(type(delay_us) == "number" and delay_us >= 1000,
		"adapters.synthetic_input.prepare_collected_paced: delay must be at least 1000 us")
end

--- How much of a batch is paced: its erases alone, or every pair of it.
--- @param event_count number Events of the batch.
--- @param delete_event_count number Leading erase events.
--- @param delay_us number
--- @param erase_settle_us number|nil Set for an application that loses fast keys.
--- @return number paced_event_count
--- @return number settle_ticks Ticks to wait between the erases and the rest.
function M.extent(event_count, delete_event_count, delay_us, erase_settle_us)
	if not erase_settle_us then return delete_event_count, 0 end
	assert(event_count % 2 == 0,
		"adapters.synthetic_input.prepare_collected_paced: a wholly paced batch holds key pairs only")
	if delete_event_count == 0 or event_count == delete_event_count then return event_count, 0 end
	-- One tick already separates two pairs.
	return event_count, math.max(0, math.ceil(erase_settle_us / delay_us) - 1)
end

return M
