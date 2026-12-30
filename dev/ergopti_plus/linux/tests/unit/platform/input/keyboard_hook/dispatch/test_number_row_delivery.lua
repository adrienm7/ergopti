--- tests/unit/platform/input/keyboard_hook/dispatch/test_number_row_delivery.lua

--- ==============================================================================
--- MODULE: How The Number Row Lives And Delivers
--- DESCRIPTION:
--- The pump drives the installed row and replaces it when its layout, its source
--- inventory or its own drive refuses. A digit a consumer takes is given back to
--- the row as suppressed; one whose callback failed is given back unused and
--- still reaches the application; one the row cannot write stops the capture
--- rather than leaving an unknown key state.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_rows")

local assert_eq = helpers.assert_eq
local KEY_1 = 2

helpers.describe("number row: driven by the pump", function()
	helpers.it("drives the installed row once per pump and keeps it", function()
		for _, answer in ipairs({ "true", "nil" }) do
			Rows.session(nil, function(s, rows)
				local drives = 0
				rows.on.drive = function() drives = drives + 1; if answer == "true" then return true end end
				s.hook.pump()
				s.hook.pump()
				assert_eq({ drives, rows.builds, rows.closes }, { 2, 1, 0 }, "a drive answering " .. answer .. " keeps the row")
			end)
		end
	end)

	helpers.it("replaces a row whose drive refuses or fails", function()
		for name, drive in pairs({ refuses = function() return false end, fails = function() error("map lost") end }) do
			Rows.session(nil, function(s, rows)
				rows.on.drive = drive
				s.hook.pump()
				rows.on.drive = nil
				assert_eq({ rows.builds, rows.closes }, { 2, 1 }, "a drive that " .. name)
				s.type({ KEY_1, 1 }, { KEY_1, 0 })
				assert_eq(s.wire, { "42:1", "2:1", "42:0", "2:0" }, "the new row types")
			end)
		end
	end)

	helpers.it("replaces a row bound to an inventory that changed", function()
		Rows.session(nil, function(s, rows)
			local inventory = s.finder.physical_sources
			s.finder.physical_sources = function(paths) return inventory(paths) end
			s.hook.pump()
			assert_eq({ rows.builds, rows.closes }, { 2, 1 })
		end)
	end)

	helpers.it("builds no second row while the first is not closed", function()
		Rows.session(nil, function(s, rows)
			rows.on.drive = function() return false end
			rows.on.close = function() return false end
			s.hook.pump()
			assert_eq(rows.builds, 1)
			rows.on.close = nil
		end)
	end)
end)

helpers.describe("number row: a digit another owner takes", function()
	helpers.it("tells the row which key was suppressed", function()
		Rows.session({ start = { onConsume = function() return true end } }, function(s, rows)
			s.type({ KEY_1, 1 }, { KEY_1, 0 })
			assert_eq({ s.wire, rows.suppressed, rows.retired }, { {}, { "1:2" }, {} })
			assert_eq(s.chars, {})
		end)
	end)

	helpers.it("stops the capture when the row refuses the suppression", function()
		Rows.session({ start = { onConsume = function() return true end } }, function(s, rows)
			rows.on.suppress = function() return false end
			s.type({ KEY_1, 1 })
			assert_eq(s.hook.isRunning(), false)
			assert_eq(s.hook.last_stop().reason, "emergency_stop")
		end)
	end)

	helpers.it("gives the plan back and still types the key when a callback fails", function()
		for _, name in ipairs({ "onPhysical", "onConsume" }) do
			Rows.session({ start = { [name] = function() error("consumer died") end } }, function(s, rows)
				s.type({ KEY_1, 1 })
				assert_eq(rows.retired, { 1 }, name .. " leaves no plan behind")
				assert_eq(rows.suppressed, {}, name .. " suppressed nothing")
				assert_eq(s.wire, { "2:1", "2:0" }, name .. ": the grabbed press reaches the application as a tap")
				assert_eq(s.hook.isRunning(), false, "a dead consumer ends the capture")
			end)
		end
	end)

	helpers.it("gives nothing back for the release of a row key", function()
		local fail = false
		Rows.session({ start = { onPhysical = function() if fail then error("consumer died") end end } }, function(s, rows)
			s.type({ KEY_1, 1 })
			fail = true
			s.type({ KEY_1, 0 })
			assert_eq(s.wire, { "42:1", "2:1", "42:0", "2:0" }, "the row's own release lifts the key")
			assert_eq(#rows.retired, 1, "its plan is retired once, by the row")
		end)
	end)
end)

helpers.describe("number row: a digit it cannot write", function()
	helpers.it("stops the capture, returns the plan and types no character", function()
		for name, refuse in pairs({
			refused = function() return false end,
			raised = function() error("compose lost") end,
		}) do
			Rows.session(nil, function(s, rows)
				rows.on.commit = refuse
				s.type({ KEY_1, 1 })
				assert_eq(s.hook.isRunning(), false, name)
				assert_eq(s.chars, {}, name .. ": an unproved digit is no text")
				assert_eq(rows.retired[1], 1, name)
				assert_eq(s.wire[#s.wire], "2:0", name .. ": the key does not stay down")
			end)
		end
	end)

	helpers.it("reports the text the row committed, not the one it announced", function()
		Rows.session(nil, function(s, rows)
			rows.on.commit = function() return true, "é", "committed" end
			s.type({ KEY_1, 1 }, { KEY_1, 0 })
			assert_eq(s.physical[1][3], "1", "announced before the key is written")
			assert_eq(s.first(s.chars), { "é" })
		end)
	end)

	helpers.it("types no character for a digit that wrote no text", function()
		Rows.session(nil, function(s, rows)
			rows.on.commit = function() return true, nil, "dead key" end
			s.type({ KEY_1, 1 }, { KEY_1, 0 })
			assert_eq(s.chars, {})
			assert_eq(s.hook.isRunning(), true)
		end)
	end)
end)
