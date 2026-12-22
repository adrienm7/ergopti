--- keyboard/engine/runtime/karabiner_names.lua

--- ==============================================================================
--- MODULE: Karabiner Names
--- DESCRIPTION:
--- The names Karabiner-Elements gives to the clock and to the timing parameters
--- of a manipulator, read by the rules that write them and the check that reads
--- them back.
--- ==============================================================================

return {
	-- The clock of a condition or a variable expression, in milliseconds.
	clock = "system.now.milliseconds",
	-- How long a press may last and still run to_if_alone.
	alone_timeout = "basic.to_if_alone_timeout_milliseconds",
	-- How long a press lasts before to_if_held_down runs.
	held_threshold = "basic.to_if_held_down_threshold_milliseconds",
	-- How long after the key-down to_delayed_action runs.
	delayed_action = "basic.to_delayed_action_delay_milliseconds",
}
