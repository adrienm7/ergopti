--- _shared/tests/lua/layouts/registry/registry_store_contract.lua

--- ==============================================================================
--- MODULE: Layout Registry Store Contract
--- DESCRIPTION:
--- Drives the shared store (layouts/engine/registry/store.lua) over a recording
--- catalogue: the ports it needs, what a refresh reads from and writes to the
--- cache, what a source run asks git, and which levels each outcome is logged at.
--- ==============================================================================

local M = {}

local MODULE = "layouts.engine.registry.store"

--- Runs body(env) with a store built over doubles of the catalogue and of the
--- outdated-settings reporter.
local function with_store(body, ports_over)
	local env = { logs = {}, reports = {}, refreshes = {}, decoded = {}, files = {}, writes = {}, deleted = {}, probes = {} }
	local catalogue = {
		SOURCE_NONE = "none", REGISTRY_GIT_FAILED = "git_failed",
		refresh = function(settings, ports, on_done)
			env.refreshes[#env.refreshes + 1] = { settings = settings, ports = ports, done = on_done }
		end,
		registry_source = function(source_run, changes, err)
			env.sourced = { source_run, changes, err }
			return env.use_clone, env.source_reason
		end,
		decode_index = function(text, decode, max_bytes)
			env.decoded[#env.decoded + 1] = { text = text, decode = decode, max_bytes = max_bytes }
			return env.index, nil, "bad index"
		end,
		decode_installed = function(text, decode)
			env.installed_input = { text = text, decode = decode }
			return env.record, env.record_error
		end,
	}
	local doubles = {
		["layouts.engine.composer.catalogue"] = catalogue,
		["settings.engine.migration.outdated"] = { report_in_file = function(...)
			env.reports[#env.reports + 1] = { ... }
		end },
	}
	local saved = { [MODULE] = package.loaded[MODULE] }
	for name, double in pairs(doubles) do
		saved[name] = package.loaded[name]
		package.loaded[name] = double
	end
	package.loaded[MODULE] = nil
	local ok, failure = xpcall(function()
		env.Store = require(MODULE)
		local logger = {}
		for _, level in ipairs({ "start", "info", "warn", "error", "success" }) do
			logger[level] = function(tag, message, ...)
				env.logs[#env.logs + 1] = { level = level, tag = tag, text = string.format(message, ...) }
			end
		end
		local ports = { logger = logger, log = "store.tag", shipped_noun = "app",
			prepare_parent = function() return true end }
		for key, value in pairs(ports_over or {}) do ports[key] = value end
		env.ports = ports
		env.store = env.Store.new(ports)
		env.deps = {
			settings = { index_file = "index.json", etag_file = "index.etag", installed_file = "installed.json",
				max_file_bytes = 99 },
			local_dir = "/cfg/", transport = { name = "transport" },
			decode_json = function() end, encode_json = function() return "encoded" end,
			exists = function(path) return env.files[path] ~= nil end,
			read = function(path) return env.files[path] end,
			write = function(path, text)
				if env.unwritable == path then return false, "disk full" end
				env.writes[#env.writes + 1] = path
				env.files[path] = text
				return true
			end,
			delete = function(path)
				env.deleted[#env.deleted + 1] = path
				if env.undeletable then return false end
				env.files[path] = nil
				return true
			end,
		}
		body(env)
	end, debug.traceback)
	for name in pairs(doubles) do package.loaded[name] = saved[name] end
	package.loaded[MODULE] = saved[MODULE]
	if not ok then error(failure, 0) end
end

local function levels(env)
	local out = {}
	for _, line in ipairs(env.logs) do out[#out + 1] = line.level end
	return table.concat(out, " ")
end

local function port_cases(helpers)
	helpers.it("refuses to build without each of its ports", function()
		with_store(function(env)
			local good = env.ports
			for _, case in ipairs({ { "logger", "x", "logger" }, { "logger", false, "logger" }, { "log", 3, "log namespace" },
				{ "shipped_noun", false, "log namespace" }, { "prepare_parent", "x", "log namespace" } }) do
				local ports = {}
				for key, value in pairs(good) do ports[key] = value end
				ports[case[1]] = case[2] or nil
				local built, reason = pcall(env.Store.new, ports)
				helpers.assert_eq(built, false, case[1])
				helpers.assert_contains(tostring(reason), "needs a " .. case[3])
			end
			helpers.assert_eq(pcall(env.Store.new, "x"), false)
			helpers.assert_eq(pcall(env.Store.new, good), true)
		end)
	end)

	helpers.it("writes the installed record after preparing its folder", function()
		local prepared = {}
		with_store(function(env)
			helpers.assert_eq(env.store.write_installed(env.deps, {}), true)
			helpers.assert_true(prepared[1][1] == env.deps)
			helpers.assert_eq(prepared[1][2], "/cfg/installed.json")
			helpers.assert_eq(env.files["/cfg/installed.json"], "encoded")
		end, { prepare_parent = function(...) prepared[#prepared + 1] = { ... }; return true end })
	end)
end

local function index_cases(helpers)
	helpers.it("answers an injected index without reading the shipped one", function()
		with_store(function(env)
			env.deps.bundled_dir = "/pkg/"
			local index = { layouts = {} }
			env.deps.bundled_index = index
			helpers.assert_true(env.store.bundled_index(env.deps) == index)
			env.deps.bundled_index = false
			helpers.assert_nil(env.store.bundled_index(env.deps))
			helpers.assert_eq(#env.decoded, 0)
		end)
	end)

	helpers.it("keeps the decoded index and reports an unusable one", function()
		with_store(function(env)
			env.deps.bundled_dir, env.index = "/pkg/", { name = "index" }
			env.files["/pkg/index.json"] = "{}"
			helpers.assert_true(env.store.bundled_index(env.deps) == env.index)
			helpers.assert_true(env.store.bundled_index(env.deps) == env.index)
			helpers.assert_eq(#env.decoded, 1)
			helpers.assert_eq(env.decoded[1].text, "{}")
			helpers.assert_eq(env.decoded[1].max_bytes, 99)
			helpers.assert_eq(#env.logs, 0)
			env.store.reset()
			env.index = nil
			helpers.assert_nil(env.store.bundled_index(env.deps))
			helpers.assert_eq(levels(env), "error")
			helpers.assert_eq(env.logs[1].tag, "store.tag")
			helpers.assert_true(env.logs[1].text:find("bad index", 1, true) ~= nil)
		end)
	end)

	helpers.it("forgets the shipped index on a reset, even without a folder to read again", function()
		with_store(function(env)
			env.deps.bundled_dir, env.index = "/pkg/", { name = "index" }
			helpers.assert_true(env.store.bundled_index(env.deps) == env.index)
			env.store.reset()
			env.deps.bundled_dir = nil
			helpers.assert_nil(env.store.bundled_index(env.deps))
			helpers.assert_nil(env.store.bundled_index(env.deps), "the second read answers no index of before")
		end)
	end)

	helpers.it("reports each outdated installed layout by its file and entry", function()
		with_store(function(env)
			env.record = { outdated = { ergol = { detail = "old shape" } } }
			env.files["/cfg/installed.json"] = "record text"
			local record, err = env.store.read_installed(env.deps)
			helpers.assert_true(record == env.record)
			helpers.assert_nil(err)
			helpers.assert_eq(env.installed_input.text, "record text")
			helpers.assert_eq(#env.reports, 1)
			local report = env.reports[1]
			helpers.assert_eq(report[1], "/cfg/installed.json")
			helpers.assert_eq(report[2][1], "layouts")
			helpers.assert_eq(report[2][2], "ergol")
			helpers.assert_eq(report[3], "old shape")
			env.record, env.record_error = nil, "not JSON"
			record, err = env.store.read_installed(env.deps)
			helpers.assert_nil(record)
			helpers.assert_eq(err, "not JSON")
			helpers.assert_eq(#env.reports, 1)
			env.files["/cfg/installed.json"] = nil
			env.record, env.record_error = {}, nil
			helpers.assert_true(env.store.read_installed(env.deps) == env.record)
			helpers.assert_nil(env.installed_input.text)
		end)
	end)
end

local function reread_cases(helpers)
	helpers.it("rereads the shipped file in a source run, decoding only what changed", function()
		with_store(function(env)
			env.deps.bundled_dir, env.index = "/pkg/", {}
			env.files["/pkg/index.json"] = "{}"
			local reads, read = 0, env.deps.read
			env.deps.read = function(path) reads = reads + 1; return read(path) end
			local function ask() return env.store.bundled_index(env.deps) end
			ask()
			ask()
			helpers.assert_eq(reads, 1)
			env.deps.local_source = true
			helpers.assert_true(ask() == env.index)
			helpers.assert_eq(reads, 2)
			helpers.assert_eq(#env.decoded, 1, "identical bytes keep the index")
			env.files["/pkg/index.json"] = "{ }"
			ask()
			helpers.assert_eq(#env.decoded, 2)
			env.deps.decode_json = function() end
			ask()
			helpers.assert_eq(#env.decoded, 3, "another decoder decodes again")
			env.deps.settings.max_file_bytes = 100
			ask()
			helpers.assert_eq(#env.decoded, 4, "another bound decodes again")
			env.files["/pkg/index.json"] = nil
			ask()
			ask()
			helpers.assert_eq(#env.decoded, 6, "an unreadable file is never taken for an unchanged one")
		end)
	end)

	helpers.it("warns about a driver that ships no registry folder, when it says so", function()
		with_store(function(env)
			helpers.assert_nil(env.store.bundled_index(env.deps))
			helpers.assert_eq(levels(env), "warn")
			helpers.assert_eq(env.logs[1].text, "none shipped")
		end, { missing_bundle_notice = "none shipped" })
		with_store(function(env)
			helpers.assert_nil(env.store.bundled_index(env.deps))
			helpers.assert_eq(#env.logs, 0)
		end)
	end)

	helpers.it("writes nothing when the folder cannot be prepared", function()
		with_store(function(env)
			local ok, err = env.store.write_file(env.deps, "/cfg/a", "x")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "no folder")
			helpers.assert_eq(#env.writes, 0)
		end, { prepare_parent = function() return false, "no folder" end })
	end)

	helpers.it("decodes the installed record with the given decoder, refusing an unreadable file", function()
		with_store(function(env)
			env.record = {}
			env.files["/cfg/installed.json"] = "text"
			env.store.read_installed(env.deps)
			helpers.assert_true(env.installed_input.decode == require("core.text.engine.json").decode_lossless)
			local decode = function() end
			env.deps.decode_installed_json = decode
			env.store.read_installed(env.deps)
			helpers.assert_true(env.installed_input.decode == decode)
			env.installed_input = nil
			env.deps.read = function() return false end
			local record, err = env.store.read_installed(env.deps)
			helpers.assert_nil(record)
			helpers.assert_eq(err, "cannot read /cfg/installed.json")
			helpers.assert_nil(env.installed_input, "nothing is decoded")
		end)
	end)
end

--- Starts a refresh and returns the ports it handed to the catalogue.
local function started(env, current, on_done)
	env.store.refresh(env.deps, current, on_done)
	return env.refreshes[#env.refreshes]
end

local function cache_cases(helpers)
	helpers.it("reads the cached index with its ETag, when there is one", function()
		with_store(function(env)
			env.deps.bundled_index = { name = "shipped" }
			local call = started(env)
			helpers.assert_true(call.settings == env.deps.settings)
			helpers.assert_eq(call.ports.clone_registry, false)
			helpers.assert_true(call.ports.bundled_index == env.deps.bundled_index)
			helpers.assert_true(call.ports.decode_json == env.deps.decode_json)
			helpers.assert_true(call.ports.transport == env.deps.transport)
			helpers.assert_nil(call.ports.read_cache(), "no cached index")
			env.files["/cfg/index.json"] = "cached"
			local cache = call.ports.read_cache()
			helpers.assert_eq(cache.text, "cached")
			helpers.assert_nil(cache.etag)
			env.files["/cfg/index.etag"] = "v1"
			helpers.assert_eq(call.ports.read_cache().etag, "v1")
		end)
	end)

	helpers.it("caches the index with its ETag, or removes a stale one", function()
		with_store(function(env)
			env.deps.bundled_index = false
			local write = started(env).ports.write_cache
			helpers.assert_eq(write("body", "v2"), true)
			helpers.assert_eq(env.files["/cfg/index.json"], "body")
			helpers.assert_eq(env.files["/cfg/index.etag"], "v2")
			helpers.assert_eq(#env.deleted, 0)
			local ok, err = write("newer", nil)
			helpers.assert_eq(ok, true)
			helpers.assert_nil(err)
			helpers.assert_eq(env.files["/cfg/index.json"], "newer")
			helpers.assert_nil(env.files["/cfg/index.etag"])
			env.undeletable = true
			ok, err = write("body", nil)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "cannot remove /cfg/index.etag")
		end)
	end)

	helpers.it("answers why the cache was not written", function()
		with_store(function(env)
			env.deps.bundled_index = false
			local alive = true
			local write = started(env, function() return alive end).ports.write_cache
			env.unwritable = "/cfg/index.json"
			local ok, err = write("body", "v")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "cannot write /cfg/index.json: disk full")
			helpers.assert_eq(#env.writes, 0, "no ETag for an index that was not written")
			env.unwritable, alive = nil, false
			ok, err = write("body", "v")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "layout registry stopped")
			helpers.assert_eq(#env.writes, 0)
		end)
	end)
end

local function outcome_cases(helpers)
	helpers.it("keeps each outcome, logs its faults and tells the caller once", function()
		with_store(function(env)
			env.deps.bundled_index = false
			local seen = {}
			local call = started(env, nil, function(outcome) seen[#seen + 1] = outcome end)
			helpers.assert_eq(levels(env), "start")
			local index = {}
			call.done({ index = index, source = "network" })
			helpers.assert_eq(levels(env), "start success")
			helpers.assert_eq(#seen, 1)
			helpers.assert_true(env.store.catalogue().index == index)
			helpers.assert_eq(env.store.catalogue().source, "network")
			helpers.assert_nil(env.store.catalogue().error)
			env.logs = {}
			local outcome = { source = "cache", cache_warning = "stale", cache_error = "read only",
				error = { code = "http", detail = "HTTP 500" } }
			call.done(outcome)
			helpers.assert_eq(levels(env), "warn warn error success")
			helpers.assert_true(env.store.catalogue().error == outcome.error)
			env.logs = {}
			call.done({ source = "cache", error = { kind = "offline", code = "offline" } })
			helpers.assert_eq(levels(env), "info success")
			env.store.reset()
			helpers.assert_eq(env.store.catalogue().source, "none")
			started(env).done({ source = "bundled" })
			helpers.assert_eq(env.store.catalogue().source, "bundled")
		end)
	end)
end

--- Collaborators of a source run.
local function source_run(env, changes, err)
	env.deps.local_source, env.deps.bundled_dir, env.index = true, "/clone/", {}
	env.deps.registry_changes = function(dir, callback)
		env.probes[#env.probes + 1] = dir
		env.answer = function() callback(changes, err) end
	end
end

local function source_cases(helpers)
	helpers.it("drops the catalogue answer of a refresh whose owner stopped", function()
		with_store(function(env)
			env.deps.bundled_index = false
			local seen, alive = 0, true
			local call = started(env, function() return alive end, function() seen = seen + 1 end)
			alive = false
			call.done({ source = "network" })
			helpers.assert_eq(seen, 0)
			helpers.assert_eq(env.store.catalogue().source, "none")
			helpers.assert_eq(levels(env), "start")
		end)
	end)

	helpers.it("shows the registry git chooses for a source run", function()
		for _, case in ipairs({
			{ reason = "modified", use = true, changes = " M a\n", level = "info" },
			{ reason = "unmodified", use = false, changes = "", level = "info" },
			{ reason = "git_failed", use = true, err = "no git", level = "error" },
			{ reason = "git_failed", use = true, level = "error" },
		}) do
			with_store(function(env)
				source_run(env, case.changes, case.err)
				env.use_clone, env.source_reason = case.use, case.reason
				env.store.refresh(env.deps)
				helpers.assert_eq(env.probes[1], "/clone/")
				helpers.assert_eq(#env.refreshes, 0, "git answers first")
				env.answer()
				helpers.assert_eq(env.sourced[1], true)
				helpers.assert_eq(env.sourced[2], case.changes)
				helpers.assert_eq(env.sourced[3], case.err)
				helpers.assert_eq(#env.refreshes, 1)
				helpers.assert_eq(env.refreshes[1].ports.clone_registry, case.use)
				helpers.assert_eq(levels(env), "start " .. case.level)
			end)
		end
	end)

	helpers.it("drops the git answer of a refresh whose owner stopped", function()
		with_store(function(env)
			source_run(env, "")
			env.store.refresh(env.deps, function() return false end)
			env.answer()
			helpers.assert_eq(#env.refreshes, 0)
			helpers.assert_eq(levels(env), "start")
		end)
	end)

	helpers.it("shows the clone's registry when its folder is unknown", function()
		with_store(function(env)
			source_run(env, "")
			env.deps.bundled_dir = nil
			local seen = 0
			env.store.refresh(env.deps, nil, function() seen = seen + 1 end)
			helpers.assert_eq(#env.probes, 0)
			helpers.assert_eq(#env.refreshes, 1)
			helpers.assert_eq(env.refreshes[1].ports.clone_registry, true)
			helpers.assert_eq(env.logs[2].level, "error")
			env.refreshes[1].done({ source = "bundled" })
			helpers.assert_eq(seen, 1)
		end)
	end)

	helpers.it("requires the git port of a source run", function()
		with_store(function(env)
			env.deps.local_source = true
			local ok, failure = pcall(env.store.refresh, env.deps)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("registry_changes", 1, true) ~= nil)
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("layout registry store: ports and index (shared contract)", function()
		port_cases(helpers)
		index_cases(helpers)
		reread_cases(helpers)
	end)
	helpers.describe("layout registry store: refresh (shared contract)", function()
		cache_cases(helpers)
		outcome_cases(helpers)
		source_cases(helpers)
	end)
end

return M
