--- tests/unit/settings/publication/test_save_notice.lua

--- ==============================================================================
--- MODULE: Unsaved Setting Notice (macOS)
--- DESCRIPTION:
--- A refused save of the menu was put back and only logged: the tick went back
--- by itself. Each refusal is now told, once.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs body with the notice module over a scripted notifier and event loop.
--- @param body function Receives (notice, world).
local function session(body)
	local world = { sent = {}, turns = {}, accepts = true }
	local names = { "core.ui.engine.notifications", "core.timing.engine.deferred_work", "settings.ui.save_notice" }
	local previous = {}
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	package.loaded["core.ui.engine.notifications"] = { notify = function(title, text, level)
		world.sent[#world.sent + 1] = { title = title, text = text, level = level }
		if world.accepts then return true end
		return false, "refused by the system"
	end }
	package.loaded["settings.ui.save_notice"] = nil
	package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, run)
		if world.no_timer then return false end
		helpers.assert_eq(delay, 0)
		world.turns[#world.turns + 1] = run
		return true
	end }
	local ok, err = pcall(function() body(require("settings.ui.save_notice"), world) end)
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

helpers.describe("unsaved setting notice", function()
	helpers.it("tells each refused save, and keeps its results", function()
		session(function(notice, world)
			local answers = { { true, "snapshot" }, { false, "why" }, { nil } }
			local seen = {}
			local save = notice.telling(function(...)
				seen[#seen + 1] = { ... }
				local answer = table.remove(answers, 1)
				return answer[1], answer[2]
			end)
			helpers.assert_eq({ save("a", "b") }, { true, "snapshot" })
			helpers.assert_eq(#world.turns, 0, "a saved change says nothing")
			helpers.assert_eq({ save() }, { false, "why" })
			world.turns[1]()
			local I18n = require("core.i18n.engine.i18n")
			helpers.assert_eq(world.sent, { { title = I18n.get("common.error_title"),
				text = I18n.get("dialog.bulk_toggle.save_failed"), level = "error" } })
			helpers.assert_nil((save()))
			world.turns[2]()
			helpers.assert_eq(#world.sent, 2, "anything but true is a refusal")
			helpers.assert_eq(seen[1], { "a", "b" })
		end)
	end)

	helpers.it("tells one event once, whoever speaks first", function()
		session(function(notice, world)
			local save = notice.telling(function() return false end)
			save()
			local shown = 0
			require("settings.engine.publication.save_failure").present(function(key) return key end, function() shown = shown + 1 end)
			world.turns[1]()
			helpers.assert_eq({ shown, #world.sent }, { 1, 0 }, "the menu reported its own failed action")
			save()
			save()
			world.turns[2]()
			world.turns[3]()
			helpers.assert_eq(#world.sent, 1, "two refusals of one event")
		end)
	end)

	helpers.it("still tells when no timer can be armed, or when the system refuses a notice", function()
		session(function(notice, world)
			local save = notice.telling(function() return false end)
			world.no_timer, world.accepts = true, false
			helpers.assert_eq(save(), false)
			world.accepts = true
			helpers.assert_eq(save(), false)
			helpers.assert_eq(#world.sent, 2)
		end)
	end)

	helpers.it("needs a save function", function()
		session(function(notice) helpers.assert_eq(pcall(notice.telling, nil), false) end)
	end)
end)
