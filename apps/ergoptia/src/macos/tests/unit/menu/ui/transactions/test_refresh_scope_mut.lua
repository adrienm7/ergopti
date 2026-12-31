--- tests/unit/menu/ui/transactions/test_refresh_scope_mut.lua

--- ==============================================================================
--- MODULE: Menu Refresh Scope State Machine
--- DESCRIPTION:
--- Pins the values the menu owner exchanges with the scope tracker: the scope
--- identifiers, the nesting token and the independence of two trackers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")

local RefreshScope = World.load("menu.ui.transactions.refresh_scope")

helpers.describe("menu refresh scope state machine", function()
	helpers.it("names the full rebuild « all »", function()
		helpers.assert_eq(RefreshScope.ALL, "all")
	end)

	helpers.it("starts with no pending scope and outside any click", function()
		local scope = RefreshScope.new()
		helpers.assert_eq(scope.take(), nil)
		helpers.assert_eq(scope.enter_click("metrics"), nil, "no click encloses the first one")
	end)

	helpers.it("returns the enclosing click's branch, false when it owned none", function()
		local scope = RefreshScope.new()
		scope.enter_click("gestures")
		helpers.assert_eq(scope.enter_click(nil), "gestures")
		helpers.assert_eq(scope.enter_click(12), false, "a click without a branch is still a click")
		helpers.assert_eq(scope.enter_click("llm"), false, "a branch that is not a string owns nothing")
	end)

	helpers.it("restores the enclosing branch when a nested click ends", function()
		local scope = RefreshScope.new()
		scope.enter_click("gestures")
		local outer = scope.enter_click("shortcuts")
		scope.leave_click(outer)
		scope.request()
		helpers.assert_eq(scope.take(), "gestures")
	end)

	helpers.it("widens a branch scope when another branch asks before the refresh", function()
		local scope = RefreshScope.new()
		scope.enter_click("gestures")
		scope.request()
		scope.request()
		helpers.assert_eq(scope.take(), "gestures", "asking twice keeps the branch")
		scope.request()
		scope.enter_click("shortcuts")
		scope.request()
		helpers.assert_eq(scope.take(), "all")
		scope.request()
		helpers.assert_eq(scope.take(), "shortcuts", "the next refresh starts narrow again")
	end)

	helpers.it("keeps a widened scope wide when a branch asks afterwards", function()
		local scope = RefreshScope.new()
		scope.request()
		scope.enter_click("gestures")
		scope.request()
		helpers.assert_eq(scope.take(), "all")
	end)

	helpers.it("scopes a change to its branch, and to nothing once it ended or failed", function()
		local scope = RefreshScope.new()
		scope.within("shortcuts", scope.request)
		helpers.assert_eq(scope.take(), "shortcuts")
		local ok, failure = pcall(scope.within, "shortcuts", function() error("refused", 0) end)
		helpers.assert_eq({ ok, failure }, { false, "refused" })
		scope.request()
		helpers.assert_eq(scope.take(), "all", "the branch does not outlive its change")
	end)

	helpers.it("keeps two trackers independent", function()
		local first, second = RefreshScope.new(), RefreshScope.new()
		first.enter_click("gestures")
		first.request()
		helpers.assert_eq(second.take(), nil)
		helpers.assert_eq(first.take(), "gestures")
	end)
end)

return true
