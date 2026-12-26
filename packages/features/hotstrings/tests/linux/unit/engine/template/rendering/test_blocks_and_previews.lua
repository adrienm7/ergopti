--- tests/unit/hotstrings/engine/template/rendering/test_blocks_and_previews.lua

--- ==============================================================================
--- MODULE: Hotstring Template Blocks and Previews
--- DESCRIPTION:
--- Conditions, the keys and the caret of the operation list, the one-line
--- preview and what a driver reads before it renders.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("tests.unit.hotstrings.engine.template.rendering.render_probe")

local Renderer = require("hotstrings.engine.template.renderer")

local engine, of_clipboard = Probe.engine, Probe.of_clipboard

--- The names a driver must resolve, in order.
local function names(requirements)
	local out = {}
	for index, need in ipairs(requirements) do
		out[index] = need.argument and need.name .. "/" .. need.argument or need.name
	end
	return out
end

helpers.describe("template blocks and keys (hotstring-templates)", function()
	helpers.it("takes a branch on an empty value and on a different one", function()
		helpers.assert_eq(of_clipboard("{if:clipboard}yes{else}no{/if}", "a"), "yes")
		helpers.assert_eq(of_clipboard("{if:clipboard}yes{else}no{/if}", ""), "no")
		helpers.assert_eq(of_clipboard("{if:clipboard!=x}other{else}same{/if}", "x"), "same")
		helpers.assert_eq(of_clipboard("{if:clipboard!=x}other{else}same{/if}", "y"), "other")
	end)

	helpers.it("marks the Enter of a line break and the caret", function()
		helpers.assert_eq(Probe.render("{enter}").ops[1].line_break, true)
		local ops = Probe.render("a{cursor}b").ops
		helpers.assert_eq(ops[#ops], { cursor = true, after = "b" })
	end)

	helpers.it("refuses a chord on a system without chord modifiers", function()
		local ok, failure = pcall(Probe.render, "{key:a}", { os = "beos" })
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(failure):find("no chord modifiers", 1, true) ~= nil, tostring(failure))
	end)
end)

helpers.describe("template previews and requirements (hotstring-templates)", function()
	helpers.it("shows Tab, pasted text and nothing for a wait", function()
		helpers.assert_eq(Renderer.describe({ { key = "tab" }, { wait = 5 }, { paste = "p" }, { text = "t" } }), "⇥pt")
	end)

	helpers.it("names what a preview must not read, without reading it", function()
		local env = Probe.env({ secure_random = function() error("drawn in a preview") end })
		helpers.assert_eq(engine.preview(Probe.compile("{password} {selection}"), env), "‹password› ‹selection›")
	end)

	helpers.it("says why a template cannot be previewed", function()
		local text, reason = engine.preview(Probe.compile("{clipboard}"), Probe.env({ provider = function() return nil end }))
		helpers.assert_nil(text)
		helpers.assert_eq(reason, "provider_unavailable")
	end)

	helpers.it("asks a preview only for values already in memory", function()
		local compiled = Probe.compile("{selection}{clipboard}")
		helpers.assert_eq(names(engine.preview_requirements(compiled)), { "clipboard" })
		helpers.assert_eq(names(engine.requirements(compiled)), { "selection", "clipboard" })
	end)

	helpers.it("lists what a condition, its branches and a history entry need", function()
		local compiled = Probe.compile("{if:clipboard}{selection}{else}{title}{/if}{clipboard_history:3}")
		helpers.assert_eq(names(engine.requirements(compiled)),
			{ "clipboard", "selection", "title", "clipboard_history/3" })
	end)
end)
