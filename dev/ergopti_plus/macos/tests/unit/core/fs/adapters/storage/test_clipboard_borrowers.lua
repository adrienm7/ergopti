--- tests/unit/core/fs/adapters/storage/test_clipboard_borrowers.lua

--- ==============================================================================
--- MODULE: Clipboard Borrowing Admission Answers
--- DESCRIPTION:
--- Who holds a borrowed clipboard, as each family is told before its snapshot.
---
--- WHY:
--- A family that misses another one saves its temporary text as the clipboard of
--- the user, and the user's own copy is lost at the restore.
--- ==============================================================================

local helpers = require("tests.helpers")
local MODULE = "clipboard.borrowers"

--- Runs a body over a register without any family.
local function with_register(body)
	helpers.with_stub_scope({ MODULE }, function() body(require(MODULE)) end)
end

local function yes() return true end
local function no() return false end

helpers.describe("clipboard borrowers", function()
	helpers.it("name another family that holds the clipboard, never the one that asks", function()
		with_register(function(borrowers)
			helpers.assert_eq(borrowers.foreign_holder("text"), nil)
			borrowers.register("text", yes)
			borrowers.register("search", no)
			helpers.assert_eq({ borrowers.foreign_holder("text"), borrowers.foreign_holder("search") }, { nil, "text" })
			borrowers.register("text", no)
			helpers.assert_eq(borrowers.foreign_holder("search"), nil)
		end)
	end)

	helpers.it("count a family that cannot answer, but not one that answers another value", function()
		with_register(function(borrowers)
			borrowers.register("other", function() return 1 end)
			helpers.assert_eq(borrowers.foreign_holder("text"), nil)
			borrowers.register("other", function() error("gone") end)
			helpers.assert_eq(borrowers.foreign_holder("text"), "other")
		end)
	end)

	helpers.it("need a name and a way to ask", function()
		with_register(function(borrowers)
			for _, case in ipairs({ { nil, yes, "a clipboard borrower needs a family name" }, { "", yes, "a clipboard borrower needs a family name" },
				{ 5, yes, "a clipboard borrower needs a family name" }, { "text", true, "a clipboard borrower needs a holds predicate" } }) do
				local ok, reason = pcall(borrowers.register, case[1], case[2])
				helpers.assert_eq({ ok, reason:sub(-#case[3]) }, { false, case[3] })
			end
			helpers.assert_eq(borrowers.foreign_holder("search"), nil)
		end)
	end)
end)

return true
