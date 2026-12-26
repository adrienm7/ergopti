--- tests/unit/keyboard/engine/runtime_install/test_install_foreign_refusal.lua

--- ==============================================================================
--- MODULE: Owned Runtime Install Refusal Of Another Shape
--- DESCRIPTION:
--- A refusal whose token does not begin like the launcher's own used to raise
--- inside the command's callback: the install and the repair then never answered,
--- and every later request waited behind them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Harness = require("tests.support.keyboard.runtime_ports_harness")

local MODULE = "keyboard.adapters.runtime.install"
local TOKENS = { "9x", "Launcher_unsigned", "-late" }

--- Runs one role to its answer and returns what each of two requests got.
local function answers_of(Install, role, line)
	local installer = Install.new({
		launcher = function() return "/launcher" end,
		exists = function() return true end,
		fetch_driver = function() error("the driver is already there", 0) end,
		diagnose_launcher = function() error("no launcher reason was answered", 0) end,
		exec = function(_, _, _, done) done(77, line, "") end,
	})
	local seen = {}
	for _ = 1, 2 do
		installer[role](function(ok, reason, detail) seen[#seen + 1] = { ok, reason, detail } end)
	end
	return seen
end

helpers.describe("owned runtime install: a refusal of another shape", function()
	helpers.it("answers the refusal and leaves the next request free", function()
		Harness.with_module(MODULE, function(Install)
			for role, kind in pairs({ install = "INSTALL", repair = "REPAIR" }) do
				for _, token in ipairs(TOKENS) do
					local line = "OWNED_RUNTIME_" .. kind .. "_REQUEST|1|refused|" .. token .. "\n"
					local refused = { false, "install_refused", token }
					helpers.assert_eq(answers_of(Install, role, line), { refused, refused }, role .. " " .. token)
				end
			end
		end)
	end)
end)
