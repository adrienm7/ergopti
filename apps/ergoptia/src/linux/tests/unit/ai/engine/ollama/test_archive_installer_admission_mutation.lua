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

local World = require("tests.support.ai.ollama_installer_world")
local world, answered, refused = World.world, World.answered, World.refused
local fixture = World.fixture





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
end)

helpers.describe("archive installer ports", function()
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
end)

helpers.describe("archive installer refused steps", function()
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
