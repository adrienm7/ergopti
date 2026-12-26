--- tests/support/hotstrings/engine/output_channel.lua

--- ==============================================================================
--- MODULE: Output Channels for Transaction Tests
--- DESCRIPTION:
--- A recording channel, and the real virtual-keyboard writer with its custody
--- broker over a scripted backend. No native descriptor is opened.
--- ==============================================================================

local helpers = require("tests.helpers")
local Input = require("platform.input.event")

local M = {}

--- A transaction of the module under test.
function M.new_tx(channel)
	return helpers.load_module("hotstrings.engine.output_transaction").new(channel)
end

--- A channel recording every write as { code, value }.
--- @param options table|nil { is_open = fn, answer = fn(code, value) }
--- @return table channel
--- @return table calls
function M.channel(options)
	options = options or {}
	local calls = {}
	return {
		is_open = options.is_open,
		emit = function(code, value)
			calls[#calls + 1] = { code, value }
			if options.answer then return options.answer(code, value) end
			return true
		end,
	}, calls
end

--- Runs `body(writer, broker, keys)` with an open writer in custody.
--- @param options table { close = boolean, what the backend answers to a close }
--- @param body function
function M.with_custody(options, body)
	local saved = package.loaded["platform.input.uinput_writer"]
	local Writer = helpers.load_module("platform.input.uinput_writer")
	local Broker = require("platform.input.modifier_broker")
	local keys = {}
	Writer._set_backend({
		open = function() return 7 end,
		ioctl = function() return true end,
		close = function() return options.close ~= false end,
		write = function(_, bytes)
			local row = Input.decode(bytes)
			if row.type == Input.EV_KEY then keys[#keys + 1] = { row.code, row.value } end
			return true
		end,
	})
	assert(Writer.open())
	local broker = assert(Broker.attach(Writer))
	local ok, problem = pcall(body, Writer, broker, keys)
	Broker.detach(Writer)
	package.loaded["platform.input.uinput_writer"] = saved
	if not ok then error(problem, 0) end
end

return M
