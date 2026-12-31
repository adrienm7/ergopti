--- common/metrics/engine/journal/ledger_reasons.lua

--- ==============================================================================
--- MODULE: Why A Ledger Waits (Shared)
--- DESCRIPTION:
--- The reasons a data.sql is not read yet, in the words the log gives on every
--- computer.
--- ==============================================================================

return {
	cut_short = "its file is cut short; its rows are kept until the whole file is back",
	media_uncounted = "its media keys cannot be counted",
	read_back = "the history in data.sql is being read back",
	unnumbered = "no batch states its last row",
}
