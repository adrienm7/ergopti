--- tests/unit/core/ui/editors/test_numeric_prompt_page_ownership.lua

--- ==============================================================================
--- MODULE: Numeric Prompt Page Ownership
--- DESCRIPTION:
--- One number is asked of one page: what the page is sent, which answers reach
--- the setter and what survives a page that closes, dies or is replaced while a
--- native call is running. Over a scripted page manager: no window opens.
--- ==============================================================================

local h = require("tests.helpers")
local Prompt = h.load_module("core.ui.ui.numeric_prompt")
local Pages = require("tests.support.core.numeric_prompt_pages")

local CONTEXT = "llm.generation.context_length"
local TEMPERATURE = "llm.generation.temperature"

--- Runs one case over a fresh page manager.
local function with_world(body) Pages.with_world(Prompt, body) end

h.describe("numeric prompt: asking", function()
	h.it("sends the page the title, hint, value, range and request epoch", function()
		with_world(function(world)
			h.assert_eq(Prompt.bridge_name, "numeric_prompt_bridge")
			h.assert_eq(world.ask(), true)
			local sent = world.pushed()
			h.assert_eq({ sent.title, sent.hint, sent.value }, { "Title", "Hint", 100 })
			h.assert_contains(sent.range, "80")
			h.assert_contains(sent.range, "4000")
			h.assert_eq(type(sent.request_epoch), "number")
			world.ask({ title = false, hint = false })
			h.assert_eq(world.pushed().request_epoch, sent.request_epoch + 1)
			h.assert_eq({ world.pushed().title, world.pushed().hint }, { "", "" })
		end)
	end)

	h.it("refuses a request no page may ask", function()
		local refused = {
			not_a_table = "x",
			no_setter = { key = CONTEXT, value = 100 },
			not_a_number = { key = "shortcuts.chatgpt_url", value = "https://example.org", on_save = print },
			typed_in_another_unit = { key = "tap_hold.time_activation_seconds", value = 0.2, on_save = print },
			unknown_key = { key = "no.such.setting", value = 1, on_save = print },
			value_out_of_range = { key = CONTEXT, value = 79, on_save = print },
		}
		for name, request in pairs(refused) do
			with_world(function(world)
				h.assert_eq(Prompt.ask(request, world.manager), false, name)
				h.assert_eq(world.shows, 0, name)
				h.assert_eq(world.logs.error, 1, name)
			end)
		end
		with_world(function(world)
			h.assert_eq(world.ask({ key = TEMPERATURE, value = 0.5 }), true, "a decimal is a number")
		end)
	end)

	h.it("opens nothing over an incomplete page manager", function()
		with_world(function(world)
			h.assert_eq(Prompt.ask(world.request(), nil), false)
		end)
		for _, method in ipairs({ "show", "eval_js", "hide", "is_visible", "current_epoch", "page_current" }) do
			with_world(function(world)
				world.manager[method] = nil
				h.assert_eq(Prompt.ask(world.request(), world.manager), false, method)
				h.assert_eq(world.shows, 0, method)
				h.assert_eq(world.logs.error, 1, method)
			end)
		end
	end)

	h.it("keeps the previous request when the window does not show", function()
		for name, show in pairs({ raises = function() error("no display") end, refuses = function() return false end,
			unclear = function() return "yes" end }) do
			with_world(function(world)
				world.ask({ title = "first" })
				world.on.show = show
				h.assert_eq(world.ask({ title = "second" }), false, name)
				h.assert_eq(world.logs.error, 1, name)
				h.assert_eq(world.ready_title(), "first", name)
			end)
		end
	end)

	h.it("counts no page without a numeric epoch", function()
		with_world(function(world)
			world.epoch = "five"
			h.assert_eq(world.ask(), false)
			h.assert_eq(#world.scripts, 0)
			h.assert_eq(Prompt.is_pending(), false)
		end)
	end)
end)

h.describe("numeric prompt: asking (2)", function()
	h.it("counts no page when the manager knows no epoch at all", function()
		with_world(function(world)
			world.epoch = nil
			h.assert_eq(world.ask(), false)
			h.assert_eq(#world.scripts, 0)
		end)
	end)

	h.it("sends nothing it cannot encode", function()
		with_world(function(world)
			h.assert_eq(world.ask({ title = function() end }), false)
			h.assert_eq(#world.scripts, 0)
		end)
	end)

	h.it("leaves alone a page that replaced its own during the push", function()
		with_world(function(world)
			world.on.eval = function()
				world.epoch = 6
				return false
			end
			h.assert_eq(world.ask(), false)
			h.assert_eq(#world.hides, 0)
			h.assert_eq(world.logs.error, 1, "it is reported all the same")
		end)
	end)

	h.it("reports a replacement only when there was a request to replace", function()
		with_world(function(world)
			world.ask()
			h.assert_eq(world.logs.info, 0)
			world.ask()
			h.assert_eq(world.logs.info, 1)
		end)
	end)
end)

h.describe("numeric prompt: asking (3)", function()
	h.it("lets a request made during a native call win over the one making it", function()
		--- Asks a second request from inside one native call of the first.
		local function reenter(world, call, result)
			world.on[call] = function()
				world.on[call] = nil
				world.ask({ title = "inner" })
				return result
			end
		end
		local cases = { { "info", nil, earlier = true }, { "show", false }, { "epoch", 5 } }
		for _, case in ipairs(cases) do
			with_world(function(world)
				if case.earlier then world.ask({ title = "earlier" }) end
				reenter(world, case[1], case[2])
				local shows = world.shows
				h.assert_eq(world.ask({ title = "outer" }), false, case[1])
				h.assert_eq(world.shows - shows, 2, case[1])
				h.assert_eq(world.logs.error, 0, case[1])
				h.assert_eq(world.ready_title(), "inner", case[1])
			end)
		end
		with_world(function(world)
			world.on.eval = function()
				world.on.eval = nil
				world.ask({ title = "inner" })
				return false
			end
			h.assert_eq(world.ask({ title = "outer" }), false)
			h.assert_eq(world.logs.error, 0)
			h.assert_eq(#world.hides, 0, "the newer request's window stays")
			h.assert_eq(world.ready_title(), "inner")
		end)
		with_world(function(world)
			world.on.eval = function() return false end
			world.on.hide = function()
				world.on.eval, world.on.hide = nil, nil
				world.ask({ title = "inner" })
				return true
			end
			h.assert_eq(world.ask({ title = "outer" }), false)
			h.assert_eq(world.logs.error, 0)
			h.assert_eq(world.ready_title(), "inner")
		end)
	end)

	h.it("closes a page the request cannot reach and goes back to the previous one", function()
		for name, eval in pairs({ refused = function() return false end, raises = function() error("gone") end,
			unclear = function() return "ok" end }) do
			with_world(function(world)
				world.ask({ title = "first" })
				world.on.eval = eval
				h.assert_eq(world.ask({ title = "second" }), false, name)
				h.assert_eq(world.hides, { 5 }, name)
				h.assert_eq(world.logs.error, 1, name)
				world.on.eval = nil
				h.assert_eq(world.ready_title(), "first", name)
			end)
		end
	end)

	h.it("forgets a previous request whose page is no longer ready", function()
		with_world(function(world)
			world.ask({ title = "first" })
			world.on.eval = function()
				world.live = false
				return false
			end
			h.assert_eq(world.ask({ title = "second" }), false)
			h.assert_eq(Prompt.is_pending(), false)
		end)
	end)
end)

h.describe("numeric prompt: asking (4)", function()
	h.it("keeps the new request when its unreachable window will not close", function()
		local refusals = {
			hide_refuses = { "hide", function() return false end },
			hide_raises = { "hide", function() error("busy") end },
			hide_unclear = { "hide", function() return "done" end },
			still_visible = { "visible", function() return true end },
			visibility_unknown = { "visible", function() return nil end },
			visibility_raises = { "visible", function() error("gone") end },
		}
		for name, refusal in pairs(refusals) do
			with_world(function(world)
				world.ask({ title = "first" })
				world.on.eval = function() return false end
				world.on[refusal[1]] = refusal[2]
				h.assert_eq(world.ask({ title = "second" }), false, name)
				world.on.eval = nil
				h.assert_eq(world.ready_title(), "second", name)
			end)
		end
	end)

	h.it("fails a push to a page that dies around it", function()
		for _, count in ipairs({ 0, 1, 2 }) do
			with_world(function(world)
				world.on.page = Pages.dies_after(count)
				h.assert_eq(world.ask(), false, "dies after " .. count)
				h.assert_eq(#world.scripts, count == 2 and 1 or 0, "dies after " .. count)
			end)
		end
		for name, live in pairs({ unclear = 1, refused = false }) do
			with_world(function(world)
				world.live = live
				h.assert_eq(world.ask(), false, name)
				h.assert_eq(#world.scripts, 0, name)
			end)
		end
		with_world(function(world)
			world.on.page = function() error("gone") end
			h.assert_eq(world.ask(), false)
			h.assert_eq(#world.scripts, 0)
		end)
	end)

	h.it("sends nothing once the manager's page authority changed", function()
		for _, method in ipairs({ "page_current", "current_epoch" }) do
			local call = method == "page_current" and "page" or "epoch"
			with_world(function(world)
				local original = world.manager[method]
				world.on.show = function()
					world.manager[method] = function(...) return original(...) end
					return true
				end
				h.assert_eq(world.ask(), false, method)
				h.assert_eq(#world.scripts, 0, method)
			end)
			with_world(function(world)
				local original = world.manager[method]
				world.on[call] = function()
					world.manager[method] = function(...) return original(...) end
					if call == "page" then return true end
					return world.epoch
				end
				h.assert_eq(world.ask(), false, method .. " replaced during its own call")
				h.assert_eq(#world.scripts, 0, method)
			end)
		end
	end)
end)
