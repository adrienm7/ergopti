--- tests/unit/layouts/engine/registry/test_registry_python_ports.lua

--- ==============================================================================
--- MODULE: Managed Python Native Ports (Linux)
--- DESCRIPTION:
--- The daemon's own effects behind Ergopti's Python (registry.lua
--- managed_python): what the download, tar and rm are asked, how a child that
--- was never admitted is settled, which folder is recognised as the one
--- created, and what the install window is told. The transaction that uses
--- them has its own cases in test_managed_python_transaction.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Stage = require("tests.support.layouts.engine.registry.registry_ports_stage")

--- The managed Python's collaborators, as the daemon builds them.
--- @param answers table|nil Stage answers.
--- @param uv table|nil libuv functions replaced.
--- @param confirm function|nil
--- @return table deps
--- @return table stage
local function ports_of(answers, uv, confirm)
	local R, stage = Stage.new(answers)
	local deps = nil
	stage.with({ luv = uv or {} }, function()
		local python = R._managed_python_for_probe(confirm)
		stage.with({ ["layouts.engine.managed_python"] = { ensure = function(given, done) deps = given; stage.done = done end } },
			function() python("the caller's callback") end)
	end)
	helpers.assert_eq(stage.done, "the caller's callback")
	return deps, stage
end

local function children()
	helpers.it("downloads the pinned archive under its size and unpacks it owned by the user", function()
		local deps, stage = ports_of()
		helpers.assert_true(deps.pin == require("_generated.native_runtime").managed_python)
		helpers.assert_eq(deps.data_dir, "/data")
		helpers.assert_eq(deps.download("https://host/p", "/stage/a", 99, "receipt"), true)
		helpers.assert_eq(stage.request, { headers = {}, answer = "receipt",
			options = { timeout_ms = 600000, max_download_bytes = 99, owner = "layout_registry", https_only = true } })
		local answers, done = Stage.answers()
		deps.sha256("/stage/a", done)
		helpers.assert_eq(stage.digest_options, { timeout_ms = 600000, owner = "layout_registry" })
		stage.trace = {}
		deps.unpack("/stage/a", "/stage", done)
		helpers.assert_eq(stage.trace, { "has tar nil", "run tar -xzf /stage/a -C /stage --no-same-owner" })
		helpers.assert_eq(stage.child.options, { timeout_ms = 600000 })
		stage.child.answer({ exit_code = 0 })
		stage.child.answer({ exit_code = 2 })
		helpers.assert_eq({ #answers, answers[2] }, { 2, { n = 2, true, nil } }, "a child answers once")
	end)

	helpers.it("says why an archive was not unpacked", function()
		for _, case in ipairs({ { { exit_code = 2, stderr = "not gzip" }, "not gzip" },
			{ { exit_code = 0, error = "timed out", stderr = "x" }, "timed out" } }) do
			local deps, stage = ports_of()
			local answers, done = Stage.answers()
			deps.unpack("/a", "/s", done)
			stage.child.answer(case[1])
			helpers.assert_eq(answers, { { n = 2, false, case[2] } })
		end
		local deps = ports_of({ has = false })
		local answers, done = Stage.answers()
		deps.unpack("/a", "/s", done)
		helpers.assert_eq(answers, { { n = 2, false, "tar is not installed" } })
	end)

	helpers.it("removes a folder by its exact path, and knows when it did", function()
		for _, case in ipairs({ { { exit_code = 0 }, true }, { { exit_code = 1 }, false }, { { exit_code = 0, error = "timed out" }, false } }) do
			local deps, stage = ports_of()
			local answers, done = Stage.answers()
			deps.remove_tree("/stage", done)
			helpers.assert_eq(stage.trace[#stage.trace], "run rm -rf -- /stage")
			stage.child.answer(case[1])
			helpers.assert_eq(answers, { { n = 1, case[2] } })
		end
	end)

	helpers.it("settles a child that was not admitted only once nothing can still run", function()
		for name, case in pairs({
			settled = { { child_started = false, settled = true }, { { n = 1, false } } },
			indebted = { { child_started = false, settled = false }, {} },
			unsure = { { child_started = false, settled = "maybe" }, {} },
			unknown = { { child_started = false, settled = "raise" }, {} },
			vague = { { child_started = "maybe", settled = true }, { { n = 1, false } } },
			-- An answer given while the child starts counts only if it did start.
			immediate = { { child_started = true, immediate_child = { exit_code = 0 } }, { { n = 1, true } } },
			refused = { { child_started = false, settled = false, immediate_child = { exit_code = 0 } }, { { n = 1, false } } },
		}) do
			local deps = ports_of(case[1])
			local answers, done = Stage.answers()
			deps.remove_tree("/stage", done)
			helpers.assert_eq(answers, case[2], name)
		end
		local deps, stage = ports_of({ child_started = false, settled = true })
		local answers, done = Stage.answers()
		deps.unpack("/a", "/s", done)
		helpers.assert_eq(answers, { { n = 2, false, "process was not admitted" } })
		stage.child.answer({ exit_code = 0 })
		helpers.assert_eq(#answers, 1, "a late answer of a settled child is dropped")
		answers, done = Stage.answers()
		ports_of({ child_started = false, immediate_child = { exit_code = 0 } }).unpack("/a", "/s", done)
		helpers.assert_eq(answers, { { n = 2, false, "process was not admitted" } })
	end)
end

local function folders()
	local function identity(changes)
		local stat = { type = "directory", dev = 7, ino = 42 }
		for key, value in pairs(changes or {}) do stat[key] = value end
		return stat
	end

	helpers.it("knows the staging folder it created from any other", function()
		local now, template = identity(), nil
		local deps, stage = ports_of(nil, { fs_mkdtemp = function(given) template = given; return "/root.staging.abc" end,
			fs_lstat = function(path) helpers.assert_eq(path, "/root.staging.abc"); return now end })
		local folder, current = deps.create_stage("/data/runtime/root")
		helpers.assert_eq({ folder, template }, { "/root.staging.abc", "/data/runtime/root.staging.XXXXXX" })
		helpers.assert_eq(stage.trace[#stage.trace], "shell /trusted/mkdir -p '/data/runtime' 2>/dev/null")
		helpers.assert_eq(current(), true)
		for name, other in pairs({ replaced = identity({ ino = 43 }), moved = identity({ dev = 8 }), file = identity({ type = "file" }),
			gone = "ENOENT" }) do
			now = other
			helpers.assert_eq(current(), false, name)
		end
	end)

	helpers.it("reserves no folder it could not recognise later", function()
		local function create(answers, uv) return (ports_of(answers, uv)).create_stage end
		local function made() return "/s" end
		for name, stat in pairs({ file = identity({ type = "file" }), no_device = identity({ dev = "7" }), negative = identity({ ino = -1 }),
			fraction = identity({ ino = 1.5 }), inexact = identity({ ino = 2 ^ 53 }), absent = "ENOENT" }) do
			helpers.assert_nil(create(nil, { fs_mkdtemp = made, fs_lstat = function() return stat end })("/data/root"), name)
		end
		for _, bound in ipairs({ 0, 2 ^ 53 - 1 }) do
			helpers.assert_eq((create(nil, { fs_mkdtemp = made, fs_lstat = function() return identity({ ino = bound, dev = bound }) end })("/data/root")), "/s")
		end
		local function stat(path) return assert(path, "a folder never made is not looked at") and identity() end
		helpers.assert_nil(create(nil, { fs_mkdtemp = function() return nil end, fs_lstat = stat })("/data/root"), "refused")
		helpers.assert_nil(create(nil, { fs_lstat = stat })("/data/root"), "no mkdtemp")
		helpers.assert_nil(create(nil, { fs_mkdtemp = made })("/data/root"), "no lstat")
		helpers.assert_nil(create(nil, { fs_mkdtemp = made, fs_lstat = stat })("relative"), "no parent")
		helpers.assert_nil(create({ shell_ok = false }, { fs_mkdtemp = made, fs_lstat = stat })("/data/root"), "no parent folder")
	end)

	helpers.it("sizes a regular file only, and names this machine", function()
		local stat = nil
		local deps = ports_of(nil, { fs_stat = function() return stat end, os_uname = function() return { machine = "aarch64" } end })
		helpers.assert_eq(deps.machine(), "aarch64")
		helpers.assert_nil(deps.size("/a"))
		stat = { type = "directory", size = 3 }
		helpers.assert_nil(deps.size("/a"))
		stat = { type = "file", size = 3 }
		helpers.assert_eq(deps.size("/a"), 3)
	end)
end

local function window()
	helpers.it("follows the archive's size on the shared frame, until it is stopped", function()
		local stat, sizes, tick, every, cancelled = nil, {}, nil, nil, nil
		local deps, stage = ports_of(nil, { fs_stat = function(path) helpers.assert_eq(path, "/a"); return stat end })
		local timer = { every = function(seconds, fn) every, tick = seconds, fn; return "handle" end, cancel = function(handle) cancelled = handle end }
		stage.with({ ["core.events.timer_scheduler"] = timer }, function()
			local stop = deps.watch_size("/a", function(bytes) sizes[#sizes + 1] = bytes end)
			for _, seen in ipairs({ false, { type = "directory", size = 1 }, { type = "file", size = 10 } }) do stat = seen or nil; tick() end
			helpers.assert_eq({ sizes, every, cancelled }, { { 10 }, 0.25 })
			stop()
			helpers.assert_eq(cancelled, "handle")
			timer.every = function() return nil end
			local called, problem = pcall(deps.watch_size, "/a", function() end)
			helpers.assert_eq(called, false)
			helpers.assert_contains(tostring(problem), "timer did not start")
		end)
	end)

	helpers.it("opens the Python window and words each step and outcome", function()
		local seen, opened = {}, nil
		local deps, stage = ports_of()
		local transfer = function() end
		local page = { transfer = transfer, step = function(key) seen[#seen + 1] = key end,
			finished = function(ok, text) seen[#seen + 1] = tostring(ok) .. " " .. text end }
		local i18n = require("core.i18n.engine.i18n")
		local get = i18n.get
		i18n.get = function(key) return "<" .. key .. ">" end
		local ok, problem = pcall(stage.with, { ["updater.ui.download_window.install_progress"] = {
			open = function(...) opened = { ... }; return page end } }, function()
			local port = deps.progress()
			helpers.assert_true(port.transfer == transfer)
			for _, step in ipairs({ "download", "verify", "unpack" }) do port.step(step) end
			port.finished(true, "/data/python3")
			for _, code in ipairs({ "python_download_failed", "python_checksum_mismatch", "python_unpack_failed", "python_publish_failed",
				"python_declined" }) do port.finished(false, code) end
			local called, raised = pcall(port.step, "dance")
			helpers.assert_eq(called, false)
			helpers.assert_contains(tostring(raised), "unknown Python install step")
			page = nil
			helpers.assert_nil(deps.progress(), "a refused window leaves the install unseen")
		end)
		i18n.get = get
		if not ok then error(problem, 0) end
		helpers.assert_eq(opened, { "python_install", "Python " .. deps.pin.version, "menu.about.update_downloading" })
		helpers.assert_eq(seen, { "menu.about.update_downloading", "download_window.preparing", "download_window.preparing",
			"true <download_window.done_success>", "false <layouts.managed_python_error_download>",
			"false <layouts.managed_python_error_checksum>", "false <layouts.managed_python_error_unpack>",
			"false <layouts.managed_python_error_publish>", "false <layouts.linux_needs_python>" })
	end)
end

local function consent()
	helpers.it("takes the caller's consent, or asks its own", function()
		local function mine() return true end
		helpers.assert_true((ports_of(nil, nil, mine)).confirm == mine)
		helpers.assert_type((ports_of()).confirm, "function")
		local R = Stage.new()
		local called, problem = pcall(R._managed_python_for_probe, "yes")
		helpers.assert_eq(called, false)
		helpers.assert_contains(tostring(problem), "consent is a function")
	end)

	helpers.it("names the size of the download rounded up to a whole megabyte", function()
		local asked = {}
		local deps, stage = ports_of()
		stage.with({ ["menu.ui.builder.dialogs"] = { plain_markup = function(text) return text end,
			ask_yes_no = function(_, text) asked[#asked + 1] = text:match("%d+"); return true end } }, function()
			local megabyte = 1024 * 1024
			for _, bytes in ipairs({ 30 * megabyte, 30 * megabyte + 1 }) do helpers.assert_eq(deps.confirm(bytes), true) end
		end)
		helpers.assert_eq(asked, { "30", "31" })
	end)

	helpers.it("installs for the field report with the consent it was given", function()
		local R, stage = Stage.new()
		local function noop() end
		for _, given in ipairs({ { nil, noop }, { noop, nil }, { "yes", noop } }) do
			local called, problem = pcall(R.install_python, given[1], given[2])
			helpers.assert_eq(called, false)
			helpers.assert_contains(tostring(problem), "needs a consent and a callback")
		end
		local asked = nil
		stage.with({ ["layouts.engine.managed_python"] = { ensure = function(deps, done) asked = { deps.confirm, done } end } }, function()
			R.install_python(noop, stage.with)
		end)
		helpers.assert_true(asked[1] == noop and asked[2] == stage.with)
	end)
end

helpers.describe("managed Python ports: children", children)
helpers.describe("managed Python ports: folders", folders)
helpers.describe("managed Python ports: window", window)
helpers.describe("managed Python ports: consent", consent)
