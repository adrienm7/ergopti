--- tests/unit/apps/test_encryptor_dialogs_flow.lua

--- ==============================================================================
--- MODULE: Linux Encryptor Dialog Flow
--- DESCRIPTION:
--- What the user is asked and told for each file: the titles and button labels,
--- an empty, unconfirmed or canceled password, a canceled picker and the reason
--- named by each failure. The conversion itself is scripted.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("apps.encryptor_core")
local quote = require("core.text.engine.utils_core").shell_quote

--- Runs one file through the flow; answers script the dialogs, in order.
--- @return string outcome, table log, table conversions
local function flow(path, script)
	local log, conversions, answers, questions = {}, {}, {}, {}
	for index, value in ipairs(script.entries or {}) do answers[index] = value end
	for index, value in ipairs(script.questions or {}) do questions[index] = value end
	local entry_count = 0
	local convert = Core.convert
	Core.convert = function(format, mode, source, destination, password, openssl)
		conversions[#conversions + 1] = { mode, source, destination, password, openssl }
		if script.failure then return false, script.failure end
		return true
	end
	local ports = {
		format = Core.load_format(), openssl = "/o", t = function(key) return key end,
		is_file = script.is_file or function() return true end,
		exists = function() return script.exists == true end,
		reveal = function(target) log[#log + 1] = { "reveal", target } end,
		dialogs = {
			entry = function(title, text, options)
				log[#log + 1] = { "entry", title, text, options }
				entry_count = entry_count + 1
				assert(entry_count <= 6, "the password is asked for ever")
				return answers[entry_count]
			end,
			message = function(kind, title, text) log[#log + 1] = { kind, title, text } end,
			question = function(title, text, ok, cancel)
				log[#log + 1] = { "question", title, text, ok, cancel }
				return table.remove(questions, 1)
			end,
		},
	}
	local ran, outcome = pcall(Core.process_file, path, ports)
	Core.convert = convert
	if not ran then error(outcome, 0) end
	return outcome, log, conversions
end

local ENC, DEC = "apps.encryptor.title_encrypt", "apps.encryptor.title_decrypt"

local function hidden(ok) return { hidden = true, ok = ok, cancel = "button.cancel" } end

local function question_cases()
	helpers.it("names a missing file and asks nothing", function()
		local outcome, log, conversions = flow("/d/gone", { is_file = function() return false end })
		helpers.assert_eq(outcome, "failed")
		helpers.assert_eq(log, { { "error", ENC, "apps.encryptor.err_file_missing\n\n/d/gone" } })
		helpers.assert_eq(conversions, {})
	end)

	helpers.it("encrypts after a confirmed password and reveals the result on demand", function()
		local outcome, log, conversions = flow("/d/a", { entries = { "pw", "pw" }, questions = { true } })
		helpers.assert_eq(outcome, "done")
		helpers.assert_eq(log, {
			{ "entry", ENC, "apps.encryptor.prompt_password", hidden("button.encrypt") },
			{ "entry", ENC, "apps.encryptor.prompt_confirm", hidden("button.encrypt") },
			{ "question", ENC, "apps.encryptor.success_encrypted\n/d/a.enc", "apps.encryptor.btn_reveal_folder", "common.close" },
			{ "reveal", "/d/a.enc" },
		})
		helpers.assert_eq(conversions, { { "encrypt", "/d/a", "/d/a.enc", "pw", "/o" } })
	end)

	helpers.it("decrypts after one password and leaves the folder closed", function()
		local outcome, log = flow("/d/a.enc", { entries = { "pw" }, questions = { false } })
		helpers.assert_eq(outcome, "done")
		helpers.assert_eq(log, {
			{ "entry", DEC, "apps.encryptor.prompt_password", hidden("button.decrypt") },
			{ "question", DEC, "apps.encryptor.success_decrypted\n/d/a", "apps.encryptor.btn_reveal_folder", "common.close" },
		})
	end)

	helpers.it("asks before it overwrites, and goes on when accepted", function()
		local outcome, log = flow("/d/a.enc", { exists = true, entries = { "pw" }, questions = { true, false } })
		helpers.assert_eq(outcome, "done")
		helpers.assert_eq(log[1], { "question", DEC, "apps.encryptor.warn_overwrite\n\n/d/a",
			"apps.encryptor.btn_overwrite", "button.cancel" })
		outcome, log = flow("/d/a.enc", { exists = true, questions = { false } })
		helpers.assert_eq(outcome, "cancelled")
		helpers.assert_eq(#log, 1)
	end)
end

local function password_cases()
	helpers.it("warns about an empty password and asks again", function()
		for _, path in ipairs({ "/d/a", "/d/a.enc" }) do
			local outcome, log, conversions = flow(path, { entries = { "" } })
			local title = path == "/d/a" and ENC or DEC
			helpers.assert_eq(outcome, "cancelled", path)
			helpers.assert_eq(log[2], { "warning", title, "apps.encryptor.err_empty_password" }, path)
			helpers.assert_eq(conversions, {}, path)
		end
	end)

	helpers.it("converts nothing when a password dialog is canceled", function()
		for count, entries in ipairs({ {}, { "pw" } }) do
			local log, conversions, answers, asked = {}, {}, { entries[1] }, 0
			local convert = Core.convert
			Core.convert = function() conversions[#conversions + 1] = true return true end
			local ran, outcome = pcall(Core.process_file, "/d/a", {
				format = Core.load_format(), t = function(key) return key end,
				is_file = function() return true end, exists = function() return false end,
				dialogs = {
					entry = function() asked = asked + 1 return answers[asked] end,
					message = function(...) log[#log + 1] = { ... } end,
					question = function() return false end,
				},
			})
			Core.convert = convert
			helpers.assert_true(ran, tostring(outcome))
			helpers.assert_eq(outcome, "cancelled")
			helpers.assert_eq(asked, count)
			helpers.assert_eq(log, {})
			helpers.assert_eq(conversions, {})
		end
	end)

	helpers.it("warns about two different passwords and starts over", function()
		local outcome, log, conversions = flow("/d/a", { entries = { "one", "two", "pw", "pw" }, questions = { false } })
		helpers.assert_eq(outcome, "done")
		helpers.assert_eq(log[3], { "warning", ENC, "apps.encryptor.err_password_mismatch" })
		helpers.assert_eq(conversions[1][4], "pw")
	end)
end

local function outcome_cases()
	helpers.it("names the reason of each failure", function()
		local write = "\n\napps.encryptor.reason_cannot_write"
		for _, case in ipairs({
			{ "command_exited_nonzero", "" },
			{ "destination_is_folder", "\n\napps.encryptor.reason_destination_folder" },
			{ "open_failed", write }, { "rename_failed", write }, { "unreadable", write },
			{ "password_line_break", write }, { "cannot write /x: full", write },
		}) do
			local outcome, log = flow("/d/a", { entries = { "pw", "pw" }, failure = case[1] })
			helpers.assert_eq(outcome, "failed", case[1])
			helpers.assert_eq(log[3], { "error", ENC, "apps.encryptor.err_encrypt_failed" .. case[2] }, case[1])
		end
		local _, log = flow("/d/a.enc", { entries = { "pw" }, failure = "command_exited_nonzero" })
		helpers.assert_eq(log[2], { "error", DEC, "apps.encryptor.err_decrypt_failed" })
	end)

	helpers.it("says why a former container keeps its destination", function()
		local outcome, log = flow("/d/a.enc", { entries = { "pw" }, failure = "legacy_keeps_destination" })
		helpers.assert_eq(outcome, "failed")
		helpers.assert_eq(log[2], { "error", DEC, "apps.encryptor.err_legacy_keeps_destination\n\n/d/a" })
		helpers.assert_eq(#log, 2)
	end)

	helpers.it("asks for a file when none is given, and stops if that is canceled", function()
		local asked, processed = {}, {}
		local process = Core.process_file
		Core.process_file = function(path) processed[#processed + 1] = path return "done" end
		local function ports(chosen)
			return { t = function(key) return key end,
				dialogs = { file = function(title) asked[#asked + 1] = title return chosen end } }
		end
		local ran, err = pcall(function()
			helpers.assert_eq(Core.run({}, ports(nil)), {})
			helpers.assert_eq(processed, {})
			helpers.assert_eq(Core.run({}, ports("/d/chosen")), { "done" })
			helpers.assert_eq(Core.run({ "/d/1", "/d/2" }, ports("/never")), { "done", "done" })
		end)
		Core.process_file = process
		helpers.assert_true(ran, tostring(err))
		helpers.assert_eq(asked, { "apps.encryptor.lbl_file", "apps.encryptor.lbl_file" })
		helpers.assert_eq(processed, { "/d/chosen", "/d/1", "/d/2" })
	end)

	helpers.it("tells a file from a folder and an absent path from the disk itself", function()
		local pipe = assert(io.popen("mktemp -d"))
		local dir = pipe:read("*l")
		pipe:close()
		os.execute("mkdir " .. quote(dir .. "/folder") .. " " .. quote(dir .. "/a.enc"))
		assert(io.open(dir .. "/plain", "wb")):close()
		local log = {}
		local ports = {
			format = Core.load_format(), t = function(key) return key end,
			dialogs = {
				message = function(_, _, text) log[#log + 1] = text end,
				question = function(_, text) log[#log + 1] = text return false end,
				entry = function() log[#log + 1] = "password" end,
			},
		}
		local ran, err = pcall(function()
			helpers.assert_eq(Core.process_file(dir .. "/folder", ports), "failed")
			-- « a.enc », the destination of « a », is a folder: it exists all the same.
			assert(io.open(dir .. "/a", "wb")):close()
			helpers.assert_eq(Core.process_file(dir .. "/a", ports), "cancelled")
			helpers.assert_eq(Core.process_file(dir .. "/plain", ports), "cancelled")
		end)
		os.execute("rm -rf " .. quote(dir))
		helpers.assert_true(ran, tostring(err))
		helpers.assert_eq(log, { "apps.encryptor.err_file_missing\n\n" .. dir .. "/folder",
			"apps.encryptor.warn_overwrite\n\n" .. dir .. "/a.enc", "password" })
	end)
end

helpers.describe("Linux Encryptor dialog flow (encryptor-dialogs)", function()
	question_cases()
	password_cases()
	outcome_cases()
end)
