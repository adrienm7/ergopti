--- tests/unit/ai/engine/ollama/test_archive_installer_admission_mutation.lua

--- ==============================================================================
--- MODULE: Archive Installer Admission And Refusals
--- DESCRIPTION:
--- What the archive installer refuses before any dispatch, what each failed step
--- reports, what every native command is given and who hears the outcome.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.load_module("ai.engine.ollama.archive_installer")
local fixture = helpers.load_module("tests.support.ai.ollama_archive_fixture")

--- @return table f A fixture whose sources and installer are fresh.
local function world(change)
	local f = fixture()
	if change then change(f) end
	f.operation = f.start()
	return f
end

--- @return table f A transaction whose step at `index` delivered `result` and retired.
local function answered(index, result, change)
	local f = world(change)
	if index > 1 then f.through(index - 1) end
	f.calls[index].deliver(result)
	f.calls[index].retire()
	return f
end

--- Asserts a refusal that dispatched nothing and left nothing to retire.
local function refused(f, reason)
	helpers.assert_eq(f.operation.result.ok, false)
	helpers.assert_eq(f.operation.result.error, reason)
	helpers.assert_eq(f.operation.started, false)
	helpers.assert_eq(f.operation:is_settled(), true)
	helpers.assert_eq(#f.calls, 0)
end





-- ================================
-- ================================
-- ======= 1/ Admission ===========
-- ================================
-- ================================

--- @return function change Replaces one field of the asset.
local function asset(field, value)
	return function(f) f.options.asset[field] = value end
end

--- @return function change Replaces one option.
local function option(field, value)
	return function(f) f.options[field] = value end
end

helpers.describe("archive installer admission", function()
	local rows = {
		{ "a source that is no function", option("authorized", "yes") },
		{ "no consent", option("explicit_consent", "yes") },
		{ "no asset", function(f) f.options.asset = "x" end },
		{ "an address that is no text", asset("url", 5) },
		{ "a foreign address", asset("url", "https://example.org/x") },
		{ "a version that is no text", asset("version", 5) },
		{ "a short version", function(f)
			f.options.asset.version = "1.2"
			f.options.asset.url = "https://github.com/ollama/ollama/releases/download/v1.2/ollama-linux-amd64.tar.zst"
		end },
		{ "a name that is no text", asset("name", 5) },
		{ "another archive name", function(f)
			f.options.asset.name = "x.tar.zst"
			f.options.asset.url = "https://github.com/ollama/ollama/releases/download/v0.40.6/x.tar.zst"
		end },
		{ "a digest that is no text", asset("sha256", 5) },
		{ "a short digest", asset("sha256", ("a"):rep(63)) },
		{ "a digest that is no hexadecimal", asset("sha256", ("g"):rep(64)) },
		{ "a size that is no number", asset("bytes", "5") },
		{ "an empty archive", asset("bytes", 0) },
		{ "a fraction of a byte", asset("bytes", 1.5) },
		{ "a timeout that is no number", option("timeout_ms", "5") },
		{ "no time", option("timeout_ms", 0) },
		{ "a fraction of a millisecond", option("timeout_ms", 1.5) },
		{ "a helper timeout that is no number", option("helper_timeout_ms", "5") },
		{ "no helper time", option("helper_timeout_ms", 0) },
		{ "a fractional helper time", option("helper_timeout_ms", 1.5) },
	}
	for _, row in ipairs(rows) do
		helpers.it("refuses " .. row[1], function()
			refused(world(row[2]), "install_admission_invalid")
		end)
	end

	helpers.it("admits the smallest sizes and times", function()
		local f = world(function(w)
			w.options.asset.bytes, w.options.timeout_ms, w.options.helper_timeout_ms = 1, 1, 1
		end)
		helpers.assert_eq(f.operation.started, true)
		helpers.assert_eq(#f.calls, 1)
		f.operation:cancel()
		f.calls[1].retire()
	end)

	helpers.it("refuses ports, options or a callback of the wrong kind", function()
		local Installer = require("ai.engine.ollama.archive_installer")
		local f = fixture()
		local heard = {}
		local function hear(result) heard[#heard + 1] = result.error end
		for _, operation in ipairs({
			Installer.start("x", f.options, hear),
			Installer.start(f.ports, "x", hear),
			Installer.start(f.ports, f.options, "x"),
		}) do
			helpers.assert_eq(operation.result.error, "install_admission_invalid")
			helpers.assert_eq(operation:is_settled(), true)
		end
		helpers.assert_eq(heard, { "install_admission_invalid" })
	end)

	local ports = {
		{ "files that are no table", function(f) f.ports.files = "x" end },
		{ "files without a directory", function(f) f.files.directory = nil end },
		{ "a process port that is no table", function(f) f.ports.process = "x" end },
		{ "no process start", function(f) f.ports.process = {} end },
		{ "an HTTP port that is no table", function(f) f.ports.http = "x" end },
		{ "no owned request", function(f) f.ports.http = {} end },
	}
	for _, row in ipairs(ports) do
		helpers.it("refuses " .. row[1], function()
			local f = world(row[2])
			refused(f, "install_port_unavailable")
			helpers.assert_eq(f.operation.result.installed, false)
			helpers.assert_eq(f.cleanup_count, 0)
		end)
	end

	for _, name in ipairs({ "publish_command", "admit_publication", "cleanup", "prepare", "admit_size", "hash_command",
		"admit_checksum", "extract_command", "admit_extraction" }) do
		helpers.it("refuses files without " .. name, function()
			local f = world(function(w) w.files[name] = nil end)
			refused(f, "install_file_port_unavailable")
			helpers.assert_eq(f.cleanup_count, 0)
		end)
	end

	helpers.it("says the directory is busy", function()
		local f = world()
		local second = f.start()
		helpers.assert_eq(second.result.error, "install_owner_busy")
		f.operation:cancel()
		f.calls[1].retire()
	end)

	helpers.it("starts nothing for a withdrawn source and tells nobody", function()
		local f = world(function(w) w.current = false end)
		refused(f, "install_source_stale")
		helpers.assert_eq(#f.completions, 0)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Failed Steps ==========
-- ==================================
-- ==================================

helpers.describe("archive installer steps", function()
	local prerequisites = {
		{ "sha256sum", "--help", { "--zero" } },
		{ "tar", "--version", { "GNU tar" } },
		{ "tar", "--help", { "--zstd", "--no-same-owner", "--no-same-permissions" } },
		{ "mv", "--help", { "--no-clobber", "--no-target-directory" } },
		{ "zstd", "--version", { "Zstandard CLI" } },
	}
	for index, prerequisite in ipairs(prerequisites) do
		helpers.it("asks " .. prerequisite[1] .. " " .. prerequisite[2] .. " for every option it needs", function()
			local all = prerequisite[3]
			for missing = 1, #all do
				local present = {}
				for position, fragment in ipairs(all) do
					if position ~= missing then present[#present + 1] = fragment end
				end
				local f = answered(index, { ok = true, exit_code = 0, stdout = table.concat(present, " ") })
				helpers.assert_eq(f.operation.result.error, "install_prerequisite_unsupported")
				helpers.assert_eq(#f.calls, index)
			end
			local f = world()
			if index > 1 then f.through(index - 1) end
			local call = f.calls[index]
			helpers.assert_eq(call.program, prerequisite[1])
			helpers.assert_eq(call.args, { prerequisite[2] })
			helpers.assert_eq(call.options.timeout_ms, 10000)
			helpers.assert_eq(call.options.authorized(), true)
			helpers.assert_eq(call.options.max_output_bytes,
				require("ai.engine.policy.process_limits").defaults().max_output_bytes)
			f.operation:cancel()
			call.retire()
		end)
	end

	helpers.it("needs a successful text answer from a prerequisite", function()
		local stdout = "GNU coreutils --zero"
		for _, result in ipairs({
			"x",
			{ ok = false, exit_code = 0, stdout = stdout },
			{ ok = true, exit_code = 1, stdout = stdout },
			{ ok = true, exit_code = 0 },
		}) do
			local f = answered(1, result)
			helpers.assert_eq(f.operation.result.error, "install_prerequisite_unavailable")
		end
	end)

	helpers.it("keeps the native text of a failed transfer", function()
		local receipt = { curl_exit = 6 }
		local f = answered(6, { ok = false, status = 200, error = "no route", stderr = "curl: (6)",
			failure_receipt = receipt })
		helpers.assert_eq(f.operation.result.error, "archive_download_failed")
		helpers.assert_eq(f.operation.result.detail, "no route curl: (6) curl_exit=6")
		helpers.assert_eq(f.operation.result.failure_receipt == receipt, true)
	end)

	local silent = {
		{ "an HTTP status", { ok = true, status = 404, error = "", stderr = 5 } },
		{ "a receipt without a curl exit", { ok = false, status = 200, failure_receipt = { curl_exit = "6" } } },
		{ "a result that is no table", "x" },
	}
	for _, row in ipairs(silent) do
		helpers.it("invents no detail from " .. row[1], function()
			local f = answered(6, row[2])
			helpers.assert_eq(f.operation.result.error, "archive_download_failed")
			helpers.assert_eq(f.operation.result.detail, nil)
		end)
	end

	helpers.it("keeps the reason and text of a refused extraction", function()
		local f = answered(8, { ok = false, stderr = "disk full" }, function(w)
			w.files.admit_extraction = function() return false, "archive_extraction_refused" end
		end)
		helpers.assert_eq(f.operation.result.error, "archive_extraction_refused")
		helpers.assert_eq(f.operation.result.detail, "disk full")
	end)

	helpers.it("names a refused step that gives no reason", function()
		local f = answered(7, nil, function(w) w.files.admit_checksum = function() return false end end)
		helpers.assert_eq(f.operation.result.error, "install_receipt_refused")
		local raising = answered(7, nil, function(w) w.files.admit_checksum = function() error("boom") end end)
		helpers.assert_eq(raising.operation.result.error, "install_receipt_refused")
		helpers.assert_eq(raising.operation.result.detail, nil)
	end)

	local commands = {
		{ "staging", "prepare", 5 },
		{ "the hash command", "hash_command", 6 },
		{ "the extraction command", "extract_command", 7 },
		{ "the publication command", "publish_command", 8 },
	}
	for _, row in ipairs(commands) do
		helpers.it("reports why " .. row[1] .. " is refused", function()
			local f = world(function(w) w.files[row[2]] = function() return nil, "no_room" end end)
			f.through(row[3])
			helpers.assert_eq(f.operation.result.error, "no_room")
			helpers.assert_eq(f.operation:is_settled(), true)
			helpers.assert_eq(#f.calls, row[3])
		end)
	end

	helpers.it("downloads nothing for a source withdrawn while staging", function()
		local f = world(function(w)
			w.files.prepare = function()
				w.current = false
				return { archive = "/a" }
			end
		end)
		f.through(5)
		helpers.assert_eq(f.operation.result.error, "install_source_stale")
		helpers.assert_eq(#f.calls, 5)
	end)

	helpers.it("refuses a dispatch that owns nothing and gives no reason", function()
		local f = world(function(w) w.files.prepare = function() return nil end end)
		f.through(5)
		helpers.assert_eq(f.operation.result.error, "install_dispatch_refused")
		helpers.assert_eq(f.operation:is_settled(), true)
	end)
end)





-- =================================
-- =================================
-- ======= 3/ Capabilities =========
-- =================================
-- =================================

--- @param capability any What the process port answers.
--- @return table f
local function dispatching(capability)
	return world(function(w) w.ports.process.start = function() return capability end end)
end

--- @return table capability A well-formed native owner that never retires.
local function live()
	return { started = true, cancels = 0, cancel = function(self) self.cancels = self.cancels + 1 end,
		is_settled = function() return false end, on_settled = function() return true end }
end

helpers.describe("archive installer capabilities", function()
	for _, name in ipairs({ "cancel", "is_settled", "on_settled" }) do
		helpers.it("retains the debt of an owner without " .. name, function()
			local capability = live()
			capability[name] = nil
			local f = dispatching(capability)
			helpers.assert_eq(f.operation.result.error, "install_capability_malformed")
			helpers.assert_eq(f.operation.cleanup_error, "install_malformed_capability_debt")
			helpers.assert_eq(f.operation:is_settled(), false)
		end)
	end

	for label, listener in pairs({ refused = function() return false end, raising = function() error("x") end }) do
		helpers.it("cancels an owner whose settlement listener is " .. label, function()
			local capability = live()
			capability.on_settled = listener
			local f = dispatching(capability)
			helpers.assert_eq(f.operation.result.error, "install_settlement_listener_refused")
			helpers.assert_eq(f.operation.cleanup_error, "install_settlement_listener_refused")
			helpers.assert_eq(capability.cancels > 0, true)
		end)
	end

	helpers.it("waits for the running owner after a cancellation and cancels it again on demand", function()
		local capability = live()
		local f = dispatching(capability)
		helpers.assert_eq(f.operation:cancel(), false)
		local once = capability.cancels
		helpers.assert_eq(once > 0, true)
		helpers.assert_eq(f.operation:cancel(), false)
		helpers.assert_eq(capability.cancels, once + 1)
		helpers.assert_eq(f.operation.result.error, "cancelled")
		capability.is_settled = function() return true end
		helpers.assert_eq(f.operation:cancel(), true)
	end)

	helpers.it("keeps the unknown debt of a raising dispatch", function()
		local f = world(function(w) w.ports.process.start = function() error("x") end end)
		helpers.assert_eq(f.operation.result.error, "install_dispatch_exception")
		helpers.assert_eq(f.operation.cleanup_error, "install_unknown_dispatch_debt")
		helpers.assert_eq(f.operation:is_settled(), false)
	end)

	helpers.it("completes once when every step answers inside its own dispatch", function()
		local f = fixture()
		local programs = {}
		local outputs = { "--zero", "GNU tar", "--zstd --no-same-owner --no-same-permissions",
			"--no-clobber --no-target-directory", "Zstandard CLI" }
		local function answer(program, done)
			programs[#programs + 1] = program
			done({ ok = true, exit_code = 0, status = 200, stdout = outputs[#programs] or "" })
			return { started = true, cancel = function() end, is_settled = function() return true end,
				on_settled = function(_, listener) listener() return true end }
		end
		f.ports.process.start = function(program, _, _, done) return answer(program, done) end
		f.ports.http.get_owned = function(_, _, _, done) return answer("HTTP", done) end
		local operation = f.start()
		helpers.assert_eq(operation.result.ok, true)
		helpers.assert_eq(operation:is_settled(), true)
		helpers.assert_eq(#programs, 9)
		helpers.assert_eq(#f.completions, 1)
		helpers.assert_eq(f.cleanup_count, 1)
	end)
end)





-- ==============================
-- ==============================
-- ======= 4/ Who Hears =========
-- ==============================
-- ==============================

helpers.describe("archive installer listeners", function()
	helpers.it("tells each listener once, at settlement or at once afterwards", function()
		local f = world()
		local heard = {}
		helpers.assert_eq(f.operation:on_settled("x"), false)
		helpers.assert_eq(f.operation:on_settled(function() heard[#heard + 1] = "early" end), true)
		helpers.assert_eq(#heard, 0)
		f.through(9)
		helpers.assert_eq(heard, { "early" })
		helpers.assert_eq(f.operation:on_settled(function() heard[#heard + 1] = "late" end), true)
		helpers.assert_eq(heard, { "early", "late" })
		helpers.assert_eq(f.operation:cancel(), true)
		helpers.assert_eq(heard, { "early", "late" })
		helpers.assert_eq(#f.completions, 1)
		helpers.assert_eq(f.cleanup_count, 1)
	end)

	helpers.it("frees the directory only once it settled", function()
		local f = world()
		f.through(9)
		local again = f.start()
		helpers.assert_eq(again.started, true)
		again:cancel()
		f.calls[#f.calls].retire()
	end)

	helpers.it("clears the cleanup debt once the files are retired", function()
		local f = world(function(w) w.cleanup_ok = false end)
		f.through(9)
		helpers.assert_eq(f.operation.cleanup_error, "install_file_cleanup_refused")
		f.cleanup_ok = true
		helpers.assert_eq(f.operation:cancel(), true)
		helpers.assert_eq(f.operation.cleanup_error, nil)
	end)

	helpers.it("retains a transaction whose publication state cannot be read", function()
		local f = world(function(w)
			w.files.published = nil
			setmetatable(w.files, { __index = function(_, key)
				if key == "published" then error("x") end
			end })
			w.files.admit_publication = function() return true end
		end)
		f.through(9)
		helpers.assert_eq(f.operation.cleanup_error, "install_unknown_retirement_debt")
	end)

	helpers.it("survives a listener that asks to cancel while it is told", function()
		local f = world()
		local answers = {}
		f.operation:on_settled(function() answers[#answers + 1] = f.operation:cancel() end)
		f.through(9)
		helpers.assert_eq(answers, { true })
		helpers.assert_eq(f.cleanup_count, 1)
	end)

	helpers.it("feeds the progress observer only numbers, and raises its failure", function()
		local f = world(function(w) w.options.on_progress = "x" end)
		f.through(5)
		-- An observer that is no function is never called
		f.calls[6].options.on_progress(7)
		f.operation:cancel()
		f.calls[6].retire()
		local told = {}
		local g = world(function(w)
			w.options.on_progress = function(bytes)
				told[#told + 1] = bytes
				error("window closed")
			end
		end)
		g.through(5)
		g.calls[6].options.on_progress("x")
		helpers.assert_eq(#told, 0)
		local ok, reason = pcall(g.calls[6].options.on_progress, 7)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(reason:match("install progress observer raised: .*window closed") ~= nil, true)
		g.operation:cancel()
		g.calls[6].retire()
	end)
end)





-- ================================
-- ================================
-- ======= 5/ Withdrawals =========
-- ================================
-- ================================

helpers.describe("archive installer withdrawals", function()
	for allowed = 1, 2 do
		helpers.it("dispatches nothing once the source answered " .. allowed .. " times only", function()
			local asked = 0
			local f = world(function(w)
				w.options.authorized = function()
					asked = asked + 1
					return asked <= allowed
				end
			end)
			helpers.assert_eq(f.operation.result.error, "install_source_stale")
			helpers.assert_eq(f.operation.started, true)
			helpers.assert_eq(f.operation:is_settled(), true)
			helpers.assert_eq(#f.calls, 0)
		end)
	end

	helpers.it("admits no receipt for a withdrawn source", function()
		local f = world()
		f.through(5)
		f.current = false
		f.calls[6].deliver()
		f.calls[6].retire()
		helpers.assert_eq(f.last_size_asset, nil)
	end)

	helpers.it("stops asking the source once the transaction ended", function()
		local asked = 0
		local f = world(function(w)
			w.options.authorized = function() asked = asked + 1 return true end
		end)
		local authorized = f.calls[1].options.authorized
		f.calls[1].deliver({ ok = false })
		f.calls[1].retire()
		local before = asked
		helpers.assert_eq(authorized(), false)
		helpers.assert_eq(asked, before)
	end)

	helpers.it("keeps its first reason when cancelled after it failed", function()
		local f = world(function(w) w.cleanup_ok = false end)
		f.through(5)
		f.calls[6].deliver({ ok = false })
		f.calls[6].retire()
		f.cleanup_ok = true
		helpers.assert_eq(f.operation:cancel(), true)
		helpers.assert_eq(f.operation.result.error, "archive_download_failed")
	end)

	helpers.it("leaves the reservation of the running transaction to it", function()
		local f = world()
		helpers.assert_eq(f.start().result.error, "install_owner_busy")
		helpers.assert_eq(f.start().result.error, "install_owner_busy")
		f.operation:cancel()
		f.calls[1].retire()
	end)

	helpers.it("retires once when the files ask to cancel while retiring", function()
		local f = world(function(w) w.cleanup_ok = false end)
		f.through(9)
		local cleanups = 0
		f.files.cleanup = function()
			cleanups = cleanups + 1
			if cleanups == 1 then f.operation:cancel() end
			return false
		end
		f.operation:cancel()
		helpers.assert_eq(cleanups, 1)
	end)

	helpers.it("continues on a receipt delivered after its owner retired", function()
		local f = world()
		local first = f.calls[1]
		first.retired = true
		first.deliver()
		helpers.assert_eq(#f.calls, 2)
		f.operation:cancel()
		f.calls[2].retire()
	end)

	helpers.it("keeps the debt of a transfer that answers no owner", function()
		local f = world(function(w) w.ports.http.get_owned = function() return nil end end)
		f.through(5)
		helpers.assert_eq(f.operation.result.error, "install_capability_malformed")
		helpers.assert_eq(f.operation:is_settled(), false)
	end)

	helpers.it("runs one pass of the steps when every owner is settled as it is observed", function()
		local f = fixture()
		f.cleanup_ok = false
		local outputs = { "--zero", "GNU tar", "--zstd --no-same-owner --no-same-permissions",
			"--no-clobber --no-target-directory", "Zstandard CLI" }
		local dispatched = 0
		local function answer(done)
			dispatched = dispatched + 1
			done({ ok = true, exit_code = 0, status = 200, stdout = outputs[dispatched] or "" })
			return { started = true, cancel = function() end, is_settled = function() return true end,
				on_settled = function(_, listener) listener() return true end }
		end
		f.ports.process.start = function(_, _, _, done) return answer(done) end
		f.ports.http.get_owned = function(_, _, _, done) return answer(done) end
		f.start()
		helpers.assert_eq(dispatched, 9)
		-- The end of the steps retires, then the loop retries the refused cleanup once
		helpers.assert_eq(f.cleanup_count, 2)
	end)

	helpers.it("stops on one withdrawn answer at a step's retirement", function()
		local withdraw = false
		local f = world(function(w)
			w.options.authorized = function()
				if not withdraw then return true end
				withdraw = false
				return false
			end
		end)
		f.calls[1].deliver()
		withdraw = true
		f.calls[1].retire()
		helpers.assert_eq(f.operation.result.error, "install_source_stale")
		helpers.assert_eq(#f.calls, 1)
	end)

	helpers.it("keeps the cancellation as its reason when the cancelling step then refuses", function()
		local f = world()
		f.files.publish_command = function()
			f.operation:cancel()
			return nil, "no_room"
		end
		f.through(8)
		helpers.assert_eq(f.operation.result.error, "cancelled")
	end)
end)
