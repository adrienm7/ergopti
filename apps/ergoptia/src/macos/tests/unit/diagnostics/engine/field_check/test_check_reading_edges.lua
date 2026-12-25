--- tests/unit/diagnostics/engine/field_check/test_check_reading_edges.lua

--- ==============================================================================
--- MODULE: Field Check Reading Edges (macOS)
--- DESCRIPTION:
--- A missing answer reads as not accepted, the checked path is shortened each
--- time it appears, a copy is told apart despite a trailing slash, a login item
--- is ours by one field and never by two halves, and a first count starts at
--- nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.logger.engine.logger", "diagnostics.engine.field_check.field_check",
	"diagnostics.engine.field_check.checks" }

--- Runs body over freshly loaded field check modules.
local function fresh(body)
	helpers.with_stub_scope(MODULES, function()
		package.loaded[MODULES[1]] = helpers.make_logger_stub()
		for index = 2, #MODULES do package.loaded[MODULES[index]] = nil end
		body(require(MODULES[3]), require(MODULES[2]))
	end)
end

--- The identifiers of the login items found in one background task listing.
local function found(Checks, fields)
	local text = "Records for UID 501\n #1:\n"
	for _, field in ipairs(fields) do text = text .. "  " .. field .. "\n" end
	return Checks.parse_btm(text, 501)
end

helpers.describe("field checks: what a text is read as", function()
	helpers.it("reads a missing assessment as not accepted", function()
		fresh(function(Checks)
			helpers.assert_eq(Checks.parse_assessment(nil), false)
		end)
	end)

	helpers.it("shortens a path holding pattern characters each time it appears", function()
		fresh(function(Checks)
			local app = "/A/Editor+.app"
			helpers.assert_eq(Checks.diagnostic_excerpt(app .. ": bad " .. app, app), "<app>: bad <app>")
		end)
	end)

	helpers.it("knows its own copy when the running path ends with a slash", function()
		fresh(function(Checks)
			helpers.assert_eq(Checks.classify_copy("/Applications/E.app", "/Applications/E.app/"), "this")
		end)
	end)

	helpers.it("takes a login item whose name alone begins with ours", function()
		fresh(function(Checks)
			helpers.assert_eq(#found(Checks, { "Name: Ergopti helper" }), 1)
		end)
	end)

	helpers.it("makes no name out of the end of one field and the start of the next", function()
		fresh(function(Checks)
			for _, fields in ipairs({
				{ "Name: ergo", "Identifier: pti.agent" },
				{ "Identifier: hammer", "URL: spoon" },
				{ "URL: file:///ergo", "Executable Path: pti" },
			}) do
				helpers.assert_eq(#found(Checks, fields), 0, fields[1])
			end
		end)
	end)

	helpers.it("counts every credit when nothing had been drained before", function()
		fresh(function(Checks, Engine)
			local drained, steps = nil, {}
			Engine.run("key_accounting", {
				keystats_facts = function() return { ledger_drained = drained, credit_source = "legacy" } end,
				count_keys = function(_, done)
					drained = 3
					done({ presses = 3, tap_running = true })
				end,
			}, function(result)
				for _, step in ipairs(result.steps) do steps[step.id] = step.value end
			end)
			helpers.assert_eq({ steps.ledger_credits, steps.double_count }, { "3", "suspected" })
		end)
	end)
end)
