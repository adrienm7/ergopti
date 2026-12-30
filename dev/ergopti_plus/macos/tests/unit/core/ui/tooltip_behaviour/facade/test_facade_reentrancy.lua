--- tests/unit/core/ui/tooltip_behaviour/facade/test_facade_reentrancy.lua

--- ==============================================================================
--- MODULE: Tooltip Facade Reentrancy
--- DESCRIPTION:
--- Proves what the tooltip facade answers and repaints when one of its owners
--- calls back into it in the middle of an operation, and how an authoritative
--- hide holds the surface until it has settled.
---
--- WHY:
--- A native callback can paint a successor inside its predecessor's call. The
--- stale tail must neither cover it nor announce it twice, and no nested call
--- may report a hide complete that the outer one can still undo.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_facade_world")

local with_facade, once = World.run, World.once

helpers.describe("tooltip facade: the authoritative hide", function()
	for _, case in ipairs({ { "hide_forced", "llm.hide" }, { "hide_forced_silent", "llm.hide_silent" } }) do
		local method, llm_call = case[1], case[2]
		helpers.it(method .. " bypasses the row guard and holds the surface until it settles", function()
			with_facade(function(facade, world)
				helpers.assert_eq(facade[method](), true)
				helpers.assert_eq(world.take(), { llm_call, "hot.hide_forced" })
				for _, refused in ipairs({ llm_call, "hot.hide_forced" }) do
					world.answers[refused] = false
					helpers.assert_eq(facade[method](), false)
					helpers.assert_eq(world.take(), { llm_call, "hot.hide_forced" })
					helpers.assert_eq({ facade.hide(), facade.hide("session"), facade.show("a", false, true),
						facade.show_stacked({}, true), facade.show_loading("a", true), facade.show_predictions({}, 1, true) },
						{ false, false, false, false, false, false })
					helpers.assert_eq(world.take(), {}, "nothing paints or hides beside the owed cleanup")
					world.answers[refused] = nil
					helpers.assert_eq(facade[method](), true)
					world.take()
					helpers.assert_eq(facade.hide(), true, "a settled hide frees the surface")
					world.take()
				end
				helpers.assert_eq(world.errors, {})
			end)
		end)

		helpers.it(method .. " reports an owner that raises and stays owed", function()
			with_facade(function(facade, world)
				world.hooks["hot.hide_forced"] = function() error("native") end
				helpers.assert_eq(facade[method](), false)
				helpers.assert_eq(#world.errors, 1)
				helpers.assert_contains(world.errors[1][3], "native")
				helpers.assert_eq(facade.show("a", false, true), false)
				world.hooks["hot.hide_forced"] = nil
				helpers.assert_eq(facade[method](), true)
				helpers.assert_eq(facade.show("a", false, true), true)
			end)
		end)
	end

	helpers.it("uses the logged hide when the silent one is missing", function()
		with_facade(function(facade, world)
			world.llm.hide_silent = nil
			helpers.assert_eq(facade.hide_forced_silent(), true)
			helpers.assert_eq(world.take(), { "llm.hide", "hot.hide_forced" })
		end)
	end)

	helpers.it("cannot complete from inside an operation, which then commits nothing", function()
		with_facade(function(facade, world)
			local inner
			once(world, "hot.show_loading", function() inner = facade.hide_forced() end)
			helpers.assert_eq(facade.show_loading("a", true), false)
			helpers.assert_eq(inner, false)
			helpers.assert_eq(world.take(), { "llm.hide", "hot.show_loading" })
			helpers.assert_eq(world.errors, {}, "an owed hide is no failed repair")
			helpers.assert_eq(facade.hide(), false)
			helpers.assert_eq(facade.hide_forced(), true)
			helpers.assert_eq(facade.hide(), true)
		end)
	end)

	helpers.it("a request made during another one supersedes it", function()
		with_facade(function(facade, world)
			local inner
			once(world, "llm.hide", function() inner = facade.hide_forced() end)
			helpers.assert_eq(facade.hide_forced(), false)
			helpers.assert_eq(inner, false)
			helpers.assert_eq(facade.hide(), false, "the newer request is still owed")
			helpers.assert_eq(facade.hide_forced(), true)
		end)
	end)
end)

helpers.describe("tooltip facade: a successor painted from inside a call", function()
	helpers.it("is repaired after the stale tail and published once", function()
		with_facade(function(facade, world)
			local published, inner, contents = 0, nil, {}
			facade.set_on_show_callback(function() published = published + 1; return true end)
			world.hooks["hot.show_loading"] = function(content) contents[#contents + 1] = content end
			once(world, "llm.hide", function() inner = facade.show_loading("next", true, "tint") end)
			helpers.assert_eq(facade.show_loading("stale", true), false)
			helpers.assert_eq(inner, true)
			helpers.assert_eq(contents, { "next", "next" }, "the stale content is never painted")
			helpers.assert_eq(world.last, table.pack("next", true, "tint"))
			helpers.assert_eq(published, 1)
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("does not end the call it was painted from", function()
		with_facade(function(facade, world)
			local answers
			once(world, "llm.hide", function()
				answers = { facade.show_loading("next", true), facade.hide() }
			end)
			helpers.assert_eq(facade.show_loading("stale", true), false)
			helpers.assert_eq(answers, { true, false }, "a plain hide is still refused after the nested paint")
			helpers.assert_eq(world.take(),
				{ "llm.hide", "llm.hide", "hot.show_loading", "llm.hide", "hot.show_loading" })
		end)
	end)

	helpers.it("is repainted with its own arguments for predictions", function()
		with_facade(function(facade, world)
			local paints = {}
			world.hooks["llm.show_predictions"] = function(...)
				paints[#paints + 1] = table.pack(...)
			end
			local live = function() return true end
			once(world, "llm.hide", function()
				facade.show_predictions({ "p" }, 2, true, "info", "alt", 3, { "cmd" }, "tint", "text", 4, "id", live)
			end)
			helpers.assert_eq(facade.hide(), false)
			helpers.assert_eq(#paints, 2)
			for _, paint in ipairs(paints) do
				helpers.assert_eq({ table.unpack(paint, 1, 11) },
					{ { "p" }, 2, true, "info", "alt", 3, { "cmd" }, "tint", "text", 4, "id" })
				helpers.assert_eq(paint.n, 12)
				helpers.assert_eq(type(paint[12]), "function")
			end
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("that failed is not repaired, and the loss is reported", function()
		with_facade(function(facade, world)
			once(world, "llm.hide", function()
				world.answers["hot.show_loading"] = false
				helpers.assert_eq(facade.show_loading("next", true), false)
			end)
			helpers.assert_eq(facade.hide(), false)
			helpers.assert_eq(world.take(), { "llm.hide", "llm.hide", "hot.show_loading" })
			helpers.assert_eq(#world.errors, 1)
		end)
	end)
end)

helpers.describe("tooltip facade: a successor painted from inside a call (2)", function()
	helpers.it("whose repair is refused or raises is reported once", function()
		for _, failure in ipairs({ "refuse", "raise" }) do
			with_facade(function(facade, world)
				once(world, "llm.hide", function()
					facade.show_loading("next", true)
					if failure == "refuse" then world.answers["hot.show_loading"] = false
					else world.hooks["hot.show_loading"] = function() error("native") end end
				end)
				helpers.assert_eq(facade.hide(), false)
				helpers.assert_eq(world.take(), { "llm.hide", "llm.hide", "hot.show_loading", "llm.hide", "hot.show_loading" })
				helpers.assert_eq(#world.errors, 1)
			end)
		end
	end)

	helpers.it("that keeps being superseded is repaired sixteen times at most", function()
		with_facade(function(facade, world)
			local nested, paints = false, 0
			world.hooks["hot.show_loading"] = function()
				paints = paints + 1
				if nested then return end
				nested = true
				helpers.assert_eq(facade.show_loading("next", true), true)
				nested = false
			end
			helpers.assert_eq(facade.show_loading("first", true), false)
			helpers.assert_eq(paints, 34, "the call, its successor, then two paints a repair")
			helpers.assert_eq(#world.errors, 1)
			world.hooks["hot.show_loading"] = nil
			helpers.assert_eq(facade.show_loading("later", true), true, "the repair is over")
		end)
	end)

	helpers.it("repairs the last successor when a repair is superseded once", function()
		with_facade(function(facade, world)
			local contents = {}
			local plan = { stale = "second", second = "third" }
			world.hooks["hot.show_loading"] = function(content)
				contents[#contents + 1] = content
				local next_content = plan[content]
				-- The successor's first paint stays alone; its repaint is superseded.
				if content == "second" and #contents == 2 then return end
				plan[content] = nil
				if next_content then facade.show_loading(next_content, true) end
			end
			helpers.assert_eq(facade.show_loading("stale", true), false)
			helpers.assert_eq(contents, { "stale", "second", "second", "third", "third" })
			helpers.assert_eq(world.errors, {})
		end)
	end)
end)

--- Paints predictions from inside a hide, so that the hide repairs them, and
--- acts whenever the request's predicate is asked after that second paint.
--- @param on_question function Receives the number of the question.
local function repair_predictions(facade, world, on_question)
	local paints, questions = 0, 0
	local function live()
		if paints == 2 then
			questions = questions + 1
			on_question(questions)
		end
		return true
	end
	world.hooks["llm.show_predictions"] = function() paints = paints + 1 end
	once(world, "llm.hide", function()
		facade.show_predictions({ "p" }, 1, true, nil, nil, nil, nil, nil, nil, 1, "id", live)
	end)
	helpers.assert_eq(facade.hide(), false)
end

helpers.describe("tooltip facade: a predicate asked at the end of a repair", function()
	helpers.it("cannot hide what is being repaired", function()
		with_facade(function(facade, world)
			local answers = {}
			repair_predictions(facade, world, function() answers[#answers + 1] = facade.hide() end)
			helpers.assert_eq(#answers >= 2, true)
			for _, answer in ipairs(answers) do helpers.assert_eq(answer, false) end
			helpers.assert_eq(world.take(), { "llm.hide", "hot.dismiss_silent", "llm.show_predictions",
				"hot.dismiss_silent", "llm.show_predictions" })
		end)
	end)

	helpers.it("has its own successor repainted once", function()
		with_facade(function(facade, world)
			local contents = {}
			world.hooks["hot.show_loading"] = function(content) contents[#contents + 1] = content end
			repair_predictions(facade, world, function(question)
				-- After its repaint, the paint asks once and the finished repair once
				-- more: that last question is asked outside any call of the facade.
				if question ~= 2 then return end
				once(world, "llm.hide_session", function() facade.show_loading("newest", true) end)
				facade.hide("session")
			end)
			helpers.assert_eq(contents, { "newest", "newest" }, "its own paint, then the one repair in progress")
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("owes the forced hide it asks for", function()
		with_facade(function(facade, world)
			local answers = {}
			repair_predictions(facade, world, function(question)
				if question == 1 then answers[#answers + 1] = facade.hide_forced() end
			end)
			helpers.assert_eq(answers, { false })
			helpers.assert_eq(world.errors, {})
			helpers.assert_eq(facade.hide(), false)
			helpers.assert_eq(facade.hide_forced(), true)
		end)
	end)
end)

return true
