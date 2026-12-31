--- tests/unit/keyboard/engine/runtime_artifact_fetch/test_fetch_admission.lua

--- ==============================================================================
--- MODULE: Owned Runtime Artifact Fetch Admission
--- DESCRIPTION:
--- What the fetch accepts before it runs anything: a complete pin, complete
--- ports and one pin at a time; the listing it calls closed; the kept payload it
--- reuses; and how it settles the callers that wait for it.
--- ==============================================================================

local helpers = require("tests.helpers")
local APP_NAME = require("core.text._generated.identifiers").app.name
local Harness = require("tests.support.keyboard.runtime_ports_harness")
local AppDirs = require("core.fs._generated.app_dirs")

local MODULE = "keyboard.adapters.runtime.artifact_fetch"
local TAG = "remap.runtime_artifact_fetch"
local HOME = "/Users/test/" .. AppDirs.macos.support_relative .. "/RemapRuntime/1.2.3"
local DIGEST = string.rep("ab", 32)

--- A complete runtime pin with some fields replaced.
--- @param changes table|nil Replacements; the value `false` removes the field.
local function pin(changes)
	local candidate = { version = "1.2.3", file_name = "runtime-1.tar.gz",
		source_url = "https://example.org/r/runtime-1.tar.gz", sha256 = DIGEST, size = 4096 }
	for key, value in pairs(changes or {}) do candidate[key] = value or nil end
	return candidate
end

--- A fetcher whose every command is held, over the given files.
--- @param Fetch table Module under test.
--- @param files table|nil Contents by path.
--- @param progress table|nil Progress reporter.
--- @return table fetcher, table commands
local function held_fetcher(Fetch, files, progress)
	files = files or {}
	local exec, commands = Harness.runner(function() return "hold" end)
	return Fetch.new({
		exec = exec, progress = progress,
		network_command = function(args) return "/usr/bin/curl", args end,
		exists = function(path) return files[path] ~= nil end,
		read = function(path) return files[path] end,
		write = function() return true end,
		expand = function(path) return (path:gsub("^~", "/Users/test")) end,
	}), commands
end

--- A callback that records its answers.
local function recorder()
	local answers = {}
	return function(...) answers[#answers + 1] = { ... } end, answers
end

--- Every file of a kept payload.
local function kept_files(Fetch)
	local files = { [HOME .. "/receipt"] = DIGEST .. "\n" }
	for _, product in ipairs(Fetch.PRODUCTS) do files[HOME .. "/payload/" .. product] = "" end
	return files
end





-- ================================
-- ================================
-- ======= 1/ Pin And Ports =======
-- ================================
-- ================================

helpers.describe("owned runtime artifact fetch: the pin", function()
	helpers.it("refuses each missing or malformed field before any command", function()
		local url = "https://example.org/r/runtime-1.tar.gz"
		local cases = {
			{ version = false }, { file_name = false }, { source_url = false }, { sha256 = false }, { size = false },
			{ version = "latest" }, { version = 1 },
			{ file_name = 5 }, { file_name = "../r", source_url = "https://example.org/../r" },
			{ source_url = 5 }, { source_url = "http://example.org/r/runtime-1.tar.gz" }, { source_url = url .. "?x" },
			{ source_url = "https://example.org/r/runtime-1xtar.gz" },
			{ sha256 = 5 }, { sha256 = DIGEST .. "a" }, { sha256 = string.rep("a", 63) }, { sha256 = string.rep("zz", 32) },
			{ size = 0 }, { size = -1 }, { size = 1.5 }, { size = "4096" },
		}
		Harness.with_module(MODULE, function(Fetch)
			local fetcher, commands = held_fetcher(Fetch)
			for index = 1, #cases + 1 do
				local answer, answers = recorder()
				local candidate = nil
				if cases[index] then candidate = pin(cases[index]) end
				fetcher.ensure(candidate, answer)
				helpers.assert_eq(answers, { { false, "artifact_unpinned",
					"the runtime artifact is not pinned in the manifest" } }, "case " .. index)
				helpers.assert_nil(fetcher.payload_for(candidate))
			end
			helpers.assert_eq(#commands, 0)
		end)
	end)

	helpers.it("accepts a one-byte artifact", function()
		Harness.with_module(MODULE, function(Fetch)
			local fetcher, commands = held_fetcher(Fetch)
			local answer, answers = recorder()
			fetcher.ensure(pin({ size = 1 }), answer)
			helpers.assert_eq(#commands, 1)
			helpers.assert_eq(answers, {})
		end)
	end)
end)

helpers.describe("owned runtime artifact fetch: the ports", function()
	helpers.it("names each missing port, a broken reporter and a missing callback", function()
		Harness.with_module(MODULE, function(Fetch)
			Harness.assert_raises("Missing artifact fetch ports", Fetch.new, nil)
			local names = { "exec", "network_command", "exists", "read", "write", "expand" }
			for _, missing in ipairs(names) do
				local ports = {}
				for _, name in ipairs(names) do ports[name] = name ~= missing and function() end or nil end
				Harness.assert_raises("Missing artifact fetch port: " .. missing, Fetch.new, ports)
			end
			Harness.assert_raises("Invalid artifact fetch port: progress", held_fetcher, Fetch, nil, 5)
			Harness.assert_raises("Missing artifact fetch callback", held_fetcher(Fetch).ensure, pin(), nil)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Closed Listing =======
-- =================================
-- =================================

helpers.describe("owned runtime artifact fetch: the listing", function()
	--- Judges a whole artifact's listing after a change.
	local function judge(Fetch, change)
		local verbose, names = {}, {}
		for index, product in ipairs(Fetch.PRODUCTS) do
			verbose[index], names[index] = "-rwxr-xr-x " .. index, product
		end
		change(verbose, names)
		return { Fetch.closed_listing(table.concat(verbose, "\n"), table.concat(names, "\n")) }
	end

	helpers.it("accepts folders and files of the helper and names the first refused line", function()
		Harness.with_module(MODULE, function(Fetch)
			local inside = Fetch.HELPER .. "/"
			--- One more member, listed under this kind.
			local function member(kind, name)
				return function(verbose, names)
					verbose[#verbose + 1] = kind .. "rwxr-xr-x"
					names[#names + 1] = name
				end
			end
			helpers.assert_eq(judge(Fetch, function() end), { true })
			helpers.assert_eq(judge(Fetch, member("d", inside .. "x")), { true })
			helpers.assert_eq(judge(Fetch, member("l", inside .. "x")), { false, "lrwxr-xr-x" })
			helpers.assert_eq(judge(Fetch, member("-", "/etc/passwd")), { false, "/etc/passwd" })
			helpers.assert_eq(judge(Fetch, member("-", inside .. "../x")), { false, inside .. "../x" })
			helpers.assert_eq(judge(Fetch, member("-", Fetch.HELPER .. "x/y")), { false, Fetch.HELPER .. "x/y" })
			helpers.assert_eq(judge(Fetch, function(_, names) names[#names + 1] = inside .. "x" end),
				{ false, "listing counts differ" })
			helpers.assert_eq({ Fetch.closed_listing("", "") }, { false, "listing counts differ" })
		end)
	end)

	helpers.it("names each missing product", function()
		Harness.with_module(MODULE, function(Fetch)
			for index, product in ipairs(Fetch.PRODUCTS) do
				helpers.assert_eq(judge(Fetch, function(verbose, names)
					table.remove(verbose, index)
					table.remove(names, index)
				end), { false, "missing " .. product })
			end
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Kept Payload =======
-- ===============================
-- ===============================

helpers.describe("owned runtime artifact fetch: the kept payload", function()
	helpers.it("answers from the kept payload without a command or a download step", function()
		Harness.with_module(MODULE, function(Fetch, lines)
			local reporter, events = Harness.reporter()
			local fetcher, commands = held_fetcher(Fetch, kept_files(Fetch), reporter)
			local answer, answers = recorder()
			fetcher.ensure(pin(), answer)
			helpers.assert_eq(answers, { { true, HOME .. "/payload" } })
			helpers.assert_eq(fetcher.payload_for(pin()), HOME .. "/payload")
			helpers.assert_eq(#commands, 0)
			helpers.assert_eq(events, { { "released" } })
			helpers.assert_eq(lines, {
				"info " .. TAG .. ": Owned runtime artifact 1.2.3 already verified; no download.",
				"success " .. TAG .. ": Owned runtime artifact ready at " .. HOME .. "/payload.",
			})
		end)
	end)

	helpers.it("fetches again when any one product is gone", function()
		Harness.with_module(MODULE, function(Fetch)
			for _, product in ipairs(Fetch.PRODUCTS) do
				local files = kept_files(Fetch)
				files[HOME .. "/payload/" .. product] = nil
				local fetcher, commands = held_fetcher(Fetch, files)
				helpers.assert_nil(fetcher.payload_for(pin()), product)
				fetcher.ensure(pin(), function() end)
				helpers.assert_eq(#commands, 1, product)
			end
		end)
	end)

	helpers.it("logs which installed copy could not be compared", function()
		Harness.with_module(MODULE, function(Fetch, lines)
			local answers = {}
			Fetch.installed_matches("/kept", function(_, _, timeout, callback)
				helpers.assert_eq(timeout, 60)
				callback(2)
			end, function(matches) answers[#answers + 1] = tostring(matches) end)
			helpers.assert_eq(answers, { "nil" })
			helpers.assert_eq(lines, { "warn " .. TAG
				.. ": The installed " .. APP_NAME .. "-Remap-Core could not be compared with the pinned runtime (cmp status 2)." })
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 4/ Waiting Callers ========
-- ===================================
-- ===================================

helpers.describe("owned runtime artifact fetch: the callers that wait", function()
	helpers.it("answers busy to a pin that differs by any one field", function()
		Harness.with_module(MODULE, function(Fetch)
			local fetcher, commands = held_fetcher(Fetch)
			fetcher.ensure(pin(), function() end)
			local others = { { version = "1.2.4" }, { source_url = "https://example.org/other/runtime-1.tar.gz" },
				{ file_name = "b.tar.gz", source_url = "https://example.org/r/b.tar.gz" },
				{ sha256 = string.rep("cd", 32) }, { size = 4097 } }
			for index, changes in ipairs(others) do
				local answer, answers = recorder()
				fetcher.ensure(pin(changes), answer)
				helpers.assert_eq(answers, { { false, "artifact_busy", "another runtime artifact pin is being fetched" } },
					"case " .. index)
			end
			helpers.assert_eq(#commands, 1)
		end)
	end)

	helpers.it("answers every waiter although one raises, then fetches again when asked", function()
		Harness.with_module(MODULE, function(Fetch, lines)
			local fetcher, commands = held_fetcher(Fetch)
			local answer, answers = recorder()
			fetcher.ensure(pin(), function() error("broken caller", 0) end)
			fetcher.ensure(pin(), answer)
			commands[1].callback(1, "", "")
			local detail = "the artifact folder could not be cleared (rm status 1)"
			helpers.assert_eq(answers, { { false, "artifact_store_failed", detail } })
			helpers.assert_eq(lines[#lines], "error " .. TAG .. ": Artifact fetch callback failed: broken caller.")
			fetcher.ensure(pin({ version = "1.2.4" }), answer)
			helpers.assert_eq(#commands, 2, "a settled fetch leaves no pin behind")
			helpers.assert_eq(#answers, 1)
		end)
	end)

	helpers.it("keeps nothing of a finished download's command", function()
		Harness.with_module(MODULE, function(Fetch)
			local seen = setmetatable({}, { __mode = "k" })
			local fetcher = Fetch.new({
				network_command = function(args) return "/bin/sh", args, function() return "described" end end,
				exec = function(executable, args, _, callback)
					if executable == "/bin/sh" then seen[args] = true end
					callback(executable == "/bin/sh" and 7 or 0, "", "")
				end,
				exists = function() return false end, read = function() return nil end,
				write = function() return true end, expand = function(path) return path end,
			})
			local answer, answers = recorder()
			fetcher.ensure(pin(), answer)
			helpers.assert_eq(answers[1][2], "artifact_download_failed")
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(next(seen), "a long-lived fetcher must not collect old commands")
			helpers.assert_nil(fetcher.payload_for(pin()))
		end)
	end)
end)
