--- clipboard/adapters/selection_reader.lua

--- ==============================================================================
--- MODULE: Clipboard Reader For The History (Linux)
--- DESCRIPTION:
--- Reads what the clipboard offers and one of its contents without holding the
--- loop that reads the keyboard: each read is a child process whose output is
--- gathered as it comes. The other uses of the clipboard (clipboard.lua) wait for
--- theirs, because a key is waiting for them.
---
--- FEATURES & RATIONALE:
--- 1. The offered formats are read alone first: a password manager's mark is seen
---    before a single byte of the content is asked for.
--- 2. A read is bounded in size and in time: an application may announce anything.
--- ==============================================================================

local M = {}

local Targets = require("clipboard.adapters.targets")
local Timings = require("core.timing.engine.timings")

local SELECTION_TIMEOUT_MS = Timings.ms("adapters", "clipboard_history_read_timeout_ms")
local TYPES_BYTES = require("ai.engine.policy.process_limits").defaults().max_output_bytes

--- See targets.lua.
M.PICTURE = Targets.PICTURE

local ARGUMENTS = {
	["wl-paste"] = {
		types = { "--list-types" },
		text = { "--no-newline" },
		picture = { "--no-newline", "--type", M.PICTURE },
	},
	["xclip"] = {
		types = { "-selection", "clipboard", "-t", "TARGETS", "-o" }, -- system-api: xclip's arguments
		text = { "-selection", "clipboard", "-o" },
		picture = { "-selection", "clipboard", "-t", M.PICTURE, "-o" },
	},
}

local _reads = 0

--- Opens the reader of one tool.
--- @param tool string "wl-paste" or "xclip".
--- @param start function|nil owned_process.start, for tests.
--- @return table reader { offers(done), text(bytes, done), picture(bytes, done), cancel() }
function M.new(tool, start)
	local arguments = ARGUMENTS[tool]
	if not arguments then error("unknown clipboard tool " .. tostring(tool), 2) end
	start = start or require("core.process.adapters.owned_process").start
	local reader, running = {}, nil

	--- Gathers the output of one run; done(bytes|nil).
	local function run(args, most, done)
		_reads = _reads + 1
		local parts = {}
		local operation = start(tool, args, {
			owner = "clipboard-history-read:" .. _reads, timeout_ms = SELECTION_TIMEOUT_MS, max_output_bytes = most,
			-- What is copied never enters the process owner's own diagnostics.
			capture_output = false,
			on_output = function(chunk, kind) if kind == "stdout" then parts[#parts + 1] = chunk end end,
		}, function(result)
			running = nil
			done(type(result) == "table" and result.ok == true and table.concat(parts) or nil)
		end)
		if type(operation) ~= "table" or operation.started ~= true then return done(nil) end
		-- A double may have answered already.
		if not operation.is_settled or not operation:is_settled() then running = operation end
	end

	--- What the clipboard offers.
	--- @param done function Receives { concealed, text, picture } of booleans, or
	---   nil when nothing can be read.
	function reader.offers(done)
		run(arguments.types, TYPES_BYTES, function(listing)
			if not listing then return done(nil) end
			local offers = { concealed = false, text = false, picture = false }
			for name in listing:gmatch("[^\r\n]+") do
				if name == Targets.HINT.name then offers.concealed = true
				elseif name == M.PICTURE then offers.picture = true
				elseif Targets.is_text_equivalent(name) and not Targets.BOOKKEEPING[name] then offers.text = true end
			end
			done(offers)
		end)
	end

	--- @param most integer Bytes past which the content is refused.
	--- @param done function Receives the content, or nil.
	function reader.text(most, done) run(arguments.text, most, done) end
	function reader.picture(most, done) run(arguments.picture, most, done) end

	--- Drops the read under way; its answer never comes.
	function reader.cancel()
		local operation = running
		running = nil
		if operation then operation:cancel() end
	end

	return reader
end

return M
