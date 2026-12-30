--- tests/unit/core/ui/adapters/test_page_loaded_answers.lua

--- ==============================================================================
--- MODULE: Page Loaded Answers
--- DESCRIPTION:
--- A window whose page gave no sign yet asks it whether one of its own functions
--- exists. It is told once the page says so, asked again until then, and left
--- alone as soon as nobody waits for it.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.ui.adapters.page_loaded", "core.timing.engine.deferred_work" }

--- Runs a body over a page whose questions and delays are recorded.
--- @param body function Receives the module and the fixture.
local function with_page(body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { waits = {}, asked = {}, told = 0, refused = {}, waiting = true, scheduled = "scheduled" }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(seconds, work, label)
			f.waits[#f.waits + 1] = { seconds, label, work }
			return f.scheduled
		end }
		f.view = { evaluateJavaScript = function(self, question, answer)
			f.asked[#f.asked + 1] = question
			f.answer = answer
			if f.native then return f.native(self) end
			return self
		end }
		f.options = {
			name = "showReport", seconds = 0.5, label = "report page",
			waiting = function() return f.waiting end,
			on_loaded = function() f.told = f.told + 1 end,
			on_refused = function(category) f.refused[#f.refused + 1] = category end,
		}
		--- Lets the last delay pass.
		function f.pass() f.waits[#f.waits][3]() end
		body(require("core.ui.adapters.page_loaded"), f)
	end)
end

helpers.describe("page_loaded.follow", function()
	helpers.it("asks after the delay and tells the window once the function exists", function()
		with_page(function(Page, f)
			helpers.assert_eq(Page.follow(f.view, f.options), "scheduled")
			helpers.assert_eq({ #f.waits, f.waits[1][1], f.waits[1][2], f.asked }, { 1, 0.5, "report page", {} })
			f.pass()
			helpers.assert_eq({ f.asked, f.told }, { { "typeof showReport" }, 0 })
			f.answer("function")
			helpers.assert_eq({ f.told, #f.waits, f.refused }, { 1, 1, {} })
		end)
	end)

	helpers.it("asks again while the page has no such function", function()
		with_page(function(Page, f)
			Page.follow(f.view, f.options)
			for round, answer in ipairs({ "undefined", false }) do
				f.pass()
				f.answer(answer)
				helpers.assert_eq({ f.told, #f.waits, f.waits[round + 1][1] }, { 0, round + 1, 0.5 })
			end
			f.pass()
			f.answer("function")
			helpers.assert_eq({ f.told, #f.asked, f.refused }, { 1, 3, {} })
		end)
	end)

	helpers.it("stops when the window waits no more", function()
		with_page(function(Page, f)
			Page.follow(f.view, f.options)
			f.pass()
			f.waiting = false
			f.answer("function")
			f.answer("undefined")
			f.pass()
			helpers.assert_eq({ f.told, #f.waits, #f.asked, f.refused }, { 0, 1, 1, {} })
		end)
	end)

	helpers.it("says why the view took no question, and asks again", function()
		for category, native in pairs({ ["submission refused"] = function() return nil end,
			["submission raised"] = function(view) error(view) end }) do
			with_page(function(Page, f)
				f.native = native
				Page.follow(f.view, f.options)
				f.pass()
				helpers.assert_eq({ f.refused, #f.waits, f.told }, { { category }, 2, 0 })
			end)
		end
	end)
end)

return true
