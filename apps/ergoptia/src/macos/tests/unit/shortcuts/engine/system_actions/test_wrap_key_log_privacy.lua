--- tests/unit/shortcuts/engine/system_actions/test_wrap_key_log_privacy.lua

--- ==============================================================================
--- MODULE: Wrap Tap Log Privacy Tests
--- DESCRIPTION:
--- The tap that wraps a selection sees every punctuation key the user types. The
--- key itself must never reach the log, on its ordinary line or on the error
--- line of an unusable wrap pair.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.core.system_actions_fixture")

--- Types one physical symbol into the tap and returns everything it logged.
--- @param pair table The wrap pair configured for the symbol.
--- @param deferred boolean Whether the tap leaves a diagnostic to run after it returns.
--- @return string journal
local function journal_of(pair, deferred)
	local lines = {}
	fixture.with_fixture(function()
		local logger = helpers.make_logger_stub()
		local function keep(_, message, ...) lines[#lines + 1] = string.format(message, ...) end
		logger.debug, logger.error = keep, keep
		local loaded = fixture.load_h01_system({
			logger = logger,
			text_actions = {
				WRAP_PAIRS = { ["§"] = pair },
				DEFAULT_WRAP_PAIRS = { ["§"] = pair },
				read_ax_selection = function() return nil end,
				wrap_selection = function() error("no selection must not wrap") end,
			},
		})
		loaded.system.bind_wrap_text_if_selected(nil)
		local tap = loaded.hs.eventtap.__taps[#loaded.hs.eventtap.__taps]
		tap.fn(fixture.physical_key_down(loaded, 25, "§", {}))
		if deferred then fixture.fire_post_callback_actions(loaded.hs) end
	end)
	return table.concat(lines, "\n")
end

helpers.describe("wrap tap: the typed symbol stays out of the log", function()
	helpers.it("reports the decision without the key", function()
		local journal = journal_of({ left = "§", right = "§" })
		helpers.assert_true(journal:find("wrap ", 1, true) ~= nil, "the decision is logged")
		helpers.assert_nil(journal:find("§", 1, true), "the typed symbol must not reach the log")
	end)

	helpers.it("reports an unusable pair without the key", function()
		local journal = journal_of({ left = "§" }, true)
		helpers.assert_true(journal:find("Invalid active wrap pair", 1, true) ~= nil, "the refusal is logged")
		helpers.assert_nil(journal:find("§", 1, true), "the typed symbol must not reach the log")
	end)
end)
