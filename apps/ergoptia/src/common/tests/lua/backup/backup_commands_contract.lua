--- common/tests/lua/backup/backup_commands_contract.lua

--- ==============================================================================
--- MODULE: Backup Commands Contract
--- DESCRIPTION:
--- The questions of the three backup rows on both Lua drivers, over dialogs that
--- answer from a list: what is asked, in which order, what is never done after a
--- refusal, and the sentence of each reason.
--- ==============================================================================

local M = {}

local NOTE = { made_at = "2026-12-30T17:00:00Z", system = "windows", computers = 2, words_bytes = 40, bytes = 9 }

--- Commands whose dialogs answer the given list in order; every call is written down.
local function world(changes, answers)
	local said, at = {}, 0
	local function say(...) said[#said + 1] = table.concat({ ... }, "|") end
	local function answer(...)
		at = at + 1
		local value = answers[at]
		say(...)
		if value == "closed" then return nil end
		return value
	end
	local ports = {
		text = function(key) return key:gsub("^dialog%.backup%.", "") .. "{size}{file}{n}{words}{folder}{system}" end,
		app_name = "App",
		ask_secret = function(_, question, on_answer) on_answer(answer("secret", (question:gsub("{.-}", "")))) end,
		choose = function(_, body, _, _, on_answer) on_answer(answer("choose", body) == true) end,
		choose_among = function(_, body, choices, cancel, on_answer)
			on_answer(answer("among", body, choices[1], choices[2], cancel))
		end,
		choose_save = function(_, name, on_answer) on_answer(answer("save", name)) end,
		choose_open = function(_, on_answer) on_answer(answer("open")) end,
		choose_folder = function(_, on_answer) on_answer(answer("folder")) end,
		inform = function(_, body) say("inform", body) end,
		refuse = function(_, body) say("refuse", body) end,
		busy = function(_, body) say("busy", body) end,
		restart = function(_, body) say("restart", body) end,
		words_ready = function() return true end,
		statistics_bytes = function() return 0 end,
		vault_state = function() return "unlocked" end,
		is_sealed = function() return true end,
		provision = function(on_done) on_done(true) end,
		opened = function() say("opened") end,
		with_code = function(on_ready) say("code") on_ready() end,
		today = function() return "2026-12-30" end,
		log = function(message) said.log = message end,
		jobs = {
			save = function(request, on_done)
				say("job", request.path, request.password, tostring(request.statistics))
				on_done({ bytes = 3 * 1024 ^ 2 })
			end,
			open = function(path, secret, on_done) say("opening", path, secret) on_done({ note = NOTE }) end,
			restore = function(_, on_done, with_code)
				say("restoring", tostring(with_code))
				on_done({ words = { added = 7 }, replaced = "/kept" })
			end,
		},
		changed = function() say("changed") end,
		copy_job = {
			folder = function() return nil end, was_offered = function() return false end,
			set_offered = function() say("offered") return true end,
			set_folder = function(path) say("set", path) return true end, stop = function() say("stopped") return true end,
			now = function(on_done) on_done({ ok = true, folder = "/copy" }) end,
		},
	}
	for name, port in pairs(changes or {}) do
		if type(port) == "table" then for key, value in pairs(port) do ports[name][key] = value end else ports[name] = port end
	end
	return require("settings.engine.backup.backup_commands").new(ports), said
end

--- Whether something said starts with a word.
local function was_said(said, word)
	for _, line in ipairs(said) do if line:sub(1, #word) == word then return line end end
	return nil
end

local function save_cases(helpers)
	helpers.it("(backup-commands) saves after two equal passwords", function()
		local commands, said = world(nil, { "long enough", "long enough", "/out/a.backup" })
		commands.save()
		helpers.assert_eq(was_said(said, "save"), "save|app-2026-12-30.backup")
		helpers.assert_eq(was_said(said, "job"), "job|/out/a.backup|long enough|false")
		helpers.assert_contains(was_said(said, "inform"), "saved")
		helpers.assert_contains(was_said(said, "inform"), "/out/a.backup")
	end)

	helpers.it("(backup-commands) asks for the statistics with their size", function()
		for _, wanted in ipairs({ true, false }) do
			local commands, said = world({ statistics_bytes = function() return 1.5 * 1024 ^ 3 end },
				{ "long enough", "long enough", wanted, "/out/a.backup" })
			commands.save()
			helpers.assert_contains(was_said(said, "choose"), "1.5")
			helpers.assert_eq(was_said(said, "job"), "job|/out/a.backup|long enough|" .. tostring(wanted))
		end
	end)

	helpers.it("(backup-commands) writes nothing after a refusal or a closed question", function()
		local ledger = { statistics_bytes = function() return 5 end }
		for _, case in ipairs({
			{ answers = { "short" }, refuse = "short_password" },
			{ answers = { "long enough", "long enougH" }, refuse = "mismatch" },
			{ answers = { "closed" } }, { answers = { "long enough", "closed" } }, { answers = { "long enough", "long enough", "closed" } },
			{ answers = {}, refuse = "words_not_ready", changes = { words_ready = function() return false end } },
			{ answers = { "long enough", "long enough", true }, refuse = "dialog.metrics.vault_unavailable",
				changes = { statistics_bytes = ledger.statistics_bytes, vault_state = function() return "locked" end } },
			{ answers = { "long enough", "long enough", true }, refuse = "dialog.metrics.vault_sealing",
				changes = { statistics_bytes = ledger.statistics_bytes, is_sealed = function() return false end } },
		}) do
			local commands, said = world(case.changes, case.answers)
			commands.save()
			helpers.assert_nil(was_said(said, "job"))
			local refused = was_said(said, "refuse")
			if case.refuse then helpers.assert_contains(refused, case.refuse) else helpers.assert_nil(refused) end
			helpers.assert_nil((said.log or ""):find("enough", 1, true), "a password is never logged")
		end
	end)
end

local function restore_cases(helpers)
	helpers.it("(backup-commands) says what the file holds, then restores and restarts", function()
		local commands, said = world(nil, { "/in/a.backup", "the secret", true })
		commands.restore()
		helpers.assert_eq(was_said(said, "opening"), "opening|/in/a.backup|the secret")
		for _, line in ipairs({ "Windows", "has_words", "has_statistics", "replaces" }) do
			helpers.assert_contains(was_said(said, "choose"), line)
		end
		helpers.assert_true(was_said(said, "opened") ~= nil)
		helpers.assert_contains(said[#said], "restart|restored")
		helpers.assert_contains(said[#said], "7")
		helpers.assert_contains(said[#said], "kept_in{size}{file}{n}{words}/kept{system}", "where what was there is kept")
	end)

	helpers.it("(backup-commands) changes nothing before the answer", function()
		for _, answers in ipairs({ { "closed" }, { "/in/a.backup", "closed" }, { "/in/a.backup", "" }, { "/in/a.backup", "s", false } }) do
			local commands, said = world(nil, answers)
			commands.restore()
			helpers.assert_nil(was_said(said, "restoring"))
			helpers.assert_nil(was_said(said, "refuse"))
		end
	end)

	helpers.it("(backup-commands) says that the settings came back when the program cannot restart", function()
		local commands, said = world({ restart = function(_, _, on_refused) on_refused() end }, { "/in/a", "s", true })
		commands.restore()
		helpers.assert_contains(said[#said], "refuse|restart_failed")
	end)

	helpers.it("(backup-commands) names the recovery code only where there is one", function()
		for state, warning in pairs({ unlocked = "save_warning_code", absent = "save_warning", locked = "save_warning" }) do
			local commands, said = world({ vault_state = function() return state end }, { "closed" })
			commands.save()
			helpers.assert_contains(said[1], warning)
			helpers.assert_eq(said[1]:find("save_warning_code", 1, true) ~= nil, state == "unlocked")
		end
	end)

	helpers.it("(backup-commands) gives each reason its sentence", function()
		for reason, name in pairs({ ["wrong-secret"] = "wrong_secret", damaged = "damaged", newer = "newer",
			["not-a-backup"] = "not_a_backup", ["disk-on-fire"] = "restore_failed" }) do
			local commands, said = world({ jobs = { open = function(_, _, on_done) on_done(nil, reason) end } }, { "/in/a", "s" })
			commands.restore()
			helpers.assert_contains(was_said(said, "refuse"), name)
			helpers.assert_contains(said.log, reason)
			helpers.assert_nil(was_said(said, "restoring"))
		end
	end)

	helpers.it("(backup-commands) needs the vault for statistics only", function()
		local locked = function(on_done) on_done(false, "no-keyring") end
		local commands, said = world({ provision = locked }, { "/in/a", "s", true })
		commands.restore()
		helpers.assert_contains(was_said(said, "refuse"), "dialog.metrics.vault_unavailable")
		helpers.assert_nil(was_said(said, "restoring"))
		local plain = { note = { made_at = NOTE.made_at, system = "linux", computers = 0, words_bytes = 0 } }
		commands, said = world({ provision = locked, jobs = { open = function(_, _, on_done) on_done(plain) end } }, { "/in/a", "s", true })
		commands.restore()
		helpers.assert_nil(was_said(said, "opened"))
		helpers.assert_contains(said[#said], "restart")
	end)
end

local function code_cases(helpers, questions)
	helpers.it("(backup-commands) says which systems would run the code (config-code-here)", function()
		for _, case in ipairs(questions) do
			if case.found then
				local commands, said = world({
					text = function(key) return key .. (key:find("_elsewhere", 1, true) and "<{systems}>" or "") end,
					jobs = { restore = function(_, on_done) on_done({ asks_code = case.found }) end },
				}, { "/in/a", "s", true, "closed" })
				commands.restore()
				local parts = {}
				for index, name in ipairs(case.said) do
					parts[index] = "dialog.backup." .. name .. (name:find("_elsewhere", 1, true) and "<" .. case.systems .. ">" or "")
				end
				helpers.assert_contains(was_said(said, "among"), "among|" .. table.concat(parts, "\n\n") .. "|", case.id)
			end
		end
	end)

	helpers.it("(backup-commands) asks before code runs here, and leaves it out by default", function()
		for _, case in ipairs({
			{ 1, "false", { code = true, elsewhere = {}, launchers = 0 }, "asks_code" },
			{ 2, "true", { code = true, elsewhere = {}, launchers = 3 }, "asks_code", "also_launchers{size}{file}3" },
			{ "closed", nil, { code = false, elsewhere = {}, launchers = 2 }, "asks_launchers{size}{file}2" },
		}) do
			local jobs = {}
			local asked = 0
			local commands, said = world({ jobs = { restore = function(_, on_done, with_code)
				asked = asked + 1
				jobs[asked] = tostring(with_code)
				if with_code == nil then return on_done({ asks_code = case[3] }) end
				on_done({ words = { added = 0 } })
			end } }, { "/in/a", "s", true, case[1] })
			commands.restore()
			helpers.assert_eq(jobs, { "nil", case[2] })
			local question = was_said(said, "among")
			for _, part in ipairs({ case[4], case[5] or "", "without_code", "with_code", "common.cancel" }) do
				helpers.assert_contains(question, part)
			end
			helpers.assert_eq(question:find("also_launchers", 1, true) ~= nil, case[5] ~= nil)
			helpers.assert_eq(question:find("asks_code", 1, true) ~= nil, case[3].code)
			helpers.assert_true(question:find("without_code", 1, true) < question:find("|with_code", 1, true), "the first is the default")
			helpers.assert_eq(was_said(said, "restart") ~= nil, case[2] ~= nil)
			helpers.assert_nil(was_said(said, "refuse"))
		end
	end)
end

local function copy_cases(helpers)
	helpers.it("(backup-commands) shows a code before the folder of the daily copy", function()
		local commands, said = world(nil, { "/copy" })
		commands.keep_copy()
		helpers.assert_eq(said[1], "code")
		helpers.assert_eq(said[3], "set|/copy")
		helpers.assert_contains(was_said(said, "inform"), "/copy")
	end)

	helpers.it("(backup-commands) says why no copy is made, and records none", function()
		for _, case in ipairs({
			{ { set_folder = function() return false end }, "dialog.metrics.backup_failed", "folder-not-saved" },
			{ { now = function(on_done) on_done({ ok = false, reason = "vault-locked" }) end }, "dialog.metrics.vault_unavailable", "vault-locked" },
			{ { now = function(on_done) on_done({ ok = false, reason = "copy-failed:ledger-not-sealed" }) end }, "dialog.metrics.vault_sealing", "ledger-not-sealed" },
			{ { now = function(on_done) on_done({ ok = false, reason = "copy-failed:words-not-ready" }) end }, "words_not_ready", "copy-failed" },
			{ { now = function(on_done) on_done({ ok = false, reason = "copy-failed:failed" }) end }, "dialog.metrics.backup_failed", "copy-failed" },
		}) do
			local commands, said = world({ copy_job = case[1] }, { "/copy" })
			commands.keep_copy()
			helpers.assert_contains(was_said(said, "refuse"), case[2])
			helpers.assert_contains(said.log, case[3])
			helpers.assert_nil(was_said(said, "inform"))
		end
	end)

	helpers.it("(backup-commands) stops the daily copy after a question only", function()
		local chosen = { folder = function() return "/copy" end }
		local commands, said = world({ copy_job = chosen }, { false })
		helpers.assert_eq({ commands.keeps_copy(), (world()).keeps_copy() }, { true, false })
		commands.keep_copy()
		helpers.assert_contains(was_said(said, "choose"), "/copy")
		helpers.assert_nil(was_said(said, "stopped"))
		commands, said = world({ copy_job = chosen }, { true })
		commands.keep_copy()
		helpers.assert_eq({ said[2], said[3] }, { "stopped", "changed" })
		chosen.stop = function() return false end
		commands, said = world({ copy_job = chosen }, { true })
		commands.keep_copy()
		helpers.assert_contains(was_said(said, "refuse"), "dialog.metrics.backup_failed")
	end)

	helpers.it("(backup-commands) offers the daily copy once", function()
		local commands, said = world(nil, { false })
		helpers.assert_eq(commands.offer_copy(), true)
		helpers.assert_eq(said[1], "offered", "remembered before the question: a crash must not ask again")
		helpers.assert_nil(was_said(said, "folder"))
		for _, copy in ipairs({ { was_offered = function() return true end }, { folder = function() return "/copy" end },
			{ set_offered = function() return false end } }) do
			commands, said = world({ copy_job = copy }, {})
			helpers.assert_eq(commands.offer_copy(), false)
			helpers.assert_nil(was_said(said, "choose"))
		end
	end)
end

--- Registers the contract.
--- @param helpers table The driver's test helpers.
--- @param questions table The cases of common/tests/corpus/backup/code_question_vectors.json.
function M.register(helpers, questions)
	helpers.describe("the backup commands", function()
		save_cases(helpers)
		restore_cases(helpers)
		code_cases(helpers, questions)
		copy_cases(helpers)
	end)
end

return M
