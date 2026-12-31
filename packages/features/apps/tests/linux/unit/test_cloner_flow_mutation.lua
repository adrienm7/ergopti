--- tests/unit/apps/test_cloner_flow_mutation.lua

--- ==============================================================================
--- MODULE: Linux App Cloner Program Tests
--- DESCRIPTION:
--- Pins apps/cloner.lua: the whole dialog sequence with its exact calls, every
--- cancel and refusal, the open-item rule, the real filesystem ports and the
--- program's command line (test_cloner_command_line_mutation.lua).
--- ==============================================================================

local helpers = require("tests.helpers")
local Flow = require("apps.cloner")
local Core = require("apps.cloner_core")
local quote = require("core.text.engine.utils_core").shell_quote
local APP_FOLDER = require("core.fs._generated.app_dirs").linux.folder_name
local CATALOGUE = Core.load_families()





-- =================================
-- =================================
-- ======= 1/ Scripted ports =======
-- =================================
-- =================================

--- A translation double that shows the key and every argument.
local function t(key, ...)
	local parts = { key }
	for _, value in ipairs({ ... }) do parts[#parts + 1] = tostring(value) end
	return table.concat(parts, "|")
end

--- Ports whose dialogs answer from scripts and record every call.
--- @param script table { file = {}, entry = {}, question = {} }; false stands for nil.
local function scripted(script, overrides)
	local calls = {}
	local function take(kind)
		local queue = assert(script[kind], "no " .. kind .. " answer scripted")
		assert(#queue > 0, "unscripted " .. kind .. " dialog")
		local answer = table.remove(queue, 1)
		if kind ~= "question" and answer == false then return nil end
		return answer
	end
	local ports = {
		t = t, catalogue = CATALOGUE, home = "/h", data_home = "/d",
		read = function() return "[Desktop Entry]\nName=Fire\nExec=firefox %u\nIcon=fire-icon\n" end,
		exists = function() return false end,
		write = function() return true end,
		dialogs = {
			file = function(title, options)
				calls[#calls + 1] = { "file", title, options }
				return take("file")
			end,
			entry = function(title, text, options)
				calls[#calls + 1] = { "entry", title, text, options }
				return take("entry")
			end,
			question = function(title, text, ok, cancel)
				calls[#calls + 1] = { "question", title, text, ok, cancel }
				return take("question")
			end,
			message = function(kind, title, text)
				calls[#calls + 1] = { "message", kind, title, text }
				return true
			end,
		},
	}
	for key, value in pairs(overrides or {}) do ports[key] = value end
	return ports, calls
end

local function happy(extra)
	local script = { file = { "/apps/fire.desktop" }, entry = { "Work", "" }, question = { true, true } }
	for key, value in pairs(extra or {}) do script[key] = value end
	return script
end

local function summary_of(calls)
	for _, call in ipairs(calls) do
		if call[1] == "question" and call[2] == "apps.cloner.title_summary" then return call[3] end
	end
end

local function summary(source, name, url, icon)
	return table.concat({
		"common.label_value|apps.cloner.summary_source|" .. source,
		"common.label_value|apps.cloner.summary_name|" .. name,
		"common.label_value|apps.cloner.summary_url|" .. url,
		"common.label_value|apps.cloner.summary_icon|" .. icon,
	}, "\n")
end





-- ==================================
-- ==================================
-- ======= 2/ Dialog sequence =======
-- ==================================
-- ==================================

local function dialog_step_cases()
	helpers.it("asks each step with its texts and reports the created clone", function()
		local written
		local ports, calls = scripted(happy({ entry = { "  Work  ", "  https://a.example  " } }),
			{ write = function(plan) written = plan; return true end })
		local outcome, plan = Flow.run(ports)
		helpers.assert_eq(outcome, "created")
		helpers.assert_true(plan == written)
		helpers.assert_eq(plan.id, "work")
		helpers.assert_eq(plan.profile, "/d/" .. APP_FOLDER .. "/app_cloner/work/profile")
		helpers.assert_contains(plan.launcher_text, "'https://a.example' \"$@\"")
		helpers.assert_contains(plan.launcher_text, "# Source: /apps/fire.desktop\n")
		helpers.assert_eq(calls, {
			{ "file", "apps.cloner.msg_choose_source", { filename = "/usr/share/applications/", filter = "*.desktop" } },
			{ "entry", "apps.cloner.title_clone_name", "apps.cloner.msg_clone_name_launcher",
				{ initial = "apps.cloner.default_clone_name|Fire", ok = "apps.cloner.btn_validate", cancel = "button.cancel" } },
			{ "entry", "apps.cloner.title_open_arg", "apps.cloner.msg_open_optional_portable",
				{ initial = "", ok = "apps.cloner.btn_validate", cancel = "button.cancel" } },
			{ "question", "apps.cloner.title_icon_style", "apps.cloner.msg_icon_style_portable",
				"apps.cloner.btn_original_icon", "apps.cloner.btn_custom_icon" },
			{ "question", "apps.cloner.title_summary", summary("Fire", "Work", "https://a.example", "fire-icon"),
				"apps.cloner.btn_clone", "button.cancel" },
			{ "message", "info", "apps.cloner.btn_clone", "apps.cloner.msg_created|Work|" .. plan.profile },
		})
	end)

	helpers.it("stops silently at the first canceled step", function()
		local cases = {
			{ { file = { false } }, 1 },
			{ { file = { "/a.desktop" }, entry = { false } }, 2 },
			{ { file = { "/a.desktop" }, entry = { "Work", false } }, 3 },
			{ { file = { "/a.desktop" }, entry = { "Work", "" }, question = { true, false } }, 5 },
		}
		for _, case in ipairs(cases) do
			local ports, calls = scripted(case[1], { write = function() error("must not write") end })
			local outcome, plan = Flow.run(ports)
			helpers.assert_eq(outcome, "cancelled")
			helpers.assert_nil(plan)
			helpers.assert_eq(#calls, case[2])
		end
	end)

	helpers.it("refuses a source it cannot read or that starts no program", function()
		for _, text in ipairs({ false, "", "[Desktop Entry]\nName=N\n", "[Desktop Entry]\nExec=\n" }) do
			local read_path
			local ports, calls = scripted({ file = { "/a.desktop" } }, {
				read = function(path) read_path = path; return text or nil end,
			})
			helpers.assert_eq(Flow.run(ports), "failed")
			helpers.assert_eq(read_path, "/a.desktop")
			helpers.assert_eq(calls[2], { "message", "error", "apps.cloner.title_error",
				"apps.cloner.err_source_unreadable" })
			helpers.assert_eq(#calls, 2)
		end
	end)

	helpers.it("names a source without a Name by its file", function()
		for path, expected in pairs({ ["/x/my.app.desktop"] = "my.app", ["/x/odd.txt"] = "/x/odd.txt",
			["/x/a.desktop.bak"] = "/x/a.desktop.bak" }) do
			local ports, calls = scripted(happy({ file = { path } }),
				{ read = function() return "[Desktop Entry]\nExec=firefox\n" end })
			helpers.assert_eq(Flow.run(ports), "created")
			helpers.assert_eq(calls[2][4].initial, "apps.cloner.default_clone_name|" .. expected)
			helpers.assert_eq(summary_of(calls), summary(expected, "Work", "—", "—"))
		end
	end)

	helpers.it("asks the name again until it is not blank", function()
		local ports, calls = scripted(happy({ entry = { "", "   ", "Ok", "" } }))
		local outcome, plan = Flow.run(ports)
		helpers.assert_eq(outcome, "created")
		helpers.assert_eq(plan.id, "ok")
		local warning = { "message", "warning", "apps.cloner.title_empty_input", "apps.cloner.err_open_empty" }
		helpers.assert_eq(calls[3], warning)
		helpers.assert_eq(calls[5], warning)
		helpers.assert_eq(calls[6][2], "apps.cloner.title_clone_name")
		helpers.assert_eq(calls[7][2], "apps.cloner.title_open_arg")
	end)
end

local function dialog_choice_cases()
	helpers.it("uses a custom icon when the original one is declined", function()
		local ports, calls = scripted(happy({ file = { "/apps/fire.desktop", "/h/i.png" }, question = { false, true } }))
		local outcome, plan = Flow.run(ports)
		helpers.assert_eq(outcome, "created")
		helpers.assert_eq(calls[5], { "file", "apps.cloner.prompt_choose_icon", { filename = "/h/" } })
		helpers.assert_eq(summary_of(calls), summary("Fire", "Work", "—", "/h/i.png"))
		helpers.assert_contains(plan.desktop_text, "\nIcon=/h/i.png\n")
	end)

	helpers.it("keeps the source icon when the custom choice is canceled", function()
		local ports, calls = scripted(happy({ file = { "/apps/fire.desktop", false }, question = { false, true } }))
		local outcome, plan = Flow.run(ports)
		helpers.assert_eq(outcome, "created")
		helpers.assert_eq(summary_of(calls), summary("Fire", "Work", "—", "fire-icon"))
		helpers.assert_contains(plan.desktop_text, "\nIcon=fire-icon\n")
	end)

	helpers.it("reports the planner's and the writer's reasons", function()
		local ports, calls = scripted(happy(), { read = function() return "[Desktop Entry]\nExec=%U\n" end,
			write = function() error("a refused plan is never written") end })
		helpers.assert_eq(Flow.run(ports), "failed")
		helpers.assert_eq(calls[#calls],
			{ "message", "error", "apps.cloner.title_error", "the source declares no program" })
		ports, calls = scripted(happy(), { write = function() return false, "disk refused" end })
		helpers.assert_eq(Flow.run(ports), "failed")
		helpers.assert_eq(calls[#calls], { "message", "error", "apps.cloner.title_error", "disk refused" })
		ports, calls = scripted(happy(), { write = function() return false end })
		helpers.assert_eq(Flow.run(ports), "failed")
		helpers.assert_eq(calls[#calls],
			{ "message", "error", "apps.cloner.title_error", "apps.cloner.error_unknown" })
	end)

	helpers.it("treats a name as taken by its profile folder or by its desktop entry", function()
		for _, taken in ipairs({ "/d/" .. APP_FOLDER .. "/app_cloner/work",
			"/d/applications/ergopti-clone-work.desktop" }) do
			local ports = scripted(happy(), { exists = function(path) return path == taken end })
			local outcome, plan = Flow.run(ports)
			helpers.assert_eq(outcome, "created")
			helpers.assert_eq(plan.id, "work-2", taken)
		end
	end)

	helpers.it("hands the marker probe to the planner", function()
		local ports = scripted(happy(), {
			read = function() return "[Desktop Entry]\nExec=/opt/unknown\n" end,
			has_marker = function(program, marker) return program == "/opt/unknown" and marker == "resources/app.asar" end,
		})
		local _, plan = Flow.run(ports)
		helpers.assert_eq(plan.family, "electron")
	end)
end

helpers.describe("App Cloner program: dialog sequence", function()
	dialog_step_cases()
	dialog_choice_cases()
end)





-- ============================
-- ============================
-- ======= 3/ Open item =======
-- ============================
-- ============================

helpers.describe("App Cloner program: item to open", function()
	--- Answers one item, then an empty one if it was refused.
	local function open(item, existing)
		local checked = {}
		local ports, calls = scripted(happy({ entry = { "Work", item, "" } }), {
			exists = function(path)
				if path:find("work", 1, true) then return false end
				checked[#checked + 1] = path
				return path == existing
			end,
		})
		local outcome, plan = Flow.run(ports)
		helpers.assert_eq(outcome, "created", item)
		local warning
		for _, call in ipairs(calls) do
			if call[1] == "message" and call[2] == "warning" then
				helpers.assert_eq(call[3], "apps.cloner.title_invalid_input")
				warning = call[4]
			end
		end
		return warning, plan.launcher_text:match("'%-%-class=ergopti%-clone%-work' '%-%-name=ergopti%-clone%-work' ?(.-) ?\"%$@\""),
			checked
	end

	helpers.it("expands the home folder and requires a path to exist", function()
		for item, expanded in pairs({ ["~"] = "/h", ["~/n.txt"] = "/h/n.txt", ["/abs"] = "/abs" }) do
			local warning, word, checked = open(item, expanded)
			helpers.assert_nil(warning, item)
			helpers.assert_eq(word, "'" .. expanded .. "'", item)
			helpers.assert_eq(checked, { expanded }, item)
			warning, word = open(item, "/elsewhere")
			helpers.assert_eq(warning, "apps.cloner.err_path_missing|" .. item)
			helpers.assert_eq(word, "", "the refused item is not opened")
		end
	end)

	helpers.it("accepts a URL with :// or Teams' two single-slash forms only", function()
		for _, item in ipairs({ "https://x", "obsidian://open?v=1", "msteams:/l/chat", "msteams:/calendar/1" }) do
			local warning, word, checked = open(item)
			helpers.assert_nil(warning, item)
			helpers.assert_eq(word, "'" .. item .. "'")
			helpers.assert_eq(checked, {})
		end
		for _, item in ipairs({ "~other", "https:/x", "localhost:3000", "msteams:/other", "x msteams:/l/",
			"x msteams:/calendar", "relative/path" }) do
			local warning, word, checked = open(item, item)
			helpers.assert_eq(warning, "apps.cloner.err_url_format", item)
			helpers.assert_eq(word, "")
			helpers.assert_eq(checked, {})
		end
	end)
end)





-- =============================
-- =============================
-- ======= 4/ Real ports =======
-- =============================
-- =============================

local function shell(command)
	local status = os.execute(command)
	return status == true or status == 0
end

helpers.describe("App Cloner program: native ports", function()
	helpers.it("answers from the account's folders and the real file system", function()
		local Paths = require("settings.engine.paths")
		local ports = Flow.native_ports()
		helpers.assert_eq(ports.home, Paths.account_home())
		helpers.assert_eq(ports.data_home, Paths.data_home())
		local pipe = assert(io.popen(helpers.program("mktemp") .. " -d"))
		local dir = pipe:read("*l")
		pipe:close()
		local ok, err = pcall(function()
			assert(shell("mkdir -p " .. quote(dir .. "/it's/resources") .. " " .. quote(dir .. "/bin")))
			local program = dir .. "/it's/app"
			local file = assert(io.open(program, "wb"))
			file:write("#!/bin/sh\n\0tail")
			file:close()
			assert(shell("chmod 755 " .. quote(program)))
			assert(shell("ln -s " .. quote(program) .. " " .. quote(dir .. "/bin/linked")))
			file = assert(io.open(dir .. "/it's/resources/app.asar", "wb"))
			file:close()
			helpers.assert_eq(ports.read(program), "#!/bin/sh\n\0tail")
			helpers.assert_nil(ports.read(dir .. "/absent"))
			helpers.assert_eq(ports.exists(program), true)
			helpers.assert_eq(ports.exists(dir .. "/it's"), true)
			helpers.assert_eq(ports.exists(dir .. "/absent"), false)
			helpers.assert_eq(ports.has_marker(program, "resources/app.asar"), true)
			helpers.assert_eq(ports.has_marker(dir .. "/bin/linked", "resources/app.asar"), true,
				"the link is followed to the real program")
			helpers.assert_eq(ports.has_marker(program, "resources/app"), false)
			helpers.assert_eq(ports.has_marker(dir .. "/absent", "it's"), false)
		end)
		os.execute("rm -rf " .. quote(dir))
		if not ok then error(err, 0) end
	end)

	helpers.it("writes through the core writer and returns its answer", function()
		local ports = Flow.native_ports()
		local real = Core.write
		local seen
		Core.write = function(plan) seen = plan; return false, "why" end
		local plan = {}
		local ok, reason = ports.write(plan)
		Core.write = real
		helpers.assert_true(seen == plan)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(reason, "why")
	end)

	helpers.it("refuses an account without a home folder", function()
		local real = os.getenv
		os.getenv = function(name) if name == "HOME" then return nil end return real(name) end
		local ok, err = pcall(Flow.native_ports)
		os.getenv = real
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "the account has no home folder")
	end)
end)
