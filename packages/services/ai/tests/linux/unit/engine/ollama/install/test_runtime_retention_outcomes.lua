--- tests/unit/ai/engine/ollama/install/test_runtime_retention_outcomes.lua

--- ==============================================================================
--- MODULE: Managed Ollama Runtime Retention Outcomes
--- DESCRIPTION:
--- Checks which folders the retention lists for removal, the closed reason of
--- each unreadable input, and what one removal reports to its caller and to the
--- log. A folder listed wrongly is a folder deleted, so each condition of the
--- filter is broken alone.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.ollama.runtime_retention"
local ROOT = "/data/runtimes/ollama"
local DIGEST = string.rep("a", 64)
local OWNER = "ollama-runtime-retention"

local function pack(...) return { n = select("#", ...), ... } end

--- Loads a private copy over a recording logger and a chosen native binding.
--- @param luv any The binding, or nil when the machine has none.
--- @return table Retention, table lines Log lines as "level text".
local function load(luv)
	local lines, logger = {}, {}
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(tag, template, ...)
			lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(template, ...)
		end
	end
	local restore = helpers.keep_loaded({ "core.logger.engine.shim", "luv" })
	local preload = package.preload.luv
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded.luv = nil
	package.preload.luv = function()
		if luv == nil then error("no native binding") end
		return luv
	end
	local ok, module = pcall(helpers.fresh_module, MODULE)
	package.preload.luv = preload
	restore()
	if not ok then error(module, 0) end
	return module, lines
end

local function plan() return { runtime = ROOT, parent = ROOT .. "/pinned", uid = 1000 } end

--- A directory listing in the given order.
--- @param entries table { { name, stat }, ... }
--- @return table fs
local function listing(entries)
	local index, by_path = 0, {}
	for _, entry in ipairs(entries) do by_path[ROOT .. "/" .. entry[1]] = entry[2] end
	return {
		fs_scandir = function(path) return path == ROOT and { "iterator" } or nil end,
		fs_scandir_next = function() index = index + 1; return entries[index] and entries[index][1] end,
		fs_lstat = function(path)
			local value = by_path[path]
			if type(value) == "function" then return value() end
			return value
		end,
	}
end

local function folder() return { type = "directory", uid = 1000 } end

--- Starts one removal and returns its captured call.
local function removal(paths, done)
	local Retention, lines = load()
	local calls = {}
	local operation = {}
	local got = Retention.remove(paths, { start = function(program, args, options, settle)
		calls[#calls + 1] = { program = program, args = args, options = options, settle = settle }
		return operation
	end }, 250, "the earlier runtimes", done)
	return { got = got, operation = operation, call = calls[1], count = #calls, lines = lines }
end

helpers.describe("Managed Ollama runtime retention outcomes", function()
	helpers.it("(retention-outcomes) an incomplete plan is refused before the folder is read", function()
		local Retention = load()
		local fs = { fs_scandir = function() error("the folder must not be read") end }
		for name, broken in pairs({
			plan = 7,
			runtime = { runtime = 7, parent = "/p", uid = 1000 },
			parent = { runtime = ROOT, uid = 1000 },
			uid = { runtime = ROOT, parent = "/p", uid = "1000" },
		}) do
			helpers.assert_eq(pack(Retention.stale(broken, fs)), { n = 2, nil, "runtime_retention_plan_unavailable" }, name)
		end
	end)

	helpers.it("(retention-outcomes) without a native binding the scan is refused, with one it is used", function()
		helpers.assert_eq(pack(load().stale(plan())), { n = 2, nil, "runtime_retention_native_unavailable" })
		local name = "0.1.2-linux-amd64-" .. DIGEST
		helpers.assert_eq(load(listing({ { name, folder() } })).stale(plan()), { ROOT .. "/" .. name })
	end)

	helpers.it("(retention-outcomes) a scan that raises or stops is refused, never taken for a short list", function()
		local Retention = load()
		local refused = { n = 2, nil, "runtime_retention_scan_refused" }
		helpers.assert_eq(pack(Retention.stale(plan(), { fs_scandir = function() error("EACCES") end,
			fs_scandir_next = function() return nil end })), refused, "the open raises")
		helpers.assert_eq(pack(Retention.stale(plan(), { fs_scandir = function() return nil end,
			fs_scandir_next = function() return nil end })), refused, "the open is refused")
		helpers.assert_eq(pack(Retention.stale(plan(), { fs_scandir = function() return {} end,
			fs_scandir_next = function() error() end })), refused, "a step raises")
	end)

	helpers.it("(retention-outcomes) lists the release folders sorted by path", function()
		local later, earlier = "0.9.10-linux-arm64-" .. DIGEST, "0.24.0-linux-amd64-" .. DIGEST
		local paths = load().stale(plan(), listing({ { later, folder() }, { earlier, folder() } }))
		helpers.assert_eq(paths, { ROOT .. "/" .. earlier, ROOT .. "/" .. later })
	end)

	helpers.it("(retention-outcomes) keeps every entry that is not a readable release folder of the user", function()
		local release = "0.1.2-linux-amd64-"
		for label, entry in pairs({
			["a short digest"] = { release .. DIGEST:sub(2), folder() },
			["a long digest"] = { release .. DIGEST .. "a", folder() },
			["an upper-case digest"] = { release .. DIGEST:upper(), folder() },
			["no patch version"] = { "0.1-linux-amd64-" .. DIGEST, folder() },
			["a prefixed name"] = { "x" .. release .. DIGEST, folder() },
			["a suffixed name"] = { release .. DIGEST .. ".old", folder() },
			["a link"] = { release .. DIGEST, { type = "link", uid = 1000 } },
			["another user's folder"] = { release .. DIGEST, { type = "directory", uid = 0 } },
			["a folder that vanished"] = { release .. DIGEST, nil },
			["an unreadable folder"] = { release .. DIGEST, function() return false end },
			["a folder whose stat raises"] = { release .. DIGEST, function() error(folder()) end },
		}) do
			local entries = { entry }
			helpers.assert_eq(load().stale(plan(), listing(entries)), {}, label)
		end
		local pinned = plan()
		pinned.parent = ROOT .. "/" .. release .. DIGEST
		helpers.assert_eq(load().stale(pinned, listing({ { release .. DIGEST, folder() } })), {}, "the pinned release")
	end)

	helpers.it("(retention-outcomes) one rm child names every folder and is handed back", function()
		local r = removal({ "/r/one", "/r/two" })
		helpers.assert_true(r.got == r.operation, "the retained operation is returned")
		helpers.assert_eq(r.call.program, "rm")
		helpers.assert_eq(r.call.args, { "-r", "--one-file-system", "--", "/r/one", "/r/two" })
		helpers.assert_eq(r.call.options, { owner = OWNER, timeout_ms = 250 })
		helpers.assert_eq(r.lines, { "info " .. MODULE .. " Removing the earlier runtimes: /r/one, /r/two…" })
	end)
end)

helpers.describe("Managed Ollama runtime retention outcomes: nothing to remove", function()
	helpers.it("(retention-outcomes) nothing to remove starts no child", function()
		for _, paths in ipairs({ {}, "/r/one" }) do
			local r = removal(paths)
			helpers.assert_nil(r.got)
			helpers.assert_eq(r.count, 0)
			helpers.assert_eq(r.lines, {})
		end
	end)

	helpers.it("(retention-outcomes) only a complete successful receipt is a removal, and it is logged", function()
		local kept = " Could not remove the earlier runtimes (%s); kept until the next start retries."
		for label, case in pairs({
			success = { { ok = true, exit_code = 0 }, true },
			["a non-zero exit"] = { { ok = true, exit_code = 1 }, false, "1" },
			["a zero exit that failed"] = { { ok = false, exit_code = 0, error = "deadline", stderr = "slow" }, false, "deadline" },
			["a truthy ok"] = { { ok = 1, exit_code = 0, stderr = "odd" }, false, "odd" },
			["an empty receipt"] = { {}, false, "no receipt" },
			["no receipt"] = { nil, false, "no receipt" },
			["a text receipt"] = { "done", false, "no receipt" },
		}) do
			local answers = {}
			local r = removal({ "/r/one" }, function(...) answers[#answers + 1] = pack(...) end)
			r.call.settle(case[1])
			helpers.assert_eq(answers, { { n = 1, case[2] } }, label)
			helpers.assert_eq(r.lines[2], case[2] and ("info " .. MODULE .. " Removed the earlier runtimes.")
				or ("warn " .. MODULE .. kept:format(case[3])), label)
			helpers.assert_eq(#r.lines, 2, label)
		end
	end)

	helpers.it("(retention-outcomes) a listener that raises or is absent does not lose the outcome", function()
		local reached = false
		local r = removal({ "/r/one" }, function() reached = true; error("listener") end)
		r.call.settle({ ok = true, exit_code = 0 })
		helpers.assert_true(reached)
		helpers.assert_eq(r.lines[2], "info " .. MODULE .. " Removed the earlier runtimes.")
		r = removal({ "/r/one" })
		r.call.settle({ ok = false, error = "refused" })
		helpers.assert_eq(#r.lines, 2)
	end)
end)
