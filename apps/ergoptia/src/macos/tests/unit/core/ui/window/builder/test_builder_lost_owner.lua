--- tests/unit/core/ui/window/builder/test_builder_lost_owner.lua

--- ==============================================================================
--- MODULE: Webview Factory Without Its Owner
--- DESCRIPTION:
--- Proves that a window whose owner ends at any point of its construction is
--- deleted at once, with no further native call, that a page never opens under a
--- title the native side refused, and that a forgotten title receipt is freed.
---
--- WHY:
--- The owner is asked between two native calls, and any of them can close the
--- session. A window built after that answers to nobody and stays on screen.
--- ==============================================================================

local helpers = require("tests.helpers")
local Factory = require("tests.support.core.ui.webview_factory_fixture")
local Declared = require("tests.support.core.ui.declared_title_fixture")

--- Opens a window whose owner answers false from its `last`th question on.
--- @return userdata|nil view, integer asked, integer calls Native calls made by then.
local function open(Builder, record, focus, last)
	local asked, calls = 0, nil
	local view = Builder.show_webview(Factory.options({ html_string = false, assets_dir = "/App/", focus = focus,
		is_current = function()
			asked = asked + 1
			if asked >= last and not calls then calls = #record.events end
			return asked < last
		end }))
	return view, asked, calls
end

helpers.describe("webview factory: an owner that ends", function()
	for _, focus in ipairs({ false, true }) do
		helpers.it("deletes the window at each step and calls nothing else, focused: " .. tostring(focus), function()
			local questions
			Factory.with_factory(function(Builder, record)
				Builder.build_injected_html = function() return "<built>" end
				local view, asked = open(Builder, record, focus, math.huge)
				helpers.assert_true(rawequal(view, record.views[1]))
				questions = asked
			end)
			helpers.assert_eq(questions > 10, true)
			for last = 1, questions do
				Factory.with_factory(function(Builder, record)
					Builder.build_injected_html = function() return "<built>" end
					local view, _, calls = open(Builder, record, focus, last)
					helpers.assert_nil(view, "question " .. last)
					helpers.assert_eq({ #record.events, record.events[calls + 1] }, { calls + 1, "delete" }, "question " .. last)
					Factory.assert_free(Builder, record)
				end)
			end
		end)
	end

	helpers.it("is asked twice once the window is shown, and one refusal deletes it", function()
		for refused = 1, 2 do
			Factory.with_factory(function(Builder, record)
				local shown = nil
				record.on = function(event) if event == "show" then shown = 0 end end
				local view = Builder.show_webview(Factory.options({ focus = false, is_current = function()
					if shown then shown = shown + 1 end
					return shown ~= refused
				end }))
				helpers.assert_nil(view, "refusal " .. refused)
				helpers.assert_eq({ shown, record.events[#record.events] }, { refused, "delete" })
			end)
		end
	end)

	helpers.it("times a window by the monotonic clock's own unit", function()
		Factory.with_factory(function(Builder, record)
			record.now = 0
			record.on = function(event) if event == "show" then record.now = 5000000 end end
			Builder.show_webview(Factory.options())
			helpers.assert_eq(record.logs[#record.logs], "info: Webview 'Page' opened in 5000000 ms.")
		end)
	end)
end)

helpers.describe("webview factory: a declared title", function()
	helpers.it("opens nothing when the native side refuses it", function()
		Declared.with_builder({}, function(Builder, record)
			record.on = function(event) if event:find("^windowTitle") then error("title refused", 0) end end
			helpers.assert_nil(Builder.show_webview({ app_id = "the_app", frame = {}, html_string = "<p>", focus = false }))
			helpers.assert_eq(record.events[#record.events], "delete")
		end)
	end)

	helpers.it("is freed with the receipt nobody holds any more", function()
		Declared.with_builder({}, function(Builder)
			local alive = setmetatable({}, { __mode = "k" })
			alive[Declared.prepare(Builder, Declared.KINDS[1])] = true
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(next(alive))
		end)
	end)
end)

return true
