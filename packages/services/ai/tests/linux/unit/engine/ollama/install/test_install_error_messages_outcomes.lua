--- tests/unit/ai/engine/ollama/install/test_install_error_messages_outcomes.lua

--- ==============================================================================
--- MODULE: Managed Ollama Install Error Message Outcomes (Linux)
--- DESCRIPTION:
--- Checks the message, class and level each failed result shows when one of its
--- fields is missing or malformed, that an unreadable data file raises with its
--- cause, and that a refused network receipt is logged and proves nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.ollama.install_error_messages"
local GENERIC = "ollama.runtime_repair_failed"
local Messages = helpers.fresh_module(MODULE)

local function pack(...) return { n = select("#", ...), ... } end

--- A receipt of curl that found no host.
local function offline_receipt()
	return { stage = "connect", backend = "curl", failure_provenance = "verified", curl_exit = 6, http_status = 0,
		proxy_mode = "direct", tls_verification = "enforced" }
end

--- Runs a body with some loaded modules replaced.
--- @param doubles table Module name to double.
--- @param body function
local function with_doubles(doubles, body)
	local names = {}
	for name in pairs(doubles) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	for name, double in pairs(doubles) do package.loaded[name] = double end
	local ok, err = pcall(body)
	restore()
	if not ok then error(err, 0) end
end

helpers.describe("Managed Ollama install error message outcomes", function()
	helpers.it("(install-message-outcomes) a result without install evidence shows the generic message", function()
		for _, result in pairs({ 7, {}, { install_failure = 7 }, { error = "install_disk_full" } }) do
			helpers.assert_eq(pack(Messages.for_result(result)), { n = 2, GENERIC, nil })
		end
		helpers.assert_eq(pack(Messages.for_result(nil)), { n = 2, GENERIC, nil })
		helpers.assert_eq(pack(Messages.for_result({ install_failure = "nothing known" })),
			{ n = 2, "ollama.install_error.unknown", "unknown" })
	end)

	helpers.it("(install-message-outcomes) the installer's reason and detail are both evidence", function()
		for _, result in pairs({ 7, {}, { error = 7 }, { error = "" }, { detail = "no space left" } }) do
			helpers.assert_eq(pack(Messages.for_installer(result)), { n = 2, GENERIC, nil })
		end
		for _, case in ipairs({
			{ { error = "archive_checksum_mismatch" }, "checksum" },
			{ { error = "archive_checksum_mismatch", detail = "" }, "checksum" },
			{ { error = "archive_checksum_mismatch", detail = 7 }, "checksum" },
			{ { error = "archive_extraction_failed", detail = "tar: Permission denied" }, "permission" },
			-- The needle ends with a blank, so the two parts must be separated.
			{ { error = "win32=5", detail = "x" }, "permission" },
			{ { error = "win32=5", detail = "" }, "unknown" },
		}) do
			helpers.assert_eq(pack(Messages.for_installer(case[1])), { n = 2, "ollama.install_error." .. case[2], case[2] })
		end
	end)

	helpers.it("(install-message-outcomes) an unreadable data file raises with the reader's reason", function()
		with_doubles({ ["core.text.engine.toml_codec.writer"] = { read_classified = function() return "{}", "too_large" end } }, function()
			local ok, err = pcall(helpers.fresh_module(MODULE).classifier)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "unreadable: too_large")
		end)
	end)

	helpers.it("(install-message-outcomes) no receipt is no report, whatever holds its place", function()
		for _, result in pairs({ 7, {}, { failure_receipt = 7 }, { failure_receipt = {} } }) do
			helpers.assert_eq(pack(Messages.network_report(result)), { n = 1 })
		end
		helpers.assert_eq(pack(Messages.network_report(nil)), { n = 1 })
	end)

	helpers.it("(install-message-outcomes) the network contract is read once", function()
		local reads, FileSystem = 0, require("core.fs.adapters.file_system")
		local counting = setmetatable({ read = function(...) reads = reads + 1; return FileSystem.read(...) end }, { __index = FileSystem })
		with_doubles({ ["core.fs.adapters.file_system"] = counting }, function()
			local fresh = helpers.fresh_module(MODULE)
			for _ = 1, 3 do
				helpers.assert_eq(fresh.network_report({ failure_receipt = offline_receipt() }).cause, "unreachable")
			end
			helpers.assert_eq(reads, 1)
		end)
	end)

	helpers.it("(install-message-outcomes) a notice joins the install class and the network cause", function()
		local logged = {}
		local logger = { error = function(...) logged[#logged + 1] = pack(...) end }
		local failure = "archive_download_failed curl: (6)"
		helpers.assert_eq(Messages.repair_notice({ install_failure = failure, failure_receipt = offline_receipt() }, logger, "tag"),
			{ key = "ollama.install_error.network", class = "network", cause = "unreachable", level = "info" })
		local certificate = offline_receipt()
		certificate.stage, certificate.curl_exit = "tls", 60
		local notice = Messages.repair_notice({ install_failure = failure, failure_receipt = certificate }, logger, "tag")
		helpers.assert_eq(notice.level, "error")
		helpers.assert_eq(notice.class, "network")
		helpers.assert_eq(notice.cause, Messages.network_report({ failure_receipt = certificate }).cause)
		helpers.assert_true(notice.cause ~= "none")
		helpers.assert_eq(Messages.repair_notice({ error = "runtime_service_unavailable" }, logger, "tag"),
			{ key = GENERIC, cause = "none", level = "error" })
		helpers.assert_eq(logged, {}, "nothing was refused")
	end)
end)

helpers.describe("Managed Ollama install error message outcomes: unclassified receipts", function()
	helpers.it("(install-message-outcomes) a receipt that cannot be classified is logged and proves no network cause", function()
		local logged = {}
		local logger = { error = function(...) logged[#logged + 1] = pack(...) end }
		with_doubles({ ["core.fs.adapters.file_system"] = { read = function() return nil end } }, function()
			helpers.assert_eq(helpers.fresh_module(MODULE).repair_notice(
				{ failure_receipt = offline_receipt(), install_failure = "install_disk_full" }, logger, "tag"),
				{ key = "ollama.install_error.disk_full", class = "disk_full", cause = "none", level = "error" })
		end)
		helpers.assert_eq(#logged, 1)
		helpers.assert_eq({ logged[1][1], logged[1][2] }, { "tag", "The Ollama install failure receipt could not be classified: %s." })
		helpers.assert_contains(logged[1][3], "managed network policy is unreadable", "the cause is kept")
	end)

	helpers.it("(install-message-outcomes) a pull class names its key, class and level in that order", function()
		helpers.assert_eq(pack(Messages.for_pull("no_space")), { n = 3, "ollama.pull_error.disk_full", "disk_full", "error" })
		helpers.assert_eq(pack(Messages.for_pull("dns")), { n = 3, "ollama.pull_error.offline", "offline", "info" })
		helpers.assert_eq(pack(Messages.for_pull("interrupted")), { n = 3 })
	end)
end)
