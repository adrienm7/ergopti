--- tests/unit/ai/engine/ollama/test_install_phase_policy_mutation.lua

--- ==============================================================================
--- MODULE: Install Phase And Policy Edges
--- DESCRIPTION:
--- The phase facade over a recording installer: which ports it refuses, what its
--- refusals answer, when it admits a stage and what it hands down. The policy's
--- architectures, path segments and catalogue schema.
--- ==============================================================================

local helpers = require("tests.helpers")

local Policy = require("ai.engine.ollama.install_policy")

local PHASE, INSTALLER = "ai.engine.ollama.install_phase", "ai.engine.ollama.archive_installer"

--- @return table world Ports, options and what the facade handed to the installer.
local function world()
	local w = { remaining = 1000, held = true, allowed = true, fresh = true, subscriptions = 0, receipt = true,
		settled = false, cancels = 0, started = {}, results = {}, sources = 0 }
	local installer = { start = function(scoped, captured)
		w.scoped, w.captured = scoped, captured
		if w.during_start then w.during_start() end
		return { is_settled = function() return w.settled end, cancel = function() w.cancels = w.cancels + 1 end }
	end }
	local cached = package.loaded[PHASE]
	w.Phase = helpers.load_module_with_dependency(PHASE, INSTALLER, installer)
	package.loaded[PHASE] = cached
	w.ports = {
		files = { current = function() return w.fresh end },
		process = { start = function(...) w.started[#w.started + 1] = { ... } return "process" end },
		http = {
			get_owned = function(...) w.started[#w.started + 1] = { ... } return "http" end,
			download_output_owned = function(...) w.started[#w.started + 1] = { ... } return "download" end,
		},
	}
	w.options = {
		timeout_ms = 500,
		authorized = function() w.sources = w.sources + 1 return w.allowed end,
		budget = {
			remaining_ms = function() return w.remaining end,
			current = function() return w.held end,
			on_cancel = function(listener)
				w.subscriptions = w.subscriptions + 1
				w.listener = listener
				if w.on_cancel then w.on_cancel(listener) end
				return w.receipt
			end,
		},
	}
	function w.done(result) w.results[#w.results + 1] = result end
	function w.start() return w.Phase.start(w.ports, w.options, w.done) end
	function w.authorized() return w.captured.authorized() end
	return w
end

--- @param w table A world whose factory makes the phase require retained ports.
local function pin(w)
	w.ports.archive_factory = { native_ollama_artifact = function() end }
	w.deadline = 9000
	w.options.budget.deadline_ms = function() return w.deadline end
end





-- ==============================
-- ==============================
-- ======= 1/ Refusals ==========
-- ==============================
-- ==============================

local REFUSED = { ok = false, exit_code = -1, status = 0, stdout = "", error = "install_phase_port_unavailable" }

helpers.describe("install phase refusals", function()
	local rows = {
		{ "a port set that is no table", function(w) w.ports = "x" end },
		{ "options that are no table", function(w) w.options = "x" end },
		{ "a missing budget", function(w) w.options.budget = nil end },
		{ "a budget without its remainder", function(w) w.options.budget.remaining_ms = nil end },
		{ "a budget without its currentness", function(w) w.options.budget.current = nil end },
		{ "a budget without cancellation", function(w) w.options.budget.on_cancel = nil end },
		{ "a source that is no function", function(w) w.options.authorized = nil end },
		{ "files without currentness", function(w) w.ports.files = {} end },
		{ "a process port without start", function(w) w.ports.process = {} end },
		{ "an HTTP port without owned requests", function(w) w.ports.http = {} end },
	}
	for _, row in ipairs(rows) do
		helpers.it("refuses " .. row[1], function()
			local w = world()
			row[2](w)
			local operation = w.start()
			helpers.assert_eq(operation.result, REFUSED)
			helpers.assert_eq(operation.started, false)
			helpers.assert_eq(w.results, { REFUSED })
			helpers.assert_eq(w.scoped, nil)
		end)
	end

	helpers.it("answers a refused operation as already settled", function()
		local w = world()
		w.ports = "x"
		local operation = w.Phase.start(w.ports, w.options, "no callback")
		local heard = 0
		helpers.assert_eq(operation:is_settled(), true)
		helpers.assert_eq(operation:cancel(), true)
		helpers.assert_eq(operation:on_settled("x"), false)
		helpers.assert_eq(operation:on_settled(function() heard = heard + 1 end), true)
		helpers.assert_eq(heard, 1)
	end)

	local retained = {
		{ "a factory that is no table", function(w) w.ports.archive_factory = "x" end },
		{ "a factory without the artifact", function(w) w.ports.archive_factory = {} end },
		{ "no deadline", function(w) w.options.budget.deadline_ms = nil end },
		{ "no owned download", function(w) w.ports.http.download_output_owned = nil end },
	}
	for _, row in ipairs(retained) do
		helpers.it("refuses a retained installation with " .. row[1], function()
			local w = world()
			pin(w)
			row[2](w)
			helpers.assert_eq(w.start().result.error, "install_retained_port_unavailable")
			helpers.assert_eq(w.scoped, nil)
		end)
	end
end)





-- ===============================
-- ===============================
-- ======= 2/ Admission ==========
-- ===============================
-- ===============================

helpers.describe("install phase admission", function()
	local rows = {
		{ "a remainder that is no number", function(w) w.remaining = "5" end },
		{ "no remainder", function(w) w.remaining = 0 end },
		{ "a fraction of a millisecond", function(w) w.remaining = 1.5 end },
		{ "a local budget that is no number", function(w) w.options.timeout_ms = "5" end },
		{ "an empty local budget", function(w) w.options.timeout_ms = 0 end },
		{ "a fractional local budget", function(w) w.options.timeout_ms = 1.5 end },
		{ "a withdrawn source", function(w) w.allowed = false end },
		{ "a spent budget authority", function(w) w.held = false end },
		{ "a replaced install directory", function(w) w.fresh = false end },
	}
	for _, row in ipairs(rows) do
		helpers.it("admits nothing with " .. row[1], function()
			local w = world()
			row[2](w)
			w.start()
			helpers.assert_eq(w.authorized(), false)
		end)
	end

	helpers.it("admits one millisecond and subscribes to cancellation once", function()
		local w = world()
		w.remaining, w.options.timeout_ms = 1, 1
		w.start()
		helpers.assert_eq(w.authorized(), true)
		helpers.assert_eq(w.authorized(), true)
		helpers.assert_eq(w.subscriptions, 1)
	end)

	helpers.it("admits nothing while it is still subscribing", function()
		local w = world()
		local inner
		w.on_cancel = function() inner = w.authorized() end
		w.start()
		helpers.assert_eq(w.authorized(), true)
		helpers.assert_eq(inner, false)
		helpers.assert_eq(w.subscriptions, 1)
	end)
end)

helpers.describe("install phase cancellation", function()
	helpers.it("stays refused after a refused subscription", function()
		local w = world()
		w.start()
		w.receipt = false
		helpers.assert_eq(w.authorized(), false)
		w.receipt = true
		helpers.assert_eq(w.authorized(), false)
		helpers.assert_eq(w.subscriptions, 1)
		helpers.assert_eq(w.sources, 0)
	end)

	helpers.it("asks the source nothing once cancelled", function()
		local w = world()
		w.start()
		w.authorized()
		w.listener()
		local asked = w.sources
		helpers.assert_eq(w.authorized(), false)
		helpers.assert_eq(w.sources, asked)
		helpers.assert_eq(w.cancels, 1)
	end)

	helpers.it("accepts a cancellation before the installer answered", function()
		local w = world()
		local heard
		w.on_cancel = function(listener) heard = pcall(listener) end
		w.during_start = function() w.authorized() end
		w.start()
		helpers.assert_eq(heard, true)
		helpers.assert_eq(w.cancels, 1)
	end)

	helpers.it("cancels only an installer still running", function()
		local w = world()
		w.settled = true
		w.receipt = false
		w.during_start = function() w.authorized() end
		w.start()
		w.listener()
		helpers.assert_eq(w.cancels, 0)
	end)
end)





-- =============================
-- =============================
-- ======= 3/ The Ports ========
-- =============================
-- =============================

--- @return table result What the done callback of a stage received.
local function exhausted(call)
	local result
	local operation = call(function(answer) result = answer end)
	helpers.assert_eq(operation.result, result)
	return result.error
end

helpers.describe("install phase stages", function()
	helpers.it("answers an exhausted budget without starting anything", function()
		local w = world()
		pin(w)
		w.start()
		w.remaining = 0
		local options = { timeout_ms = 10, absolute_deadline_ms = 9000 }
		helpers.assert_eq(exhausted(function(done) return w.scoped.process.start("x", {}, options, done) end),
			"install_budget_exhausted")
		helpers.assert_eq(exhausted(function(done) return w.scoped.http.get_owned("u", {}, options, done) end),
			"install_budget_exhausted")
		helpers.assert_eq(exhausted(function(done)
			return w.scoped.http.download_output_owned("u", {}, "t", options, done)
		end), "install_budget_exhausted")
		helpers.assert_eq(#w.started, 0)
	end)

	helpers.it("starts a retained download only under its own deadline", function()
		local w = world()
		pin(w)
		w.start()
		local options = { timeout_ms = 10, absolute_deadline_ms = 9000 }
		local function download() return w.scoped.http.download_output_owned("u", {}, "t", options, function() end) end
		helpers.assert_eq(download(), "download")
		w.deadline = 8999
		helpers.assert_eq(download().result.error, "install_budget_exhausted")
		options.absolute_deadline_ms = nil
		w.deadline = nil
		w.options.budget.deadline_ms = nil
		helpers.assert_eq(#w.started, 1)
	end)

	helpers.it("refuses a download whose deadline cannot be read", function()
		local w = world()
		pin(w)
		w.options.budget.deadline_ms = function() error("gone") end
		w.start()
		local options = { timeout_ms = 10, absolute_deadline_ms = "gone" }
		local operation = w.scoped.http.download_output_owned("u", {}, "t", options, function() end)
		helpers.assert_eq(operation.result.error, "install_budget_exhausted")
	end)

	helpers.it("hands a retained installer the captured budget", function()
		local w = world()
		pin(w)
		local budget = w.options.budget
		local current, deadline, on_cancel = budget.current, budget.deadline_ms, budget.on_cancel
		w.start()
		helpers.assert_eq(w.captured.budget ~= budget, true)
		helpers.assert_eq(w.captured.budget.current == current, true)
		helpers.assert_eq(w.captured.budget.deadline_ms == deadline, true)
		helpers.assert_eq(w.captured.budget.on_cancel == on_cancel, true)
	end)

	helpers.it("offers no download and keeps the budget without a factory", function()
		local w = world()
		w.start()
		helpers.assert_eq(w.scoped.http.download_output_owned, nil)
		helpers.assert_eq(w.captured.budget == w.options.budget, true)
	end)
end)





-- =============================
-- =============================
-- ======= 4/ The Policy =======
-- =============================
-- =============================

local function catalogue()
	local assets = {}
	for _, key in ipairs({ "linux-amd64", "linux-arm64", "macos-universal", "windows-amd64", "windows-arm64" }) do
		assets[key] = { filename = "ollama-" .. key .. ".tgz", sha256 = ("a"):rep(64), bytes = 1, unpacked_bytes = 1 }
	end
	return { schema_version = 1, version = "1.2.3", assets = assets }
end

helpers.describe("install policy", function()
	helpers.it("names one release asset for every supported machine", function()
		local machines = {
			linux = { x86_64 = "linux-amd64", amd64 = "linux-amd64", aarch64 = "linux-arm64", arm64 = "linux-arm64" },
			macos = { x86_64 = "macos-universal", arm64 = "macos-universal" },
			windows = { x86_64 = "windows-amd64", amd64 = "windows-amd64", aarch64 = "windows-arm64",
				arm64 = "windows-arm64" },
		}
		for platform, architectures in pairs(machines) do
			for architecture, key in pairs(architectures) do
				local asset = assert(Policy.asset(catalogue(), platform, architecture))
				helpers.assert_eq(asset.key, key)
				helpers.assert_eq(asset.name, "ollama-" .. key .. ".tgz")
			end
		end
	end)

	helpers.it("reads only a catalogue of its schema", function()
		local later = catalogue()
		later.schema_version = 2
		for _, unreadable in ipairs({ later, "x" }) do
			local asset, reason = Policy.asset(unreadable, "linux", "x86_64")
			helpers.assert_eq(asset, nil)
			helpers.assert_eq(reason, "ollama_release_unreadable")
		end
	end)

	helpers.it("keeps the root and any ordinary name as a path", function()
		helpers.assert_eq(Policy.canonical_posix_path("/"), "/")
		helpers.assert_eq(Policy.canonical_posix_path("/a/mutated/"), "/a/mutated")
		helpers.assert_eq(Policy.canonical_posix_path("/a/./b"), nil)
		helpers.assert_eq(Policy.canonical_posix_path("/a\0b"), nil)
	end)

	helpers.it("refuses an application folder that is no single name", function()
		local asset = assert(Policy.asset(catalogue(), "linux", "x86_64"))
		for _, folder in ipairs({ "", ".", "..", "/x", "x/", "a\0b", "\0a" }) do
			local plan, reason = Policy.posix_plan({ HOME = "/home/u" }, { linux = { folder_name = folder } }, asset)
			helpers.assert_eq(plan, nil)
			helpers.assert_eq(reason, "application_directory_unreadable")
		end
	end)
end)
