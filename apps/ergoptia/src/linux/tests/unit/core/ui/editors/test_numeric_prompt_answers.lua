--- tests/unit/core/ui/editors/test_numeric_prompt_answers.lua

--- ==============================================================================
--- MODULE: Numeric Prompt Answers
--- DESCRIPTION:
--- Which ready, save and cancel messages reach the request of the page being
--- shown, and what survives a page lost or replaced while a native call runs.
--- Over a scripted page manager: no window opens.
--- ==============================================================================

local h = require("tests.helpers")
local Prompt = h.load_module("core.ui.ui.numeric_prompt")
local Json = require("core.text.engine.json")
local Pages = require("tests.support.core.numeric_prompt_pages")


--- Runs one case over a fresh page manager.
local function with_world(body) Pages.with_world(Prompt, body) end

h.describe("numeric prompt: answering", function()
	h.it("is pending only while its page lives", function()
		local changes = {
			other_epoch = function(world) world.epoch = 6 end,
			no_epoch = function(world) world.on.epoch = function() return nil end end,
			epoch_raises = function(world) world.on.epoch = function() error("gone") end end,
			forgotten_while_asked = function(world)
				world.on.epoch = function()
					world.on.epoch = nil
					Prompt._reset()
					return world.epoch
				end
			end,
		}
		for name, change in pairs(changes) do
			with_world(function(world)
				h.assert_eq(Prompt.is_pending(), false, name)
				world.ask()
				h.assert_eq(Prompt.is_pending(), true, name)
				change(world)
				h.assert_eq(Prompt.is_pending(), false, name)
			end)
		end
		with_world(function(world)
			local inside
			world.on.show = function()
				inside = Prompt.is_pending()
				return true
			end
			world.ask()
			h.assert_eq(inside, false, "not before its window exists")
		end)
	end)

	h.it("hands a ready page its request, and nothing to a dead one", function()
		with_world(function(world)
			h.assert_nil(Prompt.on_message("ready"))
			h.assert_eq(world.logs.warn, 1)
			world.ask()
			local reply = Prompt.on_message({ action = "ready" })
			h.assert_eq(reply.pushed, true)
			h.assert_eq(reply.request.title, "Title")
			h.assert_eq(#world.scripts, 2)
			world.on.eval = function() return false end
			h.assert_eq(Prompt.on_message("ready").pushed, false)
			world.on.eval = function()
				world.live = false
				return true
			end
			h.assert_nil(Prompt.on_message("ready"), "the page died during the push")
			local scripts = #world.scripts
			h.assert_nil(Prompt.on_message("ready"))
			h.assert_eq(#world.scripts, scripts)
		end)
	end)

	h.it("saves the typed number once and closes", function()
		with_world(function(world)
			world.ask()
			h.assert_eq(world.save("200"), { saved = true, closed = true })
			h.assert_eq(world.saved, { 200 })
			h.assert_eq(Prompt.is_pending(), false)
		end)
	end)

	h.it("saves the named default for a blank answer", function()
		with_world(function(world)
			world.ask({ default = 120 })
			world.save("  ")
			h.assert_eq(world.saved, { 120 })
		end)
	end)
end)

h.describe("numeric prompt: answering (2)", function()
	h.it("shows why a text is refused and keeps the request", function()
		with_world(function(world)
			world.ask()
			local reply = world.save("79")
			h.assert_eq({ reply.saved, reply.refused, reply.shown }, { false, "below_minimum", true })
			local shown = world.scripts[#world.scripts]:match(
				"^if%(window%.show_refusal%) window%.show_refusal%((.*)%)$")
			h.assert_contains(Json.decode(shown), "80")
			h.assert_eq(world.saved, {})
			h.assert_eq(Prompt.is_pending(), true)
		end)
	end)

	h.it("says when the refusal did not reach the page", function()
		local failures = {
			refused = function(world) world.on.eval = function() return false end end,
			unclear = function(world) world.on.eval = function() return "ok" end end,
			raises = function(world) world.on.eval = function() error("gone") end end,
			dies_during = function(world)
				world.on.eval = function()
					world.live = false
					return true
				end
			end,
			dead_before = function(world) world.on.page = Pages.dies_after(1) end,
		}
		for name, fail in pairs(failures) do
			with_world(function(world)
				world.ask()
				local epoch, scripts = world.epoch_of(), #world.scripts
				fail(world)
				h.assert_eq(world.save("x", epoch).shown, false, name)
				h.assert_eq(#world.scripts - scripts, name == "dead_before" and 0 or 1, name)
			end)
		end
	end)

	h.it("ignores a save that is not for the page being shown", function()
		with_world(function(world)
			h.assert_eq(Prompt.on_message({ action = "save", text = "200" }), { saved = false, stale = true })
			world.ask()
			local epoch = world.epoch_of()
			h.assert_eq(world.save("200", epoch + 1), { saved = false, stale = true })
			h.assert_eq(world.logs.warn, 2)
			world.live = false
			h.assert_eq(world.save("200", epoch), { saved = false, stale = true })
			world.live, world.epoch = true, 6
			h.assert_eq(world.save("200", epoch), { saved = false, stale = true })
			h.assert_eq(world.saved, {})
		end)
	end)
end)

h.describe("numeric prompt: answering (3)", function()
	h.it("retries after a setter that failed, and takes one save at a time", function()
		for name, fail in pairs({ refuses = function() return false end, raises = function() error("disk") end }) do
			with_world(function(world)
				local attempts, nested, cancelled = 0, nil, nil
				world.ask({ on_save = function(_, page_current)
					attempts = attempts + 1
					h.assert_eq(page_current(), true)
					if attempts == 1 then
						nested = world.save("300")
						cancelled = world.cancel()
						return fail()
					end
				end })
				h.assert_eq(world.save("200"), { saved = false }, name)
				h.assert_eq(nested, { saved = false, busy = true }, name)
				h.assert_eq(cancelled, { closed = false, stale = true }, name)
				h.assert_eq(world.logs.error, 1, name)
				h.assert_eq(Prompt.is_pending(), true, name)
				h.assert_eq(world.save("200"), { saved = true, closed = true }, name)
				h.assert_eq(attempts, 2, name)
			end)
		end
	end)

	h.it("answers stale when the page is lost while saving", function()
		with_world(function(world)
			local seen
			world.ask({ on_save = function(_, page_current)
				world.live = false
				seen = page_current()
			end })
			h.assert_eq(world.save("200"), { saved = false, closed = false, stale = true })
			h.assert_eq(seen, false)
			h.assert_eq(#world.hides, 0)
		end)
		with_world(function(world)
			world.ask({ on_save = function() return false end })
			world.on.error = function() world.live = false end
			h.assert_eq(world.save("200"), { saved = false, stale = true })
		end)
	end)

	h.it("closes later a saved window that would not close, without saving again", function()
		with_world(function(world)
			world.ask()
			local epoch = world.epoch_of()
			world.on.hide = function() return false end
			h.assert_eq(world.save("200", epoch), { saved = true, closed = false })
			h.assert_eq(world.save("300", epoch), { saved = true, closed = false })
			h.assert_eq(Prompt.is_pending(), true)
			world.on.hide = nil
			h.assert_eq(world.save("300", epoch), { saved = true, closed = true })
			h.assert_eq(world.saved, { 200 })
			h.assert_eq(Prompt.is_pending(), false)
		end)
	end)
end)

h.describe("numeric prompt: answering (4)", function()
	h.it("answers stale when a new request arrives while closing", function()
		for _, completed in ipairs({ false, true }) do
			with_world(function(world)
				world.ask()
				local epoch = world.epoch_of()
				if completed then
					world.on.hide = function() return false end
					world.save("200", epoch)
				end
				world.on.hide = function()
					world.on.hide = nil
					world.ask({ title = "next" })
					return true
				end
				h.assert_eq(world.save("200", epoch), { saved = false, closed = false, stale = true })
				h.assert_eq(world.ready_title(), "next")
			end)
		end
	end)

	h.it("cancels only the request the page was sent", function()
		with_world(function(world)
			h.assert_eq(Prompt.on_message("cancel"), { closed = false, stale = true })
			world.ask()
			local epoch = world.epoch_of()
			h.assert_eq(world.cancel(epoch - 1), { closed = false, stale = true })
			h.assert_eq(Prompt.on_message("cancel"), { closed = false, stale = true })
			world.on.hide = function() return false end
			h.assert_eq(world.cancel(epoch), { closed = false })
			h.assert_eq(Prompt.is_pending(), true)
			world.on.hide = nil
			h.assert_eq(world.cancel(epoch), { closed = true })
			h.assert_eq(world.logs.debug, 1, "a cancelled prompt leaves a trace")
			h.assert_eq(Prompt.is_pending(), false)
			h.assert_eq(world.saved, {})
		end)
	end)

	h.it("cancels over a page that is no longer ready, and never a newer request", function()
		with_world(function(world)
			world.ask()
			world.live = false
			h.assert_eq(world.cancel(), { closed = true })
		end)
		with_world(function(world)
			world.ask()
			world.on.hide = function()
				world.on.hide = nil
				world.ask({ title = "next" })
				return true
			end
			h.assert_eq(world.cancel(), { closed = false, stale = true })
			h.assert_eq(world.ready_title(), "next")
		end)
	end)

	h.it("treats a cancel for a page already gone as stale", function()
		with_world(function(world)
			world.ask()
			local epoch = world.epoch_of()
			world.epoch = 6
			h.assert_eq(world.cancel(epoch), { closed = false, stale = true })
		end)
	end)
end)

h.describe("numeric prompt: answering (5)", function()
	h.it("never reuses a request epoch after a reset", function()
		with_world(function(world)
			world.ask()
			local epoch = world.epoch_of()
			Prompt._reset()
			world.ask()
			h.assert_true(world.epoch_of() > epoch)
		end)
	end)

	h.it("does not consult a page authority the manager replaced", function()
		with_world(function(world)
			local calls, original = 0, world.manager.current_epoch
			world.manager.current_epoch = function(...)
				calls = calls + 1
				return original(...)
			end
			world.ask()
			world.manager.current_epoch = original
			calls = 0
			h.assert_eq(Prompt.is_pending(), false)
			h.assert_eq(calls, 0)
		end)
	end)

	h.it("reports each refused entry", function()
		with_world(function(world)
			world.ask()
			world.save("79")
			h.assert_eq(world.logs.warn, 1)
		end)
	end)

	h.it("answers nothing to a message it does not know", function()
		with_world(function(world)
			world.ask()
			for _, payload in ipairs({ "save", "other", { action = "other" }, {} }) do
				h.assert_nil(Prompt.on_message(payload))
			end
			h.assert_eq(world.logs.warn, 4)
			h.assert_eq(world.saved, {})
		end)
	end)
end)
