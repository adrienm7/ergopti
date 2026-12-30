--- tests/unit/diagnostics/ui/healthcheck/test_report_behaviour.lua

--- ==============================================================================
--- MODULE: Diagnostics Side Effects Behaviour (macOS)
--- DESCRIPTION:
--- The production side effects of the report module, which the action tests
--- replace: the owned desktop opener with each of its refusals, folder
--- creation, the exclusive report save, the notice, the alert, the redaction
--- identity, and what each public entry asks the collector for.
--- ==============================================================================

local helpers = require("tests.helpers")
local Share = require("diagnostics.engine.healthcheck.share")

local World = require("tests.support.core.diagnostics_healthcheck.report_world")

local MODULE, DOCUMENTS, snapshot, case = World.MODULE, World.DOCUMENTS, World.snapshot, World.case
local reveal, perform, approved_text = World.reveal, World.perform, World.approved_text

helpers.describe("diagnostics desktop opener (macOS)", function()
	case("runs /usr/bin/open and answers from its exit", function(Report, world)
		reveal(Report, world)
		helpers.assert_eq(world.tasks[1].bin, "/usr/bin/open")
		helpers.assert_eq(world.tasks[1].args, { "-R", "/x/report.md" })
		helpers.assert_eq(world.tasks[1].started, 1)
		helpers.assert_eq(world.timers[1].delay, 7)
		world.tasks[1].finish(0)
		helpers.assert_eq(world.outcomes, { { ok = true, code = 0 } })
		reveal(Report, world)
		world.tasks[2].finish(3)
		helpers.assert_eq(world.outcomes[2], { ok = false, code = 3, error = "desktop opener refused" })
		helpers.assert_eq(world.errors, {})
		helpers.assert_eq(world.tasks[1].terminated, 0, "a settled opener is forgotten, never retried")
	end)

	case("forgets a settled opener even without its settlement notice", function(Report, world)
		reveal(Report, world)
		world.tasks[1].observer = nil
		world.tasks[1].finish(0)
		reveal(Report, world)
		helpers.assert_eq(world.tasks[1].terminated, 0)
		helpers.assert_eq(world.timers[1].cancelled, 1)
	end)

	case("ignores the deadline of a cancelled opener", function(Report, world)
		local request = reveal(Report, world)
		request.cancel()
		world.timers[1].callback()
		helpers.assert_eq(world.tasks[1].terminated, 1)
		helpers.assert_eq(#world.outcomes, 0)
	end)

	case("flags a deadline whose task is not retired yet", function(Report, world)
		reveal(Report, world)
		world.timers[1].callback()
		helpers.assert_eq(world.outcomes, { { ok = false, error = "desktop opener deadline", cleanup_pending = true } })
		helpers.assert_eq(world.tasks[1].terminated, 1)
		helpers.assert_eq(world.timers[1].cancelled, 1, "the deadline is released before retirement")
		world.tasks[1].finish(0)
		world.timers[1].callback()
		helpers.assert_eq(#world.outcomes, 1)
	end)

	for _, row in ipairs({
		{ "no task", { nothing = true }, "desktop opener construction refused" },
		{ "a task without start", { missing = "start" }, "desktop opener construction refused" },
		{ "a task without terminate", { missing = "terminate" }, "desktop opener construction refused" },
		{ "a task without isSettled", { missing = "isSettled" }, "desktop opener construction refused" },
		{ "a task without onSettled", { missing = "onSettled" }, "desktop opener construction refused" },
		{ "a task born settled", { born_settled = true }, "desktop opener construction refused" },
		{ "a refused observer", { observer_refused = true }, "desktop opener settlement observer refused" },
		{ "a raising observer", { observer_throws = true }, "desktop opener settlement observer refused" },
		{ "an uncommitted deadline", { timer_refused = true }, "desktop opener deadline refused" },
		{ "a refused launch", { start_refused = true }, "desktop opener launch refused" },
		{ "a raising launch", { start_throws = true }, "desktop opener launch refused" },
	}) do
		case("refuses " .. row[1], function(Report, world)
			world.spawn = row[2]
			local request = reveal(Report, world)
			helpers.assert_eq(type(request.cancel), "function")
			helpers.assert_eq(#world.outcomes, 1)
			helpers.assert_eq(world.outcomes[1].ok, false)
			helpers.assert_eq(world.outcomes[1].error, row[3])
			if world.tasks[1] then
				helpers.assert_eq(world.tasks[1].started, row[3] == "desktop opener launch refused" and 1 or 0)
			end
		end)
	end

end)

helpers.describe("diagnostics desktop opener: owners and cleanup (macOS)", function()
	case("builds nothing for a superseded owner", function(Report, world)
		world.current = false
		reveal(Report, world)
		helpers.assert_eq(#world.tasks, 0)
		helpers.assert_eq(#world.outcomes, 0)
	end)

	case("arms no deadline when construction superseded the owner", function(Report, world)
		world.spawn.hook = function() world.current = false end
		reveal(Report, world)
		helpers.assert_eq(#world.timers, 0)
		helpers.assert_eq(world.tasks[1].started, 0)
		helpers.assert_eq(world.tasks[1].terminated, 1)
		helpers.assert_eq(#world.outcomes, 0)
	end)

	case("cancels the deadline it armed for a superseded owner", function(Report, world)
		world.spawn.timer_hook = function() world.current = false end
		reveal(Report, world)
		helpers.assert_eq(world.timers[1].cancelled, 1)
		helpers.assert_eq(world.tasks[1].started, 0)
		helpers.assert_eq(world.tasks[1].terminated, 1)
		helpers.assert_eq(#world.outcomes, 0)
	end)

	case("cancel stops the deadline and task and fences the exit", function(Report, world)
		local request = reveal(Report, world)
		request.cancel()
		helpers.assert_eq(world.timers[1].cancelled, 1)
		helpers.assert_eq(world.tasks[1].terminated, 1)
		world.tasks[1].finish(0)
		helpers.assert_eq(#world.outcomes, 0)
		reveal(Report, world)
		helpers.assert_eq(world.tasks[1].terminated, 1, "a retired and settled opener is forgotten")
	end)

	for _, refusal in ipairs({ "terminate_refused", "terminate_throws" }) do
		case("retains and logs a " .. refusal, function(Report, world)
			local request = reveal(Report, world)
			world.spawn[refusal] = true
			request.cancel()
			helpers.assert_eq(world.errors, { "Desktop opener cleanup refused; exact task retained." })
			world.spawn = {}
			reveal(Report, world)
			helpers.assert_eq(world.tasks[1].terminated, 2)
		end)
	end

	case("retains and logs a refused deadline cancellation", function(Report, world)
		reveal(Report, world)
		world.spawn.stop_refused = true
		world.tasks[1].finish(0)
		helpers.assert_eq(world.errors[1], "Desktop opener timer cleanup refused; exact handle retained.")
		helpers.assert_eq(world.outcomes[1].ok, true)
		world.spawn = {}
		reveal(Report, world)
		helpers.assert_eq(world.tasks[1].terminated, 1, "the retired opener is retried by its successor")
		helpers.assert_eq(world.timers[1].cancelled >= 2, true)
	end)
end)

helpers.describe("diagnostics side effects (macOS)", function()
	case("creates each missing folder before opening it", function(Report, world)
		world.fs["/a/"] = "directory"
		local opened = perform(Report, world, { action = "open_path", id = "logs_dir" }, { logs_dir = "/a/b/c" })
		helpers.assert_eq(world.mkdirs, { "/a/b/", "/a/b/c/" })
		helpers.assert_eq(world.tasks[1].args, { "/a/b/c" })
		world.tasks[1].finish(0)
		helpers.assert_eq(opened, { { ok = true, exit_code = 0 } })
	end)

	case("keeps a relative folder relative", function(Report, world)
		perform(Report, world, { action = "open_path", id = "logs_dir" }, { logs_dir = "rel/sub" })
		helpers.assert_eq(world.mkdirs, { "rel/", "rel/sub/" })
	end)

	case("does not open a folder it could not create", function(Report, world)
		world.mkdir_refused = true
		local results = perform(Report, world, { action = "open_path", id = "logs_dir" }, { logs_dir = "/a" })
		helpers.assert_eq(results, { { ok = false } })
		helpers.assert_eq(#world.tasks, 0)
		helpers.assert_contains(world.errors[1], "cannot create /a")
		world.fs["/a/"], world.fs["/a"] = "file", "file"
		helpers.assert_eq(perform(Report, world, { action = "open_path", id = "logs_dir" }, { logs_dir = "/a" }),
			{ { ok = false } })
		helpers.assert_eq(#world.tasks, 0)
	end)

	case("opens a file only once it exists", function(Report, world)
		local paths = { log_today = "/l.log" }
		helpers.assert_eq(perform(Report, world, { action = "open_path", id = "log_today" }, paths),
			{ { ok = false, missing = true } })
		helpers.assert_eq(#world.tasks, 0)
		world.fs["/l.log"] = "file"
		perform(Report, world, { action = "open_path", id = "log_today" }, paths)
		helpers.assert_eq(world.tasks[1].args, { "/l.log" })
	end)

	case("opens a URL through the HTTP opener and reports its refusal", function(Report, world)
		for _, row in ipairs({ { true, true }, { "yes", false }, { false, false } }) do
			world.url_answer = row[1]
			local results = perform(Report, world, { action = "field_report", url = "https://example.invalid/x" })
			helpers.assert_eq(results[1].ok, row[2])
		end
		helpers.assert_eq(world.urls[1], "https://example.invalid/x")
	end)

end)

helpers.describe("diagnostics copy, reveal and identity (macOS)", function()
	case("copies through the clipboard and accepts only true", function(Report, world)
		local action = { action = "copy", text = approved_text() }
		world.clipboard_answer = true
		helpers.assert_eq(perform(Report, world, action), { { ok = true } })
		helpers.assert_eq(world.copied, { approved_text() })
		world.clipboard_answer = "yes"
		helpers.assert_eq(perform(Report, world, action), { { ok = false } })
	end)

	case("names the refusal of a reveal and still finishes the save", function(Report, world)
		local receipt = { ok = false, code = 3, error = "no Finder" }
		local results = perform(Report, world, { action = "save", text = approved_text() },
			{ diagnostics_dir = "/logs/diagnostics" }, {
				save = function() return "/logs/diagnostics/r.md" end,
				reveal = function(_, done) done(receipt) return { cancel = function() end } end,
			})
		helpers.assert_eq(results, { { ok = true, path = "/logs/diagnostics/r.md" } })
		helpers.assert_eq(world.warns, { "The saved report could not be revealed in Finder (status=3, reason=no Finder)." })
		receipt = { ok = true, cleanup_pending = true }
		results = perform(Report, world, { action = "save", text = approved_text() },
			{ diagnostics_dir = "/logs/diagnostics" }, {
				save = function() return "/r.md" end,
				reveal = function(_, done) done(receipt) return { cancel = function() end } end,
			})
		helpers.assert_eq(results, { { ok = false, path = "/r.md" } })
		helpers.assert_contains(world.errors[1], "desktop reveal retirement remains pending")
		helpers.assert_eq(world.errors[1]:sub(-7), "pending")
		helpers.assert_eq(#world.warns, 1)
	end)

	case("does nothing once another report module replaced this one", function(Report, world)
		package.loaded[MODULE] = nil
		local results = perform(Report, world, { action = "open_path", id = "logs_dir" }, { logs_dir = "/a" })
		helpers.assert_eq(results, {})
		helpers.assert_eq(world.mkdirs, {})
	end)

	case("builds a case-insensitive redaction context from the environment", function(Report, world)
		local env = { HOME = "/Users/j", USER = "j" }
		os.getenv = function(name) return env[name] end
		world.paths_ready = true
		helpers.assert_eq(Report.redaction_context(),
			{ home = "/Users/j", user = "j", config_dir = "/cfg/", case_insensitive = true })
		world.paths_ready = false
		helpers.assert_nil(Report.redaction_context().config_dir)
		env.HOME = nil
		local ok, err = pcall(Report.redaction_context)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "the home folder is unknown")
	end)

	case("names today's log, else the logs folder", function(Report, world)
		world.log_path, world.logs_dir = "/l/today.log", "/l"
		helpers.assert_eq(Report.log_path_for_alert(), "/l/today.log")
		world.log_path = nil
		helpers.assert_eq(Report.log_path_for_alert(), "/l")
		for _, missing in ipairs({ "nil", "" }) do
			world.logs_dir = missing == "" and "" or nil
			local ok, err = pcall(Report.log_path_for_alert)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "no log file or folder is known")
		end
	end)
end)

--- The report's HTML name, from the schema's Markdown name.
local function html_name()
	return (Share.document(snapshot(), DOCUMENTS.schema, "").name:gsub("%.md$", ".html"))
end

helpers.describe("diagnostics without a window: production save and notices (macOS)", function()
	case("saves under the diagnostics folder, opens and names the file", function(Report, world)
		helpers.assert_eq(Report.deliver_without_window({ state = "menu-state" }), true)
		local path = "/logs/diagnostics/" .. html_name()
		helpers.assert_eq(world.runs, { { state = "menu-state", complete_local = true } })
		helpers.assert_eq(#world.creates, 1)
		helpers.assert_eq(world.creates[1].path, path)
		helpers.assert_contains(world.creates[1].text, '<html lang="fr">')
		helpers.assert_contains(world.creates[1].text, "<title>&lt;menu.debug.healthcheck&gt;</title>")
		helpers.assert_contains(world.creates[1].text, "<p>&lt;healthcheck.file_fallback.lead&gt;</p>")
		helpers.assert_eq(world.tasks[1].args, { path })
		helpers.assert_eq(world.notices, { { title = "<menu.debug.healthcheck>",
			options = { body = "<healthcheck.file_fallback.notice|" .. path .. ">", kind = "info" } } })
	end)

	case("numbers the name past occupied ones and never overwrites", function(Report, world)
		local stem = "/logs/diagnostics/" .. html_name():gsub("%.html$", "")
		hs.fs.symlinkAttributes = function(path)
			if path == stem .. ".html" then return { mode = "link" } end
			if path == stem .. "-1.html" then error("unreadable") end
			return nil
		end
		world.create_answer = function(index)
			if index == 1 then return { false, "exists" } end
			return { true }
		end
		helpers.assert_eq(Report.deliver_without_window(), true)
		helpers.assert_eq(world.creates[1].path, stem .. "-1.html")
		helpers.assert_eq(world.creates[2].path, stem .. "-2.html")
		helpers.assert_eq(world.runs, { { complete_local = true } })
	end)

	for _, row in ipairs({
		{ "its status", { false, "denied" }, "denied" },
		{ "its detail", { false, "denied", "EACCES on the folder" }, "EACCES on the folder" },
	}) do
		case("stops at the first refused creation with " .. row[1], function(Report, world)
			world.create_answer = function() return row[2] end
			helpers.assert_eq(Report.deliver_without_window(), false)
			helpers.assert_eq(#world.creates, 1)
			helpers.assert_contains(world.errors[1], "the report could not be saved: " .. row[3])
			helpers.assert_eq(#world.tasks, 0)
		end)
	end

	case("gives up after a thousand occupied names", function(Report, world)
		world.create_answer = function() return { false, "exists" } end
		helpers.assert_eq(Report.deliver_without_window(), false)
		helpers.assert_eq(#world.creates, 1000)
		helpers.assert_contains(world.creates[1000].path, "-999.html")
		helpers.assert_contains(world.errors[1], "no unused diagnostic report name\n")
	end)

	case("saves nothing when the folder cannot be made", function(Report, world)
		world.mkdir_refused = true
		helpers.assert_eq(Report.deliver_without_window(), false)
		helpers.assert_eq(#world.creates, 0)
		helpers.assert_contains(world.errors[1], "cannot create /logs/diagnostics")
	end)

end)

helpers.describe("diagnostics window alert and menu entries (macOS)", function()
	case("alerts with Close first and reports nothing when closed", function(Report, world)
		world.clicked = "<common.close>"
		helpers.assert_eq(Report.alert_window_unavailable("changelog", "body text"), false)
		helpers.assert_eq(world.alerts, { { "<dialog.window_unavailable.title>", "body text", "<common.close>",
			"<menu.debug.report_bug>", "warning" } })
		helpers.assert_eq(world.warns,
			{ "The changelog window could not open: telling the user where it is logged." })
		helpers.assert_eq(world.runs, {})
		helpers.assert_eq(world.infos, {})
	end)

	case("runs Report a bug when the user asks for it", function(Report, world)
		world.clicked = "<menu.debug.report_bug>"
		helpers.assert_eq(Report.alert_window_unavailable("changelog", "body", { state = "s" }, {
			copy = function() return false end, notify = function() return true end,
		}), true)
		helpers.assert_eq(world.infos[1], "Reporting the changelog window failure as a bug, as the user asked.")
		helpers.assert_eq(world.runs, { { state = "s", complete_local = true } })
	end)

	case("asks the collector for what each menu entry needs", function(Report, world)
		local outcomes = {}
		local effects = { copy = function() return false end, notify = function() return true end,
			open_url = function(_, done) done({ ok = true }) return { cancel = function() end } end }
		local function record(ok) outcomes[#outcomes + 1] = ok end
		Report.report_bug("not options", effects, record)
		Report.suggest_feature(effects, record)
		world.paths_ready = false
		effects.identity = function() return { home = "/Users/j" } end
		Report.report_field_run("check=field_report verdict=pass request=r1", "text", effects, record)
		helpers.assert_eq(world.runs, { { complete_local = true }, { local_state = true }, { local_state = true } })
		helpers.assert_eq(outcomes, { false, true, false })
	end)
end)
