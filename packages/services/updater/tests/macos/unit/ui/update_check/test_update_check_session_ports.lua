--- tests/unit/updater/ui/update_check/test_update_check_session_ports.lua

--- ==============================================================================
--- MODULE: Update Check Window Session Ports (macOS)
--- DESCRIPTION:
--- What the window hands its session: the exact-window push, the check, the
--- channel change, the install of the offered release, the links, the logs and
--- the failure report.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.updater.ui.update_check.update_check_fixture")

local with_host, logged = Fixture.with_host, Fixture.logged

--- Opens the window and returns its session ports.
local function opened(Host, world)
	assert(Host.open(world.ctx))
	return world.sessions[#world.sessions].ports
end

helpers.describe("update-check window: pushes", function()
	helpers.it("evaluates the message in the current window only", function()
		with_host(function(Host, world, lines)
			local ports = opened(Host, world)
			helpers.assert_eq(ports.push({ phase = "checking" }), true)
			helpers.assert_eq(world.views[1].scripts[1].code,
				'if(window.receiveUpdateCheck)window.receiveUpdateCheck({"phase":"checking"})')
			helpers.assert_eq(Host._push_to(nil, {}), false)
			helpers.assert_eq(Host._push_to({}, {}), false)
			Host._set_window(nil, nil)
			helpers.assert_eq(Host._push_to(nil, {}), false)
			logged(lines, "error", {})
		end)
	end)

	helpers.it("refuses a message that cannot be encoded", function()
		with_host(function(Host, world, lines)
			local ports = opened(Host, world)
			helpers.assert_eq(ports.push({ bad = print }), false)
			helpers.assert_eq(#world.views[1].scripts, 0)
			logged(lines, "error", { "An update-check message could not be encoded." })
		end)
	end)

	for _, case in ipairs({
		{ label = "submission refused", evaluate = function() return nil end },
		{ label = "submission raised", evaluate = function() error("native") end },
		{ label = "execution failed", evaluate = function(self, done)
			done(nil, { code = 4 })
			return self
		end },
	}) do
		helpers.it("answers false and names the failure: " .. case.label, function()
			with_host(function(Host, world, lines)
				local ports = opened(Host, world)
				world.evaluate = case.evaluate
				helpers.assert_eq(ports.push({}), false)
				logged(lines, "error", { "Update-check JavaScript " .. case.label .. "." })
			end)
		end)
	end

	helpers.it("reports a late script failure once, and nothing after completion", function()
		with_host(function(Host, world, lines)
			local ports = opened(Host, world)
			ports.push({})
			ports.push({})
			local first, second = world.views[1].scripts[1].done, world.views[1].scripts[2].done
			first(nil, { code = 0 })
			first(nil, { code = 4 })
			logged(lines, "error", {})
			second(nil, { code = 4 })
			second(nil, { code = 4 })
			logged(lines, "error", { "Update-check JavaScript execution failed." })
		end)
	end)

	helpers.it("ignores a refused completion of a refused submission", function()
		with_host(function(Host, world, lines)
			local ports = opened(Host, world)
			world.evaluate = function() return nil end
			ports.push({})
			world.views[1].scripts[1].done(nil, { code = 4 })
			logged(lines, "error", { "Update-check JavaScript submission refused." })
		end)
	end)
end)

helpers.describe("update-check window: pushes to a failing or closed window", function()
	helpers.it("names one failure for a submission that failed twice", function()
		with_host(function(Host, world, lines)
			local ports = opened(Host, world)
			world.evaluate = function(_, done)
				done(nil, { code = 4 })
				return nil
			end
			helpers.assert_eq(ports.push({}), false)
			logged(lines, "error", { "Update-check JavaScript execution failed." })
		end)
	end)

	helpers.it("submits nothing for a window closed while the message was encoded", function()
		with_host(function(Host, world)
			local ports = opened(Host, world)
			local message = setmetatable({}, { __pairs = function()
				Host._set_window(nil, nil)
				return next, { phase = "checking" }, nil
			end })
			helpers.assert_eq(ports.push(message), false)
			helpers.assert_eq(#world.views[1].scripts, 0)
		end)
	end)

	helpers.it("says nothing for a window closed during the push", function()
		with_host(function(Host, world, lines)
			local ports = opened(Host, world)
			world.evaluate = function()
				Host._set_window(nil, nil)
				return nil
			end
			helpers.assert_eq(ports.push({}), false)
			logged(lines, "error", {})
			world.evaluate = function(self) return self end
			Host._set_window(world.views[1], nil)
			world.evaluate = function(self)
				Host._set_window(nil, nil)
				return self
			end
			helpers.assert_eq(ports.push({}), false, "a window closed meanwhile was not updated")
		end)
	end)
end)

helpers.describe("update-check window: the session's actions", function()
	helpers.it("checks through the menu's owner and refreshes the menu on the answer", function()
		with_host(function(Host, world)
			local ports = opened(Host, world)
			local answers = {}
			helpers.assert_eq(ports.check("main", function(result) answers[#answers + 1] = result end), "dispatched")
			helpers.assert_eq(world.checked, "main")
			helpers.assert_eq(world.changes, 0)
			world.answer("result")
			helpers.assert_eq(answers, { "result" })
			helpers.assert_eq(world.changes, 1)
		end)
	end)

	for label, checks in pairs({ absent = false, text = "owner", without_check = {} }) do
		helpers.it("cannot check without an automatic-check owner (" .. label .. ")", function()
			with_host(function(Host, world, lines)
				world.ctx.checks = checks or nil
				helpers.assert_eq(opened(Host, world).check("main", print), false)
				logged(lines, "error", { "No automatic-check owner: the update check cannot run." })
			end)
		end)
	end

	helpers.it("logs a raising menu refresh and needs none", function()
		with_host(function(Host, world, lines)
			world.ctx.on_change = function() error("menu gone", 0) end
			helpers.assert_eq(opened(Host, world).set_channel("main"), true)
			logged(lines, "error", { "The menu refresh after an update check raised: menu gone." })
		end)
		with_host(function(Host, world, lines)
			world.ctx.on_change = nil
			helpers.assert_eq(opened(Host, world).set_channel("main"), true)
			logged(lines, "error", {})
		end)
	end)

	helpers.it("builds a session bound to the given window and owners", function()
		with_host(function(Host, world)
			local session = Host._session_for(Fixture.window(world), world.ctx)
			helpers.assert_eq(session.ports.channel(), "dev")
			helpers.assert_eq(session.ports.push({}), false, "the window is not the open one")
		end)
	end)

	helpers.it("changes the channel and refreshes the menu only once committed", function()
		with_host(function(Host, world, lines)
			local ports = opened(Host, world)
			helpers.assert_eq(ports.channel(), "dev")
			helpers.assert_eq(ports.set_channel("main"), true)
			helpers.assert_eq({ world.channel_set, world.changes }, { "main", 1 })
			world.set_answer = false
			helpers.assert_eq(ports.set_channel("dev"), false)
			helpers.assert_eq(world.changes, 1)
			logged(lines, "error", {})
		end)
	end)
end)

helpers.describe("update-check window: the session's links and reports", function()
	helpers.it("installs the offered release and names the running version and repository", function()
		with_host(function(Host, world)
			local ports = opened(Host, world)
			helpers.assert_eq(ports.install({ channel = "main", latest = "v2.0.0" }), true)
			helpers.assert_eq(world.installs, { { "main", "v2.0.0" } })
			helpers.assert_eq(ports.current(), "1.0.0")
			helpers.assert_eq(ports.repository(), { owner = "acme", repo = "tool" })
		end)
	end)

	helpers.it("opens the changelog, approved links and today's log, answering true only on success", function()
		with_host(function(Host, world)
			local ports = opened(Host, world)
			local asked
			package.loaded["updater.ui.changelog"] = { open = function(options)
				asked = options
				return world.url_answer
			end }
			helpers.assert_eq(ports.open_changelog("dev"), true)
			helpers.assert_eq(asked.channel, "dev")
			helpers.assert_true(asked.channel_owner == world.ctx.channel_owner)
			helpers.assert_eq(ports.open_url("https://example.test"), true)
			helpers.assert_eq(world.urls, { "https://example.test" })
			world.url_answer = "yes"
			helpers.assert_eq(ports.open_changelog("dev"), false)
			helpers.assert_eq(ports.open_url("https://example.test"), false)
			local opened_target
			local shell_runner = package.loaded["core.process.adapters.shell_runner"]
			package.loaded["core.process.adapters.shell_runner"] = { open = function(target)
				opened_target = target
				return true, "extra"
			end }
			package.loaded["diagnostics.ui.log_openers"] = { open_today_log = function(open) return open("today") end }
			helpers.assert_eq(ports.open_log(), true)
			helpers.assert_eq(opened_target, "today")
			package.loaded["core.process.adapters.shell_runner"] = shell_runner
		end)
	end)

	helpers.it("reports a failed check with its channel and cause, only while current", function()
		with_host(function(Host, world)
			local ports = opened(Host, world)
			local reports = {}
			package.loaded["diagnostics.ui.error_dialog"] = { report = function(report, done, current)
				reports[#reports + 1] = { report, done, current }
				return "shown"
			end }
			local done, current = function() end, function() return true end
			helpers.assert_eq(ports.report({ channel = "dev", detail = "HTTP 500" }, done, current), "shown")
			local report = reports[1][1]
			helpers.assert_eq({ report.kind, report.module, report.message },
				{ "error", "updater", "Update check failed on channel dev: HTTP 500" })
			helpers.assert_true(report.time:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d$") ~= nil, report.time)
			helpers.assert_true(reports[1][2] == done and reports[1][3] == current)
			helpers.assert_nil(ports.report({}, done, function() return false end))
			helpers.assert_eq(#reports, 1)
		end)
	end)

	helpers.it("writes the session's lines under the window's tag and gives its log path", function()
		with_host(function(Host, world, lines)
			local ports = opened(Host, world)
			ports.log("warn", "Session %s.", "stale")
			logged(lines, "warn", { "Session stale." })
			helpers.assert_eq(lines[#lines].tag, "update_check")
			helpers.assert_true(ports.log_path == require("core.logger.engine.logger").today_log_path)
		end)
	end)
end)
