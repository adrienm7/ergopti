--- tests/unit/menu/ui/controller/test_menu_init_mut_reload_quit.lua

--- ==============================================================================
--- MODULE: Menu Controller Reload and Quit Tests
--- DESCRIPTION:
--- The reload and quit actions of the menu controller, over recording doubles
--- of every module it wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")





-- =========================
-- =========================
-- ======= 1/ Reload =======
-- =========================
-- =========================

helpers.describe("menu controller reload", function()
	helpers.it("announces, then requests the reload under the global fence", function()
		World.with_actions(function(w, actions)
			helpers.assert_eq(actions.reload(), true)
			helpers.assert_eq(w.order("exclusive", "notify", "request_reload"),
				{ "exclusive", "notify", "request_reload" })
			helpers.assert_eq(w.last("exclusive")[1], "Reload")
			helpers.assert_eq(w.arguments("notify"), { "t:menu.reloading", nil, "info" })
			helpers.assert_eq(w.arguments("request_reload"), { "menu" })
			helpers.assert_eq(w.lines("warn"), {})
		end)
	end)

	helpers.it("names the file change when the watcher asks", function()
		World.run(function(w)
			w.start()
			local on_reload = w.last("start_config_watcher")[2]
			w.clear()
			helpers.assert_eq(on_reload(), true)
			helpers.assert_eq(w.last("exclusive")[1], "Watcher reload")
			helpers.assert_eq(w.arguments("notify"), { "t:menu.reloading_files", nil, "info" })
			helpers.assert_eq(w.arguments("request_reload"), { "watcher" })
		end)
	end)

	helpers.it("reloads when its notice fails", function()
		World.with_actions(function(w, actions)
			w.on["notify"] = function() error("no banner", 0) end
			helpers.assert_eq(actions.reload(), true)
			helpers.assert_eq(w.lines("warn"), { "Reload notification failed: no banner." })
		end)
	end)

	helpers.it("tells a refused reload, and a notice that fails too", function()
		World.with_actions(function(w, actions)
			w.on["request_reload"] = "odd"
			helpers.assert_eq(actions.reload(), false)
			helpers.assert_eq(w.arguments("notify"),
				{ "t:init.reload_refused_title", "t:init.reload_refused_body", "error" })
			helpers.assert_eq(w.lines("error"), {})
			w.on["exclusive"] = false
			w.on["notify"] = function() error("no banner", 0) end
			helpers.assert_eq(actions.reload(), false)
			helpers.assert_eq(w.lines("warn"), { "Reload refusal notification failed: no banner." })
		end)
	end)

	helpers.it("reports a request that raised, with its traceback", function()
		World.with_actions(function(w, actions)
			w.on["request_reload"] = function() error("no coordinator", 0) end
			helpers.assert_eq(actions.reload(), false)
			local prefix = "Reload request from 'menu' raised: no coordinator\nstack traceback:"
			helpers.assert_eq(w.lines("error")[1]:sub(1, #prefix), prefix)
			w.on["request_reload"] = function() error(true) end
			helpers.assert_eq(actions.reload(), false, "a raised true is no acceptance")
			helpers.assert_eq(w.lines("error")[2], "Reload request from 'menu' raised: true.")
		end)
	end)
end)





-- =======================
-- =======================
-- ======= 2/ Quit =======
-- =======================
-- =======================

--- Hands the confirmed quit over.
local function quitting(body)
	World.with_actions(function(w, actions)
		actions.quit()
		local quit = w.options("quit_confirmation.run").quit
		w.clear()
		body(w, quit)
	end)
end

helpers.describe("menu controller quit", function()
	helpers.it("asks through the confirmation owner, answered by the quit label", function()
		World.with_actions(function(w, actions)
			w.on["quit_confirmation.run"] = "started"
			helpers.assert_eq(actions.quit(), "started")
			local ports = w.options("quit_confirmation.run")
			helpers.assert_eq(ports.get("x"), "t:x")
			w.on["block_alert"] = "Quit now"
			helpers.assert_eq(ports.ask("Title", "Text", "Quit now", "Cancel"), true)
			helpers.assert_eq(w.arguments("block_alert"), { "Title", "Text", "Quit now", "Cancel" })
			w.on["block_alert"] = "Cancel"
			helpers.assert_eq(ports.ask("Title", "Text", "Quit now", "Cancel"), false)
		end)
	end)

	helpers.it("requests the exit under the global fence", function()
		quitting(function(w, quit)
			helpers.assert_eq(quit(), true)
			helpers.assert_eq(w.last("exclusive")[1], "Quit")
			helpers.assert_eq(w.arguments("request_user_exit"), { "menu_quit" })
			helpers.assert_eq(w.count("notify"), 0)
		end)
	end)

	helpers.it("upgrades a reload in flight without the fence", function()
		quitting(function(w, quit)
			w.on["Termination.pending_kind"] = "reload"
			helpers.assert_eq(quit(), true)
			helpers.assert_eq(w.count("exclusive"), 0)
			helpers.assert_eq(w.count("request_user_exit"), 1)
		end)
	end)

	helpers.it("tells an exit that is refused or raises", function()
		for _, answer in ipairs({ "odd", function() error("no coordinator", 0) end, function() error(true) end }) do
			quitting(function(w, quit)
				w.on["request_user_exit"] = answer
				helpers.assert_eq(quit(), false)
				helpers.assert_eq(w.arguments("notify"), { "t:notify.quit_refused", nil, "error" })
				helpers.assert_eq(w.lines("warn"), { "Quit was refused; the user is notified." })
			end)
		end
	end)

	helpers.it("refuses while an exit is under way or without a fence", function()
		quitting(function(w, quit)
			w.on["Termination.pending_kind"] = "exit"
			helpers.assert_eq(quit(), false)
			helpers.assert_eq(w.count("request_user_exit"), 0)
			helpers.assert_eq(w.arguments("notify"), { "t:notify.quit_refused", nil, "error" })
		end)
		for _, name in ipairs({ "run_exclusive", "is_exclusive_blocked" }) do
			quitting(function(w, quit)
				local is_blocked = w.owner.is_exclusive_blocked
				w.owner[name] = nil
				-- The writer fact is read from the same owner as its presence.
				if name == "is_exclusive_blocked" then
					w.owner.is_exclusive_blocked = setmetatable({}, { __call = is_blocked })
				end
				helpers.assert_eq(quit(), false)
				helpers.assert_eq(w.count("request_user_exit"), 0)
				helpers.assert_eq(w.count("notify"), 1)
				helpers.assert_eq(w.lines("error"), {}, "the exit is refused before it reaches the fence")
			end)
		end
	end)
end)

helpers.describe("menu controller waiting quit", function()
	for name, port in pairs({ ["writer"] = "owner.is_exclusive_blocked", ["publication"] = "publication_pending" }) do
		helpers.it("waits for a running " .. name .. ", then quits", function()
			quitting(function(w, quit)
				w.on[port] = "odd"
				helpers.assert_eq(quit(), true)
				helpers.assert_eq(w.count("request_user_exit"), 1, "only true is a running " .. name)

				w.clear()
				w.on[port] = true
				helpers.assert_eq(quit(), true, "a waiting quit has started")
				helpers.assert_eq(w.count("request_user_exit"), 0)
				helpers.assert_eq(w.last("after")[1], 0.25)
				helpers.assert_eq(#w.lines("warn"), 1)
				w.on[port] = nil
				w.last("after")[2]()
				helpers.assert_eq(w.count("request_user_exit"), 1)
			end)
		end)
	end

	helpers.it("gives up after the user-quit deadline, or when it cannot wait", function()
		quitting(function(w, quit)
			w.on["owner.is_exclusive_blocked"] = true
			w.absolute = 0
			quit()
			w.absolute = 1999999999
			w.last("after")[2]()
			helpers.assert_eq(w.count("after"), 2)
			helpers.assert_eq(w.count("notify"), 0)
			w.absolute = 2000000000
			w.last("after")[2]()
			helpers.assert_eq(w.count("after"), 2)
			helpers.assert_eq(w.count("notify"), 1)

			w.clear()
			w.on["after"] = function() return {}, "odd" end
			helpers.assert_eq(quit(), false)
			helpers.assert_eq(w.count("notify"), 1)
		end)
	end)
end)
