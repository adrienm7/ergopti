--- tests/unit/keyboard/engine/runtime_artifact_fetch/test_fetch_refusals.lua

--- ==============================================================================
--- MODULE: Owned Runtime Artifact Fetch Commands And Refusals
--- DESCRIPTION:
--- The exact commands a first fetch runs, with their deadlines, and what the
--- user and the log are told when any one of them fails: a stable reason and a
--- detail naming the command, its status and its error output.
--- ==============================================================================

local helpers = require("tests.helpers")
local Harness = require("tests.support.keyboard.runtime_ports_harness")
local AppDirs = require("core.fs._generated.app_dirs")

local MODULE = "keyboard.adapters.runtime.artifact_fetch"
local TAG = "remap.runtime_artifact_fetch"
local VERSION = "16.3.0-ergopti.1"
local HOME = "/Users/test/" .. AppDirs.macos.support_relative .. "/RemapRuntime/" .. VERSION
local FILE = "Runtime-" .. VERSION .. ".tar.gz"
local URL = "https://example.org/releases/" .. FILE
local DIGEST = string.rep("ab", 32)
local PARTIAL = HOME .. "/." .. FILE .. ".partial"
local STAGING = HOME .. "/.payload-staging"

--- A complete runtime pin.
local function pin()
	return { version = VERSION, file_name = FILE, source_url = URL, sha256 = DIGEST, size = 4096 }
end

--- The two listings of a well-formed artifact.
local function listings(Fetch)
	local names = { Fetch.HELPER .. "/" }
	local verbose = { "drwxr-xr-x 0 0 0 0 Jan 1 1970 " .. names[1] }
	for _, product in ipairs(Fetch.PRODUCTS) do
		names[#names + 1] = product
		verbose[#verbose + 1] = "-rwxr-xr-x 0 0 0 9 Jan 1 1970 " .. product
	end
	return table.concat(verbose, "\n") .. "\n", table.concat(names, "\n") .. "\n"
end

--- The name a step is overridden by: tar's three steps differ by their flags.
local function step_name(executable, args)
	local name = executable:match("[^/]+$")
	if name == "tar" then return name .. " " .. args[1] end
	if name == "mv" then return args[1] == STAGING and "mv payload" or "mv archive" end
	return name
end

--- Fetches once over a fake Mac.
--- @param overrides table|nil Answers by step name; `ports` replaces ports.
--- @param body function fn(outcome) with result, commands, lines, events, files.
local function fetch(overrides, body)
	overrides = overrides or {}
	Harness.with_module(MODULE, function(Fetch, lines)
		local verbose, names = listings(Fetch)
		local files = {}
		local answers = {
			stat = function() return 0, "4096\n" end,
			shasum = function() return 0, DIGEST .. "  file\n" end,
			["tar -tvzf"] = function() return 0, verbose end,
			["tar -tzf"] = function() return 0, names end,
			["tar -xzf"] = function()
				for _, product in ipairs(Fetch.PRODUCTS) do files[STAGING .. "/" .. product] = "" end
				return 0, ""
			end,
		}
		local exec, commands = Harness.runner(function(executable, args)
			local answer = overrides[step_name(executable, args)] or answers[step_name(executable, args)]
			if answer then return answer(files, Fetch) end
			return 0, "", ""
		end)
		local reporter, events = Harness.reporter()
		local ports = {
			exec = exec, progress = reporter,
			network_command = function(args) return "/usr/bin/curl", args end,
			exists = function(path) return files[path] ~= nil end,
			read = function(path) return files[path] end,
			write = function(path, content) files[path] = content; return true end,
			expand = function(path) return (path:gsub("^~", "/Users/test")) end,
		}
		for name, port in pairs(overrides.ports or {}) do ports[name] = port end
		local result
		Fetch.new(ports).ensure(pin(), function(...) result = { ... } end)
		body({ result = assert(result, "the fetch must settle"), commands = commands, lines = lines,
			events = events, files = files, Fetch = Fetch })
	end)
end





-- ===============================
-- ===============================
-- ======= 1/ The Commands =======
-- ===============================
-- ===============================

helpers.describe("owned runtime artifact fetch: the commands", function()
	helpers.it("runs exactly these commands with these deadlines", function()
		fetch(nil, function(outcome)
			helpers.assert_eq(outcome.result, { true, HOME .. "/payload" })
			helpers.assert_eq(Harness.vectors(outcome.commands), {
				{ "/bin/rm", { "-rf", PARTIAL, STAGING, HOME .. "/payload", HOME .. "/receipt" }, 60 },
				{ "/bin/mkdir", { "-p", STAGING }, 60 },
				{ "/usr/bin/curl", { "-L", "--fail", "--silent", "--show-error", "--proto", "=https",
					"--max-filesize", "4096", "--output", PARTIAL, URL }, 600 },
				{ "/usr/bin/stat", { "-f", "%z", PARTIAL }, 60 },
				{ "/usr/bin/shasum", { "-a", "256", PARTIAL }, 60 },
				{ "/usr/bin/tar", { "-tvzf", PARTIAL }, 60 },
				{ "/usr/bin/tar", { "-tzf", PARTIAL }, 60 },
				{ "/usr/bin/tar", { "-xzf", PARTIAL, "-C", STAGING }, 60 },
				{ "/bin/mv", { STAGING, HOME .. "/payload" }, 60 },
				{ "/bin/mv", { PARTIAL, HOME .. "/" .. FILE }, 60 },
			})
			helpers.assert_eq(outcome.files[HOME .. "/receipt"], DIGEST .. "\n")
		end)
	end)

	helpers.it("shows the download, the checks, then releases the session", function()
		fetch(nil, function(outcome)
			helpers.assert_eq(outcome.events, {
				{ "step", "download", { path = PARTIAL, bytes = 4096 } }, { "step", "verify" }, { "released" },
			})
			helpers.assert_eq(outcome.lines, {
				"start " .. TAG .. ": Fetching the owned runtime artifact " .. VERSION .. "…",
				"success " .. TAG .. ": Owned runtime artifact ready at " .. HOME .. "/payload.",
			})
		end)
	end)

	helpers.it("reads the digest line of an escaped name or in capitals", function()
		for _, line in ipairs({ "\\" .. DIGEST .. "  a\\nb\n", DIGEST:upper() .. "  file\n" }) do
			fetch({ shasum = function() return 0, line end }, function(outcome)
				helpers.assert_eq(outcome.result, { true, HOME .. "/payload" }, line)
			end)
		end
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Named Refusals =======
-- =================================
-- =================================

--- Asserts one refused fetch: its answer, its last command, its log line and what the user is shown.
local function assert_refused(overrides, reason, detail, last)
	fetch(overrides, function(outcome)
		helpers.assert_eq(outcome.result, { false, reason, detail })
		local command = outcome.commands[#outcome.commands]
		helpers.assert_eq(step_name(command.executable, command.args), last, detail)
		helpers.assert_eq(outcome.events[#outcome.events], { "failed", reason, detail })
		local line = "error " .. TAG .. ": Owned runtime artifact refused (" .. reason .. "): " .. detail
		if reason == "artifact_download_failed" then
			line = "warn " .. TAG .. ": Owned runtime artifact not downloaded (" .. reason .. "): " .. detail
		end
		helpers.assert_eq(outcome.lines[#outcome.lines], line)
		helpers.assert_nil(outcome.files[HOME .. "/receipt"], "a refused fetch leaves no receipt")
	end)
end

helpers.describe("owned runtime artifact fetch: a failed command", function()
	helpers.it("names the step, the command, its status and its error", function()
		local steps = {
			{ "rm", "artifact_store_failed", "the artifact folder could not be cleared" },
			{ "mkdir", "artifact_store_failed", "the artifact folder could not be created" },
			{ "curl", "artifact_download_failed", "the artifact could not be downloaded from " .. URL },
			{ "stat", "artifact_size_mismatch", "the download size could not be read" },
			{ "shasum", "artifact_digest_mismatch", "the download digest could not be computed" },
			{ "tar -tvzf", "artifact_members_refused", "the artifact could not be listed" },
			{ "tar -tzf", "artifact_members_refused", "the artifact could not be listed" },
			{ "tar -xzf", "artifact_extract_failed", "the artifact could not be extracted" },
			{ "mv payload", "artifact_store_failed", "the payload could not be put in place" },
			{ "mv archive", "artifact_store_failed", "the verified artifact could not be kept" },
		}
		for _, case in ipairs(steps) do
			assert_refused({ [case[1]] = function() return 1, "", "no: space \n\n" end }, case[2],
				case[3] .. " (" .. case[1]:match("^%S+") .. " status 1: no: space)", case[1])
		end
	end)

	helpers.it("reports a command that wrote no error, or never answered, by its status alone", function()
		assert_refused({ rm = function() return 2, "", "" end }, "artifact_store_failed",
			"the artifact folder could not be cleared (rm status 2)", "rm")
		assert_refused({ rm = function() return nil end }, "artifact_store_failed",
			"the artifact folder could not be cleared (rm status nil)", "rm")
	end)

	helpers.it("prefers the network route's own description of a failed download", function()
		local seen
		local ports = { network_command = function(args)
			return "/bin/sh", { "wrapped", args[#args] }, function(code, stderr)
				seen = { code, stderr }
				return "the proxy refused the connection"
			end
		end }
		assert_refused({ ports = ports, sh = function() return 7, "", "raw" end }, "artifact_download_failed",
			"the artifact could not be downloaded from " .. URL .. " (the proxy refused the connection)", "sh")
		helpers.assert_eq(seen, { 7, "raw" })
	end)

	helpers.it("falls back to the status when the route cannot describe the failure", function()
		local ports = { network_command = function(args) return "/bin/sh", args, function() return nil end end }
		assert_refused({ ports = ports, sh = function() return 7, "", "raw" end }, "artifact_download_failed",
			"the artifact could not be downloaded from " .. URL .. " (sh status 7: raw)", "sh")
	end)

	helpers.it("names a network route that is unavailable without running it", function()
		assert_refused({ ports = { network_command = function() return nil, "no proxy settings" end } },
			"artifact_download_failed", "the network route is unavailable: no proxy settings", "mkdir")
	end)
end)

helpers.describe("owned runtime artifact fetch: a download that is not the pin", function()
	helpers.it("names both sizes and both digests", function()
		local other = string.rep("cd", 32)
		assert_refused({ stat = function() return 0, "4095\n" end }, "artifact_size_mismatch",
			"the download has 4095 bytes, the pin says 4096", "stat")
		assert_refused({ stat = function() return 0 end }, "artifact_size_mismatch",
			"the download has nil bytes, the pin says 4096", "stat")
		assert_refused({ shasum = function() return 0, other .. "  file\n" end }, "artifact_digest_mismatch",
			"the download digest " .. other .. " is not the pinned " .. DIGEST, "shasum")
		assert_refused({ shasum = function() return 0, "" end }, "artifact_digest_mismatch",
			"the download digest nil is not the pinned " .. DIGEST, "shasum")
	end)

	helpers.it("names the refused member before extracting anything", function()
		assert_refused({ ["tar -tzf"] = function() return 0, "/etc/passwd\n" end }, "artifact_members_refused",
			"the artifact holds a refused member: /etc/passwd", "tar -tzf")
		assert_refused({ ["tar -tvzf"] = function() return 0 end }, "artifact_members_refused",
			"the artifact holds a refused member: listing counts differ", "tar -tzf")
	end)

	helpers.it("names the product an extraction left out", function()
		local products
		fetch(nil, function(outcome) products = outcome.Fetch.PRODUCTS end)
		for missing, product in ipairs(products) do
			assert_refused({ ["tar -xzf"] = function(files)
				for index, other in ipairs(products) do
					if index ~= missing then files[STAGING .. "/" .. other] = "" end
				end
				return 0, ""
			end }, "artifact_extract_failed", "the extracted payload lacks " .. product, "tar -xzf")
		end
	end)

	helpers.it("does not call a payload ready when its receipt cannot be written", function()
		assert_refused({ ports = { write = function() return false end } }, "artifact_store_failed",
			"the artifact receipt could not be written", "mv archive")
	end)
end)
