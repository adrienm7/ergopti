--- tests/unit/ai/engine/runtime/serving/test_serversc_composition_install.lua

--- ==============================================================================
--- MODULE: Runtime Composition Install And Seal Ports
--- DESCRIPTION:
--- The ports that resolve, verify and install the pinned runtime: what they ask
--- of their owners, and the closed reason of every refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.composition_ports_world")

local eq = helpers.assert_eq
local contains = helpers.assert_contains

--- Asserts one refusal answered at once, by an operation that owns nothing.
local function refused(world, operation, reason)
	eq(world.answers, { { ok = false, error = reason } })
	eq(operation.started, false)
	eq(operation.result, world.answers[1])
	eq(operation:is_settled(), true)
	eq(operation:cancel(), true)
end

local function install(world, change)
	if change then change(world) end
	return World.compose(world).ports.install({}, world.budget, world.authorized, world.done)
end
local function verify(world, fresh, change)
	if change then change(world) end
	return World.compose(world).ports.verify(world.runtime, world.budget, world.authorized, fresh, world.done)
end

helpers.describe("runtime composition: required owners", function()
	local function refuse(path, value, reason)
		local deps = World.deps(World.new())
		local owner = deps
		for index = 1, #path - 1 do owner = owner[path[index]] end
		owner[path[#path]] = value
		local ok, detail = pcall(World.compose, World.new(), deps)
		eq(ok, false, table.concat(path, "."))
		contains(tostring(detail), reason)
	end
	helpers.it("names the owner that is absent or not callable", function()
		local groups = {
			{ "source", "runtime writer/source port unavailable", "current", "publish", "app_capture", "app_current" },
			{ "free_space", "install free-space port unavailable", "free_bytes" },
			{ "listeners", "runtime listener port unavailable", "listening", "owned" },
			{ "seal", "runtime seal port unavailable", "command", "digests", "encode", "matches", "read", "write", "NAME" },
			{ "retention", "runtime retention port unavailable", "stale", "remove" },
		}
		for _, group in ipairs(groups) do
			refuse({ group[1] }, "not a table", group[2])
			for index = 3, #group do refuse({ group[1], group[index] }, 7, group[2]) end
		end
		refuse({ "environment" }, {}, "captured native environment port unavailable")
	end)
	helpers.it("requires dependencies at all", function()
		local ok, detail = pcall(function()
			return helpers.fresh_module("ai.engine.local_servers.runtime_composition").new("dependencies")
		end)
		eq(ok, false)
		contains(tostring(detail), "runtime composition unavailable")
	end)
	helpers.it("refuses a serve row carrying a NUL byte, wherever it is", function()
		refuse({ "serve_environment" }, { "A=\0b" }, "managed serve environment invalid")
		refuse({ "serve_environment" }, { "OLLAMA_NO_CLOUD=1", "B=b\0" }, "managed serve environment invalid")
	end)
end)

helpers.describe("runtime composition: resolution", function()
	local function resolve(change)
		local world = World.new()
		change(world)
		return World.compose(world).ports.resolve("snapshot"), world
	end
	helpers.it("answers the installed runtime of a current source", function()
		local result, world = resolve(function() end)
		eq(result, { status = "installed" })
		eq(world.snapshot, "snapshot")
	end)
	helpers.it("captures nothing for a source or folder that is already lost", function()
		for _, loss in ipairs({ "source_lost_at", "resolver_lost_at" }) do
			local result, world = resolve(function(w) w[loss] = 1 end)
			eq(result, { status = "unavailable" }, loss)
			helpers.assert_nil(world.captured, loss)
		end
		eq(resolve(function(w) w.source_answer = "yes" end), { status = "unavailable" })
	end)
	helpers.it("drops a capture during which the source or folder was lost", function()
		for _, loss in ipairs({ "source_lost_at", "resolver_lost_at" }) do
			local result, world = resolve(function(w) w[loss] = 2 end)
			eq(result, { status = "unavailable" }, loss)
			helpers.assert_not_nil(world.captured, loss)
		end
	end)
end)

helpers.describe("runtime composition: verification", function()
	helpers.it("answers a refusal to whoever listens to it", function()
		local world = World.new()
		world.lost_at = 1
		local operation = verify(world, true)
		refused(world, operation, "runtime_source_changed")
		local heard = 0
		eq(operation:on_settled(function() heard = heard + 1 end), true)
		eq(heard, 1)
		eq(operation:on_settled("listener"), false)
		eq(operation:on_settled(function() error("fixture listener") end), true)
	end)
	helpers.it("treats a raising or merely truthy authorization as withdrawn", function()
		for _, lost in ipairs({ "raise", "yes" }) do
			local world = World.new()
			world.lost_at, world.lost = 1, lost
			refused(world, verify(world, true), "runtime_source_changed")
			helpers.assert_nil(world.hash)
		end
	end)
	helpers.it("refuses a plan or a tree it cannot name", function()
		local broken = {
			function(world) world.plan = nil end,
			function(world) world.plan.asset = nil end,
			function(world) world.plan.parent = nil end,
			function(world) world.plan.directory = nil end,
			function(world) world.tree = {} end,
			function(world) world.tree = "files" end,
			function(world) world.runtime = nil end,
			function(world) world.runtime = { files = {} } end,
		}
		for _, change in ipairs(broken) do
			local world = World.new()
			refused(world, verify(world, true, change), "runtime_seal_plan_unavailable")
			helpers.assert_nil(world.hash)
		end
	end)
	helpers.it("hashes within what remains of the budget", function()
		for _, left in ipairs({ 0, -1, "5", false }) do
			local world = World.new()
			world.left = left
			refused(world, verify(world, true), "runtime_timeout")
			helpers.assert_nil(world.hash)
		end
		for left, timeout in pairs({ [1] = 1, [99] = 99, [500] = 100 }) do
			local world = World.new()
			world.left = left
			eq(verify(world, true).name, "hash")
			eq(world.hash.options.timeout_ms, timeout)
			eq(world.hash.options.authorized, world.authorized)
			eq(world.hash.args, world.tree)
		end
	end)
end)

helpers.describe("runtime composition: seal verdicts", function()
	local function hashed(fresh, change, answer)
		local world = World.new()
		if change then change(world) end
		verify(world, fresh)
		world.hash.done(answer or { digests = { "digest" } })
		return world
	end
	helpers.it("answers nobody once the source is withdrawn during the hash", function()
		for _, fresh in ipairs({ true, false }) do
			local world = hashed(fresh, function(w) w.lost_at, w.matching = 2, false end)
			eq(world.answers, {})
			helpers.assert_nil(world.sealed)
			eq(world.removed, {})
		end
	end)
	helpers.it("reports a tree that could not be hashed", function()
		local world = hashed(true, nil, { reason = "hash_failed" })
		eq(world.answers, { { ok = false, error = "hash_failed" } })
		eq(world.logged("warn", "could not be hashed (hash_failed)"), 1)
		helpers.assert_nil(world.sealed)
	end)
	helpers.it("seals a fresh tree with its archive digest", function()
		local world = hashed(true)
		eq(world.answers, { { ok = true } })
		eq(world.encoded, { tree = World.TREE, digests = { "digest" }, archive = "archive digest" })
		eq(world.sealed, { path = World.RELEASE .. "/tree.seal", text = "rendered seal" })
		eq(world.logged("info", "Sealing the managed Ollama runtime (2 files)"), 1)
		eq(world.logged("info", "runtime sealed"), 1)
	end)
	helpers.it("reports a seal that was not written, once", function()
		for _, change in ipairs({ function(w) w.rendered = false end, function(w) w.seal_accepted = false end }) do
			local world = hashed(true, change)
			eq(world.answers, { { ok = false, error = "runtime_seal_write_refused" } })
			eq(world.logged("error", "could not be written to " .. World.RELEASE .. "/tree.seal"), 1)
		end
	end)
	helpers.it("admits a reused tree that matches its seal", function()
		local world = hashed(false)
		eq(world.answers, { { ok = true } })
		eq(world.compared, { text = "seal text", tree = World.TREE, digests = { "digest" }, archive = "archive digest" })
		eq(world.logged("info", "Verifying the managed Ollama runtime"), 1)
		eq(world.logged("info", "runtime verified"), 1)
	end)
	helpers.it("removes the release folder of an altered tree", function()
		local world = hashed(false, function(w) w.matching, w.mismatch = false, "seal_differs" end)
		eq(world.answers, { { ok = false, error = "seal_differs" } })
		eq(#world.removed, 1)
		eq(world.removed[1].paths, { World.RELEASE })
		eq(world.removed[1].timeout, 100)
		eq(world.logged("error", "does not match its seal (seal_differs)"), 1)
	end)
	helpers.it("removes an unsealed tree, one removal at a time", function()
		local world = World.new()
		world.seal_text, world.seal_missing = nil, nil
		local settled = false
		world.removal = { is_settled = function() return settled end }
		local ports = World.compose(world).ports
		local function again() ports.verify(world.runtime, world.budget, world.authorized, false, world.done) end
		again()
		eq(world.answers, { { ok = false, error = "runtime_seal_unreadable" } })
		eq(world.logged("error", "has no readable seal"), 1)
		again()
		eq(#world.removed, 1, "the first removal still runs")
		settled = true
		again()
		eq(#world.removed, 2)
	end)
end)

helpers.describe("runtime composition: installation", function()
	helpers.it("starts no phase when the source is withdrawn at any check", function()
		eq(install(World.new()).name, "phase")
		-- At the request, while the plan is read, and while the volume is measured.
		local reasons = { "runtime_source_changed", "runtime_asset_unavailable", "runtime_source_changed" }
		for at, reason in ipairs(reasons) do
			local world = World.new()
			world.lost_at = at
			refused(world, install(world), reason)
			helpers.assert_nil(world.phase, "withdrawn at check " .. at)
			helpers.assert_nil(world.admission, "withdrawn at check " .. at)
		end
	end)
	helpers.it("measures nothing without a pinned asset", function()
		for _, plan in ipairs({ false, "plan", { parent = World.RELEASE } }) do
			local world = World.new()
			world.plan = plan
			refused(world, install(world), "runtime_asset_unavailable")
			helpers.assert_nil(world.measured)
		end
	end)
	helpers.it("passes on the reason its files were not admitted", function()
		for reason, expected in pairs({ folder_replaced = "folder_replaced", [false] = "runtime_file_admission_unavailable" }) do
			local world = World.new()
			world.files, world.files_reason = false, reason or nil
			refused(world, install(world), expected)
			helpers.assert_nil(world.phase)
		end
	end)
	helpers.it("reports the phase outcome without any window", function()
		local world = World.new()
		install(world)
		helpers.assert_nil(world.phase.options.on_progress)
		world.phase.done({ ok = true })
		eq(world.answers, { { ok = true } })
	end)
	helpers.it("shows the download and its outcome in the install window", function()
		local world, finished = World.new(), {}
		local port = { transfer = function() end, finished = function(result) finished[#finished + 1] = result end }
		world.install_window = function(asset) world.window_asset = asset; return port end
		install(world)
		eq(world.window_asset, world.plan.asset)
		eq(world.phase.options.on_progress, port.transfer)
		world.phase.done({ ok = false, error = "transfer" })
		eq(finished, { { ok = false, error = "transfer" } })
		eq(world.answers, finished)
		eq(world.logged("error", "install window"), 0)
	end)
	helpers.it("installs without a window that raised, refused or did not open", function()
		local cases = {
			{ window = function() error("no display") end, logged = "window raised" },
			{ window = function() return nil end },
			{ window = function() return { finished = function() error("closed") end } end, logged = "refused its outcome" },
		}
		for _, case in ipairs(cases) do
			local world = World.new()
			world.install_window = case.window
			install(world)
			helpers.assert_nil(world.phase.options.on_progress)
			world.phase.done({ ok = true })
			eq(world.answers, { { ok = true } })
			eq(world.logged("error", case.logged or "install window"), case.logged and 1 or 0)
		end
	end)
end)
