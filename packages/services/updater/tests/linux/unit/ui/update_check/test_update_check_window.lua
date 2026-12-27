--- tests/unit/updater/ui/update_check/test_update_check_window.lua

--- ==============================================================================
--- MODULE: Update Check Window Opening and Action Tests
--- DESCRIPTION:
--- Opening the window, checking again, closing it, and what each page action
--- asks of the updater, the menu and the desktop.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.update_check.update_check_world")

local function opened(body, setup)
	World.with(function(world)
		if setup then setup(world) end
		helpers.assert_eq(world.bridge.open(world.ctx), true)
		body(world)
	end)
end

local function answered(body, answer, setup)
	opened(function(world)
		world.answer(answer or World.available())
		body(world)
	end, setup)
end

local function act(world, action, extra)
	local body = { action = action }
	for key, value in pairs(extra or {}) do body[key] = value end
	helpers.assert_nil(world.bridge.on_message(body))
end

local function acknowledged(world, action, ok)
	local message = world.message()
	helpers.assert_eq(message.type, "action")
	helpers.assert_eq(message.action, action)
	helpers.assert_eq(message.ok, ok)
end

helpers.describe("update-check window opening", function()
	helpers.it("needs the menu's updater", function()
		World.with(function(world)
			helpers.assert_eq(world.bridge.bridge_name, "update_check_bridge")
			for _, ctx in ipairs({ {}, { updater = "up" } }) do
				helpers.assert_eq(world.bridge.open(ctx), false)
			end
			helpers.assert_eq(world.bridge.open(nil), false)
			helpers.assert_eq(world.bridge.open("ctx"), false)
			helpers.assert_true(world.logged("error", "The update-check window needs the updater.") ~= nil)
			helpers.assert_eq(#world.shown, 0)
		end)
	end)

	helpers.it("shows the window, then checks the subscribed channel", function()
		opened(function(world)
			helpers.assert_eq(world.shown[1], "update_check")
			helpers.assert_eq(world.checks[1].channel, "dev")
			helpers.assert_eq(world.pushed[1].app, "update_check")
			helpers.assert_eq(world.message().state, "checking")
			helpers.assert_eq(world.message().current, "1.0.0")
			helpers.assert_eq(#world.menu, 1, "the menu grays its row")
			helpers.assert_true(world.logged("start", "Opening the update-check window…") ~= nil)
			helpers.assert_true(world.logged("success", "Update-check window opened.") ~= nil)
			world.answer(World.available())
			helpers.assert_eq(world.message().state, "available")
			helpers.assert_eq(#world.menu, 2)
			helpers.assert_true(world.logged("info", "Update check window: available (channel dev).") ~= nil)
		end)
	end)

	helpers.it("redraws no menu for a check the updater refused", function()
		opened(function(world)
			helpers.assert_eq(#world.menu, 0)
			helpers.assert_eq(world.message().state, "error")
		end, function(world) world.on_check = function() return false end end)
	end)

	helpers.it("works without menu hooks and logs one that raises", function()
		answered(function(world)
			helpers.assert_eq(world.message().state, "available")
		end, nil, function(world) world.ctx.on_menu_changed = nil end)
		answered(function(world)
			local found
			for _, line in ipairs(world.logs) do
				if line.level == "error" and line.text:find("The menu hook 'on_menu_changed' raised: ", 1, true)
					and line.text:find("redraw", 1, true) then found = true end
			end
			helpers.assert_true(found)
			helpers.assert_eq(world.message().state, "available")
		end, nil, function(world) world.ctx.on_menu_changed = function() error("redraw") end end)
	end)

	helpers.it("logs a message that cannot be written for the page", function()
		opened(function(world)
			local answer = World.available()
			answer.withheld = { run = function() end }
			local sent = #world.pushed
			world.answer(answer)
			helpers.assert_eq(#world.pushed, sent)
			local found
			for _, line in ipairs(world.logs) do
				if line.text:find("An update-check message could not be encoded: ", 1, true) then found = line.level end
			end
			helpers.assert_eq(found, "error")
		end)
	end)
end)

helpers.describe("update-check window opening, part 2", function()
	helpers.it("shows the waiting window again instead of checking twice", function()
		opened(function(world)
			local other = {}
			for key, value in pairs(world.ctx) do other[key] = value end
			local redrawn = 0
			other.on_menu_changed = function() redrawn = redrawn + 1 end
			helpers.assert_eq(world.bridge.open(other), true)
			helpers.assert_eq(#world.shown, 2)
			helpers.assert_eq(world.shown[2], "update_check")
			helpers.assert_eq(#world.checks, 1)
			helpers.assert_true(world.logged("success",
				"Update-check window shown; its check is still running.") ~= nil)
			world.answer(World.available())
			helpers.assert_eq(redrawn, 1, "the hooks of the last click are used")
			world.on_show = function() return false end
		end)
		opened(function(world)
			world.on_show = function() return false end
			helpers.assert_eq(world.bridge.open(world.ctx), false)
			helpers.assert_true(world.logged("error", "The update-check window could not be shown again.") ~= nil)
			world.answer(World.available())
			helpers.assert_eq(world.message().state, "available", "the session is kept")
		end)
	end)

	helpers.it("starts nothing while the updater is busy elsewhere", function()
		for _, state in ipairs({ "checking", "downloading", "installing" }) do
			World.with(function(world)
				world.state = state
				helpers.assert_eq(world.bridge.open(world.ctx), true)
				helpers.assert_eq(#world.shown + #world.checks, 0)
				helpers.assert_true(world.logged("done",
					"Update-check window not opened: the updater is busy (" .. state .. ").") ~= nil)
			end)
		end
	end)

	helpers.it("checks again over a shown answer and drops the earlier session", function()
		answered(function(world)
			helpers.assert_eq(world.bridge.open(world.ctx), true)
			helpers.assert_eq(#world.checks, 2)
			local sent = #world.pushed
			world.answer(World.available(), 1)
			helpers.assert_eq(#world.pushed, sent, "the replaced session says nothing")
			world.answer(World.available(), 2)
			helpers.assert_eq(#world.pushed, sent + 1)
		end)
	end)

	helpers.it("keeps no session when the window cannot open", function()
		World.with(function(world)
			world.on_show = function() return false end
			helpers.assert_eq(world.bridge.open(world.ctx), false)
			helpers.assert_true(world.logged("error", "The update-check window could not open.") ~= nil)
			helpers.assert_eq(#world.checks, 0)
			world.bridge.on_message("ready")
			helpers.assert_true(world.logged("warn",
				"An update-check message arrived for a window that is gone.") ~= nil)
		end)
	end)

	helpers.it("yields to a window closed while it was opening", function()
		World.with(function(world)
			world.on_show = function() world.bridge.on_window_closed(); return true end
			helpers.assert_eq(world.bridge.open(world.ctx), false)
			helpers.assert_eq(#world.checks, 0)
			helpers.assert_nil(world.logged("success", "Update-check window opened."))
		end)
		World.with(function(world)
			world.on_check = function() world.bridge.on_window_closed(); return true end
			helpers.assert_eq(world.bridge.open(world.ctx), false)
			helpers.assert_nil(world.logged("success", "Update-check window opened."))
		end)
	end)
end)

helpers.describe("update-check window opening, part 3", function()
	helpers.it("a window closed by its box says nothing more", function()
		opened(function(world)
			world.bridge.on_window_closed()
			local sent = #world.pushed
			world.answer(World.available())
			helpers.assert_eq(#world.pushed, sent)
			helpers.assert_nil(world.bridge.on_message("ready"))
			world.bridge.on_window_closed()
		end)
	end)

	helpers.it("a new check withdraws the download offer in progress", function()
		World.with(function(world)
			world.offer()
			local window = world.window
			world.state = "idle"
			world.bridge.open(world.ctx)
			helpers.assert_eq(window.is_current(), false)
		end)
	end)
end)

helpers.describe("update-check window actions", function()
	helpers.it("closes and retires, and keeps a window that will not close", function()
		answered(function(world)
			world.on_hide = function() return false end
			act(world, "close")
			helpers.assert_eq(world.hidden[1], "update_check")
			helpers.assert_true(world.logged("warn",
				"The update-check window could not close; its session is retained.") ~= nil)
			world.on_hide = nil
			act(world, "close")
			helpers.assert_eq(#world.hidden, 2)
			world.bridge.on_message("ready")
			helpers.assert_true(world.logged("warn",
				"An update-check message arrived for a window that is gone.") ~= nil)
		end)
	end)

	helpers.it("downloads the offered release, redraws the menu and closes", function()
		answered(function(world)
			local redrawn = #world.menu
			act(world, "update")
			helpers.assert_eq(#world.downloads, 1)
			helpers.assert_eq(#world.menu, redrawn + 1)
			helpers.assert_eq(#world.hidden, 1)
		end)
	end)

	helpers.it("refuses to install an offer the updater replaced", function()
		for _, release in ipairs({ false, { tag = "v2.0.1" } }) do
			answered(function(world)
				world.release = release or nil
				local redrawn = #world.menu
				act(world, "update")
				helpers.assert_true(world.logged("error",
					"Refused to install v2.0.0: the updater no longer offers it.") ~= nil)
				helpers.assert_eq(#world.downloads + #world.hidden, 0)
				helpers.assert_eq(#world.menu, redrawn)
				acknowledged(world, "update", false)
			end)
		end
	end)

	helpers.it("switches the channel, redraws the menu, tells the Versions page and checks", function()
		answered(function(world)
			local redrawn = #world.menu
			act(world, "switch_channel", { channel = "main" })
			helpers.assert_eq(world.sets[1], "main")
			helpers.assert_eq(world.channel_pushes[1], "main")
			helpers.assert_eq(world.checks[2].channel, "main")
			helpers.assert_eq(#world.menu, redrawn + 2)
		end)
		answered(function(world)
			world.on_set = function() return "yes" end
			local redrawn = #world.menu
			act(world, "switch_channel", { channel = "main" })
			helpers.assert_eq(#world.channel_pushes, 0)
			helpers.assert_eq(#world.menu, redrawn)
			helpers.assert_eq(#world.checks, 1)
			acknowledged(world, "switch_channel", false)
		end)
	end)
end)

helpers.describe("update-check window actions, part 2", function()
	helpers.it("switches even when the Versions page module fails to load", function()
		answered(function(world)
			local name = "updater.ui.changelog.bridge"
			local preload = package.preload[name]
			package.loaded[name] = nil
			package.preload[name] = function() error("broken page") end
			local ok, err = pcall(act, world, "switch_channel", { channel = "main" })
			package.preload[name] = preload
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(#world.checks, 2)
			local found
			for _, line in ipairs(world.logs) do
				if line.text:find("The Versions page bridge is unavailable: ", 1, true)
					and line.text:find("broken page", 1, true) then found = line.level end
			end
			helpers.assert_eq(found, "error")
		end)
	end)

	helpers.it("opens the Versions window", function()
		for answer, ok in pairs({ [true] = true, yes = false }) do
			answered(function(world)
				world.on_show = function() return answer end
				act(world, "whats_new")
				helpers.assert_eq(world.shown[#world.shown], "changelog")
				acknowledged(world, "whats_new", ok)
			end)
		end
	end)

	helpers.it("reports a failed check with its channel, reason and time", function()
		answered(function(world)
			act(world, "report")
			local record = world.reports[1].record
			helpers.assert_eq(record.kind, "error")
			helpers.assert_eq(record.module, "updater")
			helpers.assert_eq(record.message, "Update check failed on channel dev: refused")
			helpers.assert_true(record.time:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d$") ~= nil, record.time)
			helpers.assert_eq(world.reports[1].current(), true)
			acknowledged(world, "report", true)
		end, { state = "error", channel = "dev", current = "1.0.0", detail = "refused",
			reason_key = "update_check.reason_unexpected", others = {} })
	end)

	helpers.it("opens a release-note link on this repository with xdg-open", function()
		local answer = World.available()
		answer.release = "notes"
		answered(function(world)
			local url = "https://github.com/owner/repo/pull/1"
			act(world, "open_url", { url = url })
			helpers.assert_eq(world.commands[1], "/bin/xdg-open '" .. url .. "' >/dev/null 2>&1 &")
			acknowledged(world, "open_url", true)
			world.run_answer = 1
			act(world, "open_url", { url = url })
			acknowledged(world, "open_url", false)
			world.xdg = false
			act(world, "open_url", { url = url })
			helpers.assert_true(world.logged("error",
				"xdg-open is unavailable: the release link cannot be opened.") ~= nil)
			helpers.assert_eq(#world.commands, 2)
			acknowledged(world, "open_url", false)
		end, answer)
	end)
end)

helpers.describe("update-check window actions, part 3", function()
	helpers.it("opens today's log through the menu and names its path", function()
		local failure = { state = "error", channel = "dev", current = "1.0.0",
			reason_key = "update_check.reason_unexpected", others = {} }
		answered(function(world)
			helpers.assert_eq(world.message().log_path, "/tmp/today.log")
			act(world, "open_log")
			acknowledged(world, "open_log", true)
			world.ctx.on_open_today_log = function() return 1 end
			act(world, "open_log")
			acknowledged(world, "open_log", false)
			world.ctx.on_open_today_log = nil
			act(world, "open_log")
			helpers.assert_true(world.logged("error", "The menu gave no opener for today's log.") ~= nil)
			acknowledged(world, "open_log", false)
		end, failure)
	end)
end)
