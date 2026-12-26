--- tests/unit/ai/engine/bootstrap/test_exit_signal_names.lua

--- ==============================================================================
--- MODULE: Bootstrap Exit Signal Names
--- DESCRIPTION:
--- A field log must name the signal that ended an installer. The names follow
--- Darwin's <sys/signal.h>, which differs from the Linux numbers above 6, so the
--- expected list below is copied from that header and not from this host.
--- ==============================================================================

local helpers = require("tests.helpers")
local ExitSignal = require("ai.engine.bootstrap.exit_signal")

-- Signals 1 to 31 in header order.
local DARWIN = "HUP INT QUIT ILL TRAP ABRT EMT FPE KILL BUS SEGV SYS PIPE ALRM TERM URG STOP TSTP CONT CHLD "
	.. "TTIN TTOU IO XCPU XFSZ VTALRM PROF WINCH INFO USR1 USR2"

helpers.describe("bootstrap exit signal names", function()
	helpers.it("names every Darwin signal from its 128 + N status", function()
		local number = 0
		for name in DARWIN:gmatch("%S+") do
			number = number + 1
			helpers.assert_eq(ExitSignal.name(128 + number), "SIG" .. name)
		end
		helpers.assert_eq(number, 31)
	end)

	helpers.it("leaves an ordinary or out-of-range status unnamed", function()
		for _, status in ipairs({ -1, 0, 1, 9, 127, 128, 160, 247 }) do
			helpers.assert_nil(ExitSignal.name(status), "status " .. status)
		end
	end)

	helpers.it("accepts an integral float but no fraction, text or missing status", function()
		helpers.assert_eq(ExitSignal.name(137.0), "SIGKILL")
		helpers.assert_nil(ExitSignal.name(137.5))
		helpers.assert_nil(ExitSignal.name("137"))
		helpers.assert_nil(ExitSignal.name(nil))
	end)
end)
