--- tests/unit/ai/adapters/test_managed_ollama_pull_owned_cleanup.lua

--- ==============================================================================
--- MODULE: Source Bound Pull Anchor And Explicit Cleanup
--- DESCRIPTION:
--- Drives the version two pull, its anchored operation directory and the fresh
--- cleanup worker over an in-memory private file system: exact identities,
--- ordered removals, refusal reasons and the slot release conditions.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local PYTHON = "/native/python3"
local UID = 501
local OPERATION = string.rep("a", 32)

local SCOPE = { "ai.adapters.managed_ollama_pull", "core.fs.adapters.file_system", "core.fs.engine.dir",
	"core.crypto.crypto", "core.logger.engine.logger" }

local function digest(bytes)
	local sum = #bytes
	for index = 1, #bytes do sum = (sum * 31 + bytes:byte(index)) % 2147483647 end
	return string.format("%064x", sum)
end

local function with_pull(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { files = {}, temps = 0, nonces = 0, inode = 100, removals = {}, rmdirs = {}, device = 1,
			read_status = {}, remove_calls = 0 }
		function world.put(path, bytes, changes)
			world.inode = world.inode + 1
			local file = { bytes = bytes, ino = world.inode, dev = world.device, mode = "file", uid = UID, nlink = 1,
				permissions = "rw-------" }
			for key, value in pairs(changes or {}) do file[key] = value end
			world.files[path] = file
			return file
		end
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["core.crypto.crypto"] = { sha256_bytes = function(bytes)
			if world.digest then return world.digest(bytes) end
			return digest(bytes)
		end }
		package.loaded["core.fs.engine.dir"] = { collect_private = function(path, maximum)
			if world.listing then return world.listing(path, maximum) end
			local names = {}
			for name in pairs(world.files) do
				local leaf = name:sub(1, #path + 1) == path .. "/" and name:sub(#path + 2)
				if leaf and not leaf:find("/", 1, true) then names[#names + 1] = leaf end
			end
			table.sort(names)
			return { names = names, truncated = #names > maximum }
		end }
		package.loaded["core.fs.adapters.file_system"] = {
			exists = function(path) return world.missing ~= path:match("[^/]+$") end,
			read_with_status = function(path)
				local name = path:match("[^/]+$")
				if name == "proxy_policy.json" then return '{"max_proxy_bytes":4096}', "ok" end
				if name == "network-retry.sh" then
					return "CURL_CONNECT_TIMEOUT_SEC=30\nCURL_STALL_SEC=60\nCURL_MAX_TIME_SEC=600\n", "ok"
				end
				local file = world.files[path]
				if not file then return nil, "absent" end
				local bytes, status = file.bytes, world.read_status[path] or "ok"
				if world.raw and world.raw[path] then bytes = world.raw[path] end
				if world.on_read then world.on_read(path) end
				return bytes, status
			end,
			create_secure_temp_file = function()
				world.temps = world.temps + 1
				if world.temp_refused == world.temps then error("refused") end
				local path = world.paths and world.paths[world.temps] or "/private/r" .. world.temps
				world.put(path, "", world.temp_shape and world.temp_shape[world.temps])
				return path
			end,
			classify_no_follow = function(path)
				if world.on_classify then world.on_classify(path) end
				if world.classify and world.classify[path] then return table.unpack(world.classify[path], 1, 2) end
				local file = world.files[path]
				if not file then return nil, "absent" end
				return { mode = file.mode, dev = file.dev, ino = file.ino, uid = file.uid, nlink = file.nlink,
					permissions = file.permissions, size = file.size or #(file.bytes or "") }, "ok"
			end,
			remove_if_unchanged = function(path, expected, _, fence)
				world.remove_calls = world.remove_calls + 1
				if world.refuse_removal == path then return false end
				if world.on_remove then world.on_remove(path) end
				if world.remove and world.remove[path] then return world.remove[path]() end
				local file = world.files[path]
				if not file or file.bytes ~= expected.content or not fence() then return false end
				world.removals[#world.removals + 1] = path
				world.files[path] = nil
				return true
			end,
		}
		package.loaded["ai.adapters.managed_ollama_pull"] = nil
		local adapter = helpers.load_with_stubs("ai.adapters.managed_ollama_pull", { host = { uuid = function()
			if world.uuid then return world.uuid() end
			world.nonces = world.nonces + 1
			return string.format("%08d-abcd-4321-abcd-123456789abc", world.nonces)
		end } })
		hs.fs.rmdir = function(path)
			if world.rmdir_refused then return false end
			world.rmdirs[#world.rmdirs + 1] = path
			world.files[path] = nil
			return true
		end
		body(adapter, world)
	end)
end

local function task(accept)
	local value = {}
	function value:setInput(input)
		self.input = input
		if accept == false then return false end
		return self
	end
	return value
end

--- Prepares, binds and dispatches one owned pull.
local function dispatched(adapter, world)
	local handle = adapter.prepare_owned("owned/model:tiny", 11434, PYTHON)
	local exact = task()
	helpers.assert_true(handle.bind_input(exact))
	helpers.assert_true(adapter.mark_start_attempted(exact))
	local input = Json.decode(handle.input)
	local pull = { handle = handle, task = exact, nonce = input.nonce, receipt = input.receipt_path,
		anchor = input.anchor.path, directory = input.anchor.path .. ".operation" }

	--- Writes the original worker receipt into its reserved file.
	function pull.receipt_write(changes)
		local value = { version = 1, nonce = pull.nonce, state = "retired", worker_status = 0, source_admitted = true,
			listener_bound = true, request_reaped = true, daemon_operation_retired = true, operation = OPERATION,
			source_commit = string.rep("b", 40), binary_sha256 = string.rep("c", 64), asset_sha256 = string.rep("d", 64) }
		for key, change in pairs(changes or {}) do value[key] = change end
		world.files[pull.receipt].bytes = Json.encode(value)
	end

	--- Writes the operation directory and seals the anchor over it.
	function pull.seal(changes)
		changes = changes or {}
		world.put(pull.directory, nil, { mode = "directory", permissions = "rwx------" })
		local refs = {}
		for _, name in ipairs({ "authority", "window" }) do
			local path = pull.directory .. "/" .. name .. ".json"
			local file = world.put(path, name .. " content")
			refs[name] = { path = path, device = "1", inode = tostring(file.ino), sha256 = digest(file.bytes) }
		end
		local directory = world.files[pull.directory]
		local value = { version = 1, nonce = pull.nonce, operation = OPERATION,
			directory = { path = pull.directory, device = "1", inode = tostring(directory.ino) },
			authority = refs.authority, window = refs.window }
		if changes.value then changes.value(value) end
		world.files[pull.anchor].bytes = Json.encode(value)
		pull.authority, pull.window = pull.directory .. "/authority.json", pull.directory .. "/window.json"
	end
	return pull
end

local function refused(adapter, pull, status, expected)
	local settled, reason = adapter.retire(pull.task, status)
	helpers.assert_eq(settled, false, expected)
	helpers.assert_eq(reason, expected)
end

helpers.describe("owned pull preparation", function()
	helpers.it("anchors a version two input on a second private file", function()
		with_pull(function(adapter, world)
			local handle, ready = adapter.prepare_owned("owned/model:tiny", 11434, PYTHON)
			helpers.assert_eq(ready, true)
			helpers.assert_eq(handle.executable, PYTHON)
			helpers.assert_eq(handle.arguments[1], "-IB")
			helpers.assert_eq(handle.input:sub(-1), "\n")
			local input = Json.decode(handle.input)
			local anchor = world.files["/private/r2"]
			helpers.assert_eq(input.version, 2)
			helpers.assert_eq(input.receipt_path, "/private/r1")
			helpers.assert_eq(input.anchor, { path = "/private/r2", device = "1", inode = tostring(anchor.ino) })
			helpers.assert_eq(input.model, "owned/model:tiny")
		end)
	end)

	helpers.it("keeps the base owner when preparation or the anchor file fails", function()
		with_pull(function(adapter, world)
			world.missing = "managed_ollama_pull.py"
			local handle, ready = adapter.prepare_owned("m", 11434, PYTHON)
			helpers.assert_nil(handle)
			helpers.assert_eq(ready, false)
		end)
		with_pull(function(adapter, world)
			world.temp_refused = 2
			local base, ready = adapter.prepare_owned("m", 11434, PYTHON)
			helpers.assert_eq(ready, false)
			helpers.assert_eq(Json.decode(base.input).version, 1)
		end)
		with_pull(function(adapter, world)
			world.temp_shape = { { bytes = "x" } }
			local base, ready = adapter.prepare_owned("m", 11434, PYTHON)
			helpers.assert_eq(ready, false)
			helpers.assert_nil(base.input)
		end)
	end)

	helpers.it("requires fresh private files before sealing version two", function()
		local shapes = { { permissions = "rw-r--r--" }, { nlink = 2 }, { uid = -1 }, { uid = 1.5 }, { dev = -1 },
			{ ino = 0 }, { ino = 1.5 }, { dev = 9007199254740992.0 }, { size = 1 }, { size = -1 }, { size = "0" }, { mode = "link" } }
		for index, shape in ipairs(shapes) do
			with_pull(function(adapter, world)
				world.temp_shape = { nil, shape }
				local handle, ready = adapter.prepare_owned("m", 11434, PYTHON)
				helpers.assert_true(handle ~= nil, "case " .. index)
				helpers.assert_eq(ready, false, "case " .. index)
				helpers.assert_nil(handle.input)
			end)
			with_pull(function(adapter, world)
				world.temp_shape = { shape }
				local _, ready = adapter.prepare_owned("m", 11434, PYTHON)
				helpers.assert_eq(ready, false, "original case " .. index)
			end)
		end
	end)

	helpers.it("registers the owned handle on the bound task, even after a refused input", function()
		for _, accept in ipairs({ true, false }) do
			with_pull(function(adapter, world)
				local handle = adapter.prepare_owned("m", 11434, PYTHON)
				local exact = task(accept or false)
				helpers.assert_eq(handle.bind_input(exact), accept)
				helpers.assert_eq(handle.bind_input(task()), false)
				helpers.assert_eq(adapter.rollback(exact), true)
				helpers.assert_eq(world.removals, { "/private/r1", "/private/r2" })
			end)
		end
	end)

	helpers.it("rolls back only before dispatch and keeps the anchor until the receipt goes", function()
		with_pull(function(adapter, world)
			local handle = adapter.prepare_owned("m", 11434, PYTHON)
			local exact = task()
			handle.bind_input(exact)
			world.refuse_removal = "/private/r1"
			helpers.assert_eq(adapter.rollback(exact), false)
			helpers.assert_eq(world.removals, {})
			world.refuse_removal = nil
			helpers.assert_eq(handle.mark_start_attempted(), true)
			helpers.assert_eq(handle.mark_start_attempted(), false)
			helpers.assert_eq(handle.rollback(), false)
			helpers.assert_eq(handle.bind_input(task()), false)
		end)
	end)
end)

helpers.describe("owned pull settlement", function()
	local function case(name, body)
		helpers.it(name, function()
			with_pull(function(adapter, world)
				local pull = dispatched(adapter, world)
				body(adapter, world, pull)
			end)
		end)
	end

	case("retires a pre submission refusal with an empty anchor", function(adapter, world, pull)
		pull.receipt_write({ operation = "", worker_status = 1 })
		helpers.assert_eq(adapter.retire(pull.task, 1), true)
		helpers.assert_eq(world.removals, { pull.receipt, pull.anchor })
		helpers.assert_eq(adapter.retire(pull.task, 1), true)
	end)

	case("retires the material directory, then the receipt, then the anchor", function(adapter, world, pull)
		pull.seal()
		pull.receipt_write()
		helpers.assert_eq(adapter.retire(pull.task, 0), true)
		helpers.assert_eq(world.removals, { pull.authority, pull.window, pull.receipt, pull.anchor })
		helpers.assert_eq(world.rmdirs, { pull.directory })
		helpers.assert_nil(adapter.prepare_cleanup(pull.task))
	end)

	case("refuses an empty anchor after dispatch", function(adapter, _, pull)
		pull.receipt_write()
		refused(adapter, pull, 0, "anchor_empty_after_dispatch")
	end)

	case("refuses an unreadable or replaced anchor", function(adapter, world, pull)
		pull.receipt_write()
		world.files[pull.anchor].ino = 999
		refused(adapter, pull, 0, "anchor_unreadable")
	end)

	case("refuses an anchor of another operation", function(adapter, _, pull)
		pull.seal({ value = function(value) value.operation = string.rep("f", 32) end })
		pull.receipt_write()
		refused(adapter, pull, 0, "anchor_invalid")
	end)

	case("refuses a receipt that does not match the callback and keeps it", function(adapter, world, pull)
		pull.seal()
		pull.receipt_write()
		refused(adapter, pull, 5, "receipt_not_retired(state=retired, worker_status=0, callback=5, admitted=true, retired=true)")
		helpers.assert_eq(world.removals, {})
	end)

	case("reports an unreadable receipt whose size changed or inode moved", function(adapter, world, pull)
		pull.receipt_write()
		world.files[pull.receipt].size = #world.files[pull.receipt].bytes + 1
		refused(adapter, pull, 0, "receipt_unreadable")
		world.files[pull.receipt].size = nil
		world.files[pull.receipt].uid = UID + 1
		refused(adapter, pull, 0, "receipt_unreadable")
	end)

	case("fixes the first accepted callback status", function(adapter, world, pull)
		pull.seal()
		pull.receipt_write()
		world.rmdir_refused = true
		refused(adapter, pull, 0, "operation_files_not_removed")
		refused(adapter, pull, 1, "callback_status_changed")
		world.rmdir_refused = false
		helpers.assert_eq(adapter.retire(pull.task, 0), true)
		helpers.assert_eq(world.rmdirs, { pull.directory })
	end)

	case("retries a refused receipt or anchor removal", function(adapter, world, pull)
		pull.seal()
		pull.receipt_write()
		world.refuse_removal = pull.receipt
		refused(adapter, pull, 0, "receipt_not_removed")
		world.refuse_removal = pull.anchor
		refused(adapter, pull, 0, "anchor_not_removed")
		world.refuse_removal = nil
		helpers.assert_eq(adapter.retire(pull.task, 0), true)
	end)

	for _, case_value in ipairs({
		{ "an unexpected entry", function(world, pull) world.put(pull.directory .. "/extra", "x") end },
		{ "a missing entry", function(world, pull) world.files[pull.window] = nil end },
		{ "a changed content", function(world, pull) world.files[pull.window].bytes = "window conten?" end },
		{ "a foreign owner", function(world, pull) world.files[pull.authority].uid = 502 end },
		{ "a moved inode", function(world, pull) world.files[pull.authority].ino = 4242 end },
		{ "a moved device", function(world, pull) world.files[pull.authority].dev = 2 end },
		{ "a public file", function(world, pull) world.files[pull.authority].permissions = "rw-r--r--" end },
		{ "an oversized file", function(world, pull) world.files[pull.authority].size = 16385 end },
		{ "a public directory", function(world, pull) world.files[pull.directory].permissions = "rwxr-xr-x" end },
		{ "a foreign directory", function(world, pull) world.files[pull.directory].uid = 502 end },
		{ "a moved directory", function(world, pull) world.files[pull.directory].ino = 4242 end },
		{ "a directory device", function(world, pull) world.files[pull.directory].dev = 2 end },
		{ "a truncated listing", function(world) world.listing = function()
			return { names = { "authority.json", "window.json" }, truncated = true }
		end end },
		{ "a failing listing", function(world) world.listing = function() error("refused") end end },
		{ "a failing digest", function(world) world.digest = function() error("refused") end end },
	}) do
		case("removes nothing with " .. case_value[1], function(adapter, world, pull)
			pull.seal()
			pull.receipt_write()
			case_value[2](world, pull)
			refused(adapter, pull, 0, "operation_files_mismatch")
			helpers.assert_eq(world.removals, {})
			helpers.assert_eq(world.rmdirs, {})
		end)
	end

	case("asks for a two entry census", function(adapter, world, pull)
		pull.seal()
		pull.receipt_write()
		local asked = {}
		world.listing = function(path, maximum)
			asked[#asked + 1] = maximum
			local names = {}
			for _, name in ipairs({ "authority.json", "window.json" }) do
				if world.files[path .. "/" .. name] then names[#names + 1] = name end
			end
			return { names = names, truncated = false }
		end
		helpers.assert_eq(adapter.retire(pull.task, 0), true)
		helpers.assert_eq(asked[1], 2)
		helpers.assert_eq(asked[#asked], 1, "an empty census still asks for one entry")
	end)
end)

helpers.describe("explicit managed cleanup", function()
	--- Leaves a pull pending with status 78 behind a sealed anchor.
	local function pending(body)
		with_pull(function(adapter, world)
			local pull = dispatched(adapter, world)
			pull.seal()
			pull.receipt_write({ state = "pending", worker_status = 78, daemon_operation_retired = false })
			helpers.assert_eq(adapter.retire(pull.task, 78), false)
			body(adapter, world, pull)
		end)
	end

	--- Dispatches one fresh cleanup worker.
	local function cleanup_worker(adapter, pull)
		local handle, ready = adapter.prepare_cleanup(pull.task)
		helpers.assert_eq(ready, true)
		local worker = task()
		helpers.assert_eq(handle.bind_input(worker), true)
		helpers.assert_eq(handle.mark_start_attempted(), true)
		return handle, worker, Json.decode(handle.input)
	end

	local function answer(world, pull, input, state, status, changes)
		local value = { version = 1, nonce = input.nonce, original_nonce = pull.nonce, original_worker_status = 78,
			operation = OPERATION, authority_sha256 = digest("authority content"),
			window_sha256 = digest("window content"), state = state, worker_status = status, request_reaped = true,
			daemon_operation_retired = state == "retired", source_admitted = true, listener_bound = true }
		for key, change in pairs(changes or {}) do value[key] = change end
		world.files[input.receipt_path].bytes = Json.encode(value)
	end

	helpers.it("builds a fresh request bound to the original anchor and receipt", function()
		pending(function(adapter, world, pull)
			local handle, ready = adapter.prepare_cleanup(pull.task)
			helpers.assert_eq(ready, true)
			helpers.assert_eq(handle.executable, PYTHON)
			local script = pull.handle.arguments[2]:gsub("/managed_ollama_pull%.py$", "/managed_ollama_cleanup.py")
			helpers.assert_eq(handle.arguments, { "-IB", script, "--mode", "explicit-cleanup", "--timeout", "600" })
			helpers.assert_eq(handle.input:sub(-1), "\n")
			local input = Json.decode(handle.input)
			local anchor = world.files[pull.anchor]
			helpers.assert_true(input.nonce ~= pull.nonce)
			helpers.assert_eq(input, { version = 1, nonce = input.nonce, original_nonce = pull.nonce,
				original_worker_status = 78, operation = OPERATION, receipt_path = "/private/r3",
				anchor = { path = pull.anchor, device = "1", inode = tostring(anchor.ino), sha256 = digest(anchor.bytes) } })
		end)
	end)

	helpers.it("offers cleanup only after a status 78 and one worker at a time", function()
		with_pull(function(adapter, world)
			local pull = dispatched(adapter, world)
			pull.seal()
			pull.receipt_write({ state = "pending", worker_status = 78, daemon_operation_retired = false })
			helpers.assert_nil(adapter.prepare_cleanup(pull.task), "no 78 received yet")
			adapter.retire(pull.task, 1)
			helpers.assert_nil(adapter.prepare_cleanup(pull.task))
			adapter.retire(pull.task, 78)
			helpers.assert_true(adapter.prepare_cleanup(pull.task) ~= nil)
			helpers.assert_nil(adapter.prepare_cleanup({}))
		end)
		pending(function(adapter, _, pull)
			cleanup_worker(adapter, pull)
			local handle, ready = adapter.prepare_cleanup(pull.task)
			helpers.assert_nil(handle)
			helpers.assert_eq(ready, false)
			refused(adapter, pull, 78, "cleanup_running")
		end)
	end)

	helpers.it("refuses to build a request from unusable state", function()
		local cases = {
			function(world, pull) world.files[pull.receipt].bytes = "{}" end,
			function(world, pull) world.files[pull.anchor].bytes = "{}" end,
			function(world) world.digest = function() return string.rep("g", 64) end end,
			function(world) world.digest = function() return string.rep("a", 63) end end,
			function(world) world.digest = function() return 5 end end,
			function(world) world.uuid = function() error("refused") end end,
			function(world) world.uuid = function() return 5 end end,
			function(world) world.uuid = function() return string.rep("a", 35) end end,
			function(world) world.uuid = function() return string.rep("a", 35) .. "_" end end,
			function(world, pull) world.uuid = function() return pull.nonce end end,
			function(world) world.temp_refused = 3 end,
		}
		for index, arrange in ipairs(cases) do
			pending(function(adapter, world, pull)
				arrange(world, pull)
				local handle, ready = adapter.prepare_cleanup(pull.task)
				helpers.assert_nil(handle, "case " .. index)
				helpers.assert_eq(ready, false)
			end)
		end
	end)

	helpers.it("never reuses a nonce and pins the first observed anchor and receipt", function()
		pending(function(adapter, world, pull)
			world.uuid = function() return "99999999-abcd-4321-abcd-123456789abc" end
			local first = adapter.prepare_cleanup(pull.task)
			helpers.assert_true(first ~= nil)
			helpers.assert_nil(adapter.prepare_cleanup(pull.task))
		end)
		for _, path in ipairs({ "receipt", "anchor" }) do
			pending(function(adapter, world, pull)
				helpers.assert_true(adapter.prepare_cleanup(pull.task) ~= nil)
				local file = world.files[pull[path]]
				file.bytes = file.bytes .. " "
				helpers.assert_nil(adapter.prepare_cleanup(pull.task), path)
			end)
		end
	end)

	helpers.it("returns the partial worker when the request cannot be prepared", function()
		for _, arrange in ipairs({ function(world) world.temp_shape = { nil, nil, { permissions = "rw-r--r--" } } end,
			function(world) world.temp_shape = { nil, nil, { bytes = "x" } } end,
			function(world) world.missing = "managed_ollama_cleanup.py" end }) do
			pending(function(adapter, world, pull)
				arrange(world)
				local handle, ready = adapter.prepare_cleanup(pull.task)
				helpers.assert_true(handle ~= nil)
				helpers.assert_eq(ready, false)
				helpers.assert_nil(handle.input)
				helpers.assert_eq(handle.bind_input(task()), false)
			end)
		end
	end)

	helpers.it("binds one task once and rolls the worker back before dispatch", function()
		pending(function(adapter, world, pull)
			local handle = adapter.prepare_cleanup(pull.task)
			helpers.assert_eq(handle.bind_input(nil), false)
			local worker = task()
			helpers.assert_eq(handle.bind_input(worker), true)
			helpers.assert_eq(worker.input, handle.input)
			helpers.assert_eq(handle.bind_input(task()), false)
			local receipt = Json.decode(handle.input).receipt_path
			world.refuse_removal = receipt
			helpers.assert_eq(handle.rollback(), false)
			refused(adapter, pull, 78, "cleanup_running")
			world.refuse_removal = nil
			helpers.assert_eq(handle.rollback(), true)
			helpers.assert_eq(handle.mark_start_attempted(), false)
			helpers.assert_eq(adapter.finish_cleanup(pull.task, worker, 0), false)
			local second = adapter.prepare_cleanup(pull.task)
			helpers.assert_eq(second.bind_input(worker), true)
			helpers.assert_eq(second.mark_start_attempted(), true)
			helpers.assert_eq(second.mark_start_attempted(), false)
			helpers.assert_eq(second.rollback(), false)
		end)
		pending(function(adapter, _, pull)
			local first = adapter.prepare_cleanup(pull.task)
			local second = adapter.prepare_cleanup(pull.task)
			helpers.assert_eq(first.bind_input(task()), true)
			helpers.assert_eq(second.bind_input(task()), false, "another cleanup is running")
		end)
		pending(function(adapter, _, pull)
			local handle = adapter.prepare_cleanup(pull.task)
			local worker = task(false)
			helpers.assert_eq(handle.bind_input(worker), false)
			refused(adapter, pull, 78, "cleanup_running")
		end)
	end)

	helpers.it("does not settle a worker that is undispatched, foreign or unproven", function()
		pending(function(adapter, world, pull)
			local handle = adapter.prepare_cleanup(pull.task)
			local worker = task()
			handle.bind_input(worker)
			local results = table.pack(adapter.finish_cleanup(pull.task, worker, 0))
			helpers.assert_eq({ results[1], results[2] }, { false, false })
			handle.mark_start_attempted()
			results = table.pack(adapter.finish_cleanup(pull.task, worker, 0))
			helpers.assert_eq({ results[1], results[2] }, { false, false }, "empty receipt")
			answer(world, pull, Json.decode(handle.input), "retired", 0)
			for _, pair in ipairs({ { {}, worker }, { pull.task, {} } }) do
				local retired, closed = adapter.finish_cleanup(pair[1], pair[2], 0)
				helpers.assert_eq(retired, false)
				helpers.assert_eq(closed, false)
			end
			helpers.assert_eq(adapter.finish_cleanup(pull.task, worker, 130), false)
			helpers.assert_eq(world.removals, {})
		end)
	end)

	helpers.it("closes a pending answer, keeps the slot and allows a successor", function()
		pending(function(adapter, world, pull)
			local _, worker, input = cleanup_worker(adapter, pull)
			answer(world, pull, input, "pending", 78)
			local retired, closed = adapter.finish_cleanup(pull.task, worker, 78)
			helpers.assert_eq(retired, false)
			helpers.assert_eq(closed, true)
			helpers.assert_eq(world.removals, { input.receipt_path })
			helpers.assert_eq(world.rmdirs, {})
			local retired_again, closed_again = adapter.finish_cleanup(pull.task, worker, 78)
			helpers.assert_eq(retired_again, false)
			helpers.assert_eq(closed_again, false)
			local _, second = cleanup_worker(adapter, pull)
			helpers.assert_true(second ~= worker)
		end)
	end)

	helpers.it("releases the original slot after an acknowledged retirement", function()
		for _, status in ipairs({ 0, 130 }) do
			pending(function(adapter, world, pull)
				local _, worker, input = cleanup_worker(adapter, pull)
				answer(world, pull, input, "retired", status)
				local retired, closed = adapter.finish_cleanup(pull.task, worker, status)
				helpers.assert_eq(retired, true)
				helpers.assert_eq(closed, true)
				helpers.assert_eq(world.removals, { pull.authority, pull.window, input.receipt_path, pull.receipt, pull.anchor })
				helpers.assert_eq(world.rmdirs, { pull.directory })
				helpers.assert_eq(adapter.retire(pull.task, 0), true)
				helpers.assert_nil(adapter.prepare_cleanup(pull.task))
				local after_retired = adapter.finish_cleanup(pull.task, worker, status)
				helpers.assert_eq(after_retired, false)
			end)
		end
	end)

	helpers.it("retries each refused removal with the same acknowledged status", function()
		pending(function(adapter, world, pull)
			local _, worker, input = cleanup_worker(adapter, pull)
			answer(world, pull, input, "retired", 0)
			for _, refusal in ipairs({ pull.authority, input.receipt_path, pull.receipt, pull.anchor }) do
				world.refuse_removal = refusal
				local retired, closed = adapter.finish_cleanup(pull.task, worker, 0)
				helpers.assert_eq(retired, false, refusal)
				helpers.assert_eq(closed, false, refusal)
				helpers.assert_eq(adapter.finish_cleanup(pull.task, worker, 130), false, "status is fixed")
			end
			world.refuse_removal = nil
			helpers.assert_eq(adapter.finish_cleanup(pull.task, worker, 0), true)
		end)
	end)

	helpers.it("keeps every file when the original receipt or anchor changed", function()
		for _, name in ipairs({ "receipt", "anchor" }) do
			pending(function(adapter, world, pull)
				local _, worker, input = cleanup_worker(adapter, pull)
				answer(world, pull, input, "retired", 0)
				local file = world.files[pull[name]]
				file.bytes = file.bytes .. " "
				local retired, closed = adapter.finish_cleanup(pull.task, worker, 0)
				helpers.assert_eq(retired, false, name)
				helpers.assert_eq(closed, false, name)
				helpers.assert_true(world.files[pull.receipt] ~= nil)
				helpers.assert_true(world.files[pull.anchor] ~= nil)
			end)
		end
	end)

	helpers.it("removes no material when the operation directory no longer matches", function()
		pending(function(adapter, world, pull)
			local _, worker, input = cleanup_worker(adapter, pull)
			answer(world, pull, input, "retired", 0)
			world.files[pull.window].bytes = "changed"
			helpers.assert_eq(adapter.finish_cleanup(pull.task, worker, 0), false)
			helpers.assert_eq(world.removals, {})
		end)
	end)
end)

--- Dispatches one owned pull over a sealed directory and an accepted receipt.
local function sealed(body, arrange)
	with_pull(function(adapter, world)
		if arrange then arrange(world) end
		local pull = dispatched(adapter, world)
		pull.seal()
		pull.receipt_write()
		body(adapter, world, pull)
	end)
end

local function unsettled(adapter, pull)
	helpers.assert_eq(adapter.retire(pull.task, 0), false)
end

helpers.describe("owned identity boundaries", function()
	helpers.it("accepts device, owner and inode at their lowest and highest exact values", function()
		for _, shape in ipairs({ { dev = 0 }, { uid = 0 }, { ino = 1 }, { dev = 9007199254740991 } }) do
			with_pull(function(adapter, world)
				world.temp_shape = { shape, shape }
				local _, ready = adapter.prepare_owned("m", 11434, PYTHON)
				helpers.assert_eq(ready, true)
			end)
		end
	end)

	helpers.it("settles and cleans up on device zero", function()
		with_pull(function(adapter, world)
			world.device = 0
			local pull = dispatched(adapter, world)
			helpers.assert_eq(Json.decode(pull.handle.input).anchor.device, "0")
			pull.seal({ value = function(value)
				value.directory.device, value.authority.device, value.window.device = "0", "0", "0"
			end })
			pull.receipt_write({ state = "pending", worker_status = 78, daemon_operation_retired = false })
			adapter.retire(pull.task, 78)
			local handle, ready = adapter.prepare_cleanup(pull.task)
			helpers.assert_eq(ready, true)
			helpers.assert_eq(Json.decode(handle.input).anchor.device, "0")
		end)
		with_pull(function(adapter, world)
			world.device = 0
			local pull = dispatched(adapter, world)
			pull.seal({ value = function(value)
				value.directory.device, value.authority.device, value.window.device = "0", "0", "0"
			end })
			pull.receipt_write()
			helpers.assert_eq(adapter.retire(pull.task, 0), true)
			helpers.assert_eq(world.rmdirs, { pull.directory })
		end)
	end)

	helpers.it("accepts a receipt and material files at their exact size limits", function()
		sealed(function(adapter, world, pull)
			local file = world.files[pull.receipt]
			file.bytes = file.bytes .. string.rep(" ", 4096 - #file.bytes)
			helpers.assert_eq(adapter.retire(pull.task, 0), true)
		end)
		with_pull(function(adapter, world)
			local pull = dispatched(adapter, world)
			local content = string.rep("w", 16384)
			pull.seal({ value = function(value)
				world.files[value.window.path].bytes = content
				value.window.sha256 = digest(content)
			end })
			pull.receipt_write()
			helpers.assert_eq(adapter.retire(pull.task, 0), true)
		end)
	end)

	helpers.it("refuses an undispatched owned task", function()
		with_pull(function(adapter, world)
			local handle = adapter.prepare_owned("m", 11434, PYTHON)
			local exact = task()
			handle.bind_input(exact)
			local settled, reason = adapter.retire(exact, 0)
			helpers.assert_eq(settled, false)
			helpers.assert_eq(reason, "not_dispatched")
			helpers.assert_eq(world.removals, {})
		end)
	end)

	helpers.it("binds no dispatched or unprepared owned handle", function()
		with_pull(function(adapter)
			local handle = adapter.prepare_owned("m", 11434, PYTHON)
			handle.mark_start_attempted()
			helpers.assert_eq(handle.bind_input(task()), false)
		end)
		with_pull(function(adapter, world)
			world.temp_shape = { nil, { nlink = 2 } }
			local handle = adapter.prepare_owned("m", 11434, PYTHON)
			local exact = task()
			helpers.assert_eq(handle.bind_input(exact), false)
			helpers.assert_nil(exact.input)
		end)
	end)

	helpers.it("caps the version two input at 65535 bytes", function()
		local function prepared(length)
			local handle, ready
			with_pull(function(adapter)
				handle, ready = adapter.prepare_owned(string.rep("m", length), 11434, PYTHON)
			end)
			return handle, ready
		end
		local base = #prepared(1).input - 1
		local exact, ready = prepared(65535 - base + 1)
		helpers.assert_eq(ready, true)
		helpers.assert_eq(#exact.input, 65536)
		local over, over_ready = prepared(65535 - base + 2)
		helpers.assert_eq(over_ready, false)
		helpers.assert_eq(Json.decode(over.input or "{}").version, nil)
	end)

	helpers.it("caps the cleanup input at 65535 bytes", function()
		local function prepared(length)
			local handle, ready
			with_pull(function(adapter, world)
				world.paths = { nil, nil, "/private/" .. string.rep("c", length) }
				local pull = dispatched(adapter, world)
				pull.seal()
				pull.receipt_write({ state = "pending", worker_status = 78, daemon_operation_retired = false })
				adapter.retire(pull.task, 78)
				handle, ready = adapter.prepare_cleanup(pull.task)
			end)
			return handle, ready
		end
		local base = #prepared(1).input - 1
		local exact, ready = prepared(65535 - base + 1)
		helpers.assert_eq(ready, true)
		helpers.assert_eq(#exact.input, 65536)
		local over, over_ready = prepared(65535 - base + 2)
		helpers.assert_eq(over_ready, false)
		helpers.assert_nil(over.input)
	end)

	helpers.it("stays unprepared when the private JSON cannot be encoded or decoded", function()
		local function over(codec, body)
			helpers.with_stub_scope({ "core.text.engine.json" }, function()
				package.loaded["core.text.engine.json"] = codec
				with_pull(body)
			end)
		end
		for _, version in ipairs({ 1, 2 }) do
			over({ decode = Json.decode, encode = function(value)
				if value.version == version then error("refused") end
				return Json.encode(value)
			end }, function(adapter)
				local handle, ready = adapter.prepare_owned("m", 11434, PYTHON)
				helpers.assert_eq(ready, false)
				helpers.assert_nil(handle.input)
			end)
		end
		for _, broken in ipairs({ function() error("refused") end, function() return "text" end }) do
			over({ encode = Json.encode, decode = function(raw)
				if raw:find("receipt_path", 1, true) then return broken() end
				return Json.decode(raw)
			end }, function(adapter, world)
				local _, ready = adapter.prepare_owned("m", 11434, PYTHON)
				helpers.assert_eq(ready, false)
				helpers.assert_eq(world.temps, 1, "no anchor is reserved")
			end)
		end
		local refuse = false
		over({ decode = Json.decode, encode = function(value)
			if refuse then error("refused") end
			return Json.encode(value)
		end }, function(adapter, world)
			local pull = dispatched(adapter, world)
			pull.seal()
			pull.receipt_write({ state = "pending", worker_status = 78, daemon_operation_retired = false })
			adapter.retire(pull.task, 78)
			refuse = true
			local handle, ready = adapter.prepare_cleanup(pull.task)
			refuse = false
			helpers.assert_eq(ready, false)
			helpers.assert_nil(handle.input)
		end)
	end)
end)

helpers.describe("owned reads and removals under interference", function()
	helpers.it("refuses a receipt read with a failing status, or swapped or grown while read", function()
		for _, arrange in ipairs({ function(w, p) w.read_status[p.receipt] = "error" end,
			function(w, p) w.read_status[p.anchor] = "error" end,
			function(w, p) w.raw = { [p.receipt] = w.files[p.receipt].bytes .. " " } end }) do
			sealed(function(adapter, world, pull)
				arrange(world, pull)
				unsettled(adapter, pull)
				helpers.assert_eq(world.removals, {})
			end)
		end
	end)

	helpers.it("refuses material that changes while it is captured", function()
		local function extra(world, pull) world.put(pull.directory .. "/extra", "x") end
		local cases = {
			function(w, p) w.read_status[p.window] = "error" end,
			function(w, p) w.raw = { [p.window] = "window content " } end,
			function(w, p) w.raw = { [p.window] = 5 } end,
			function(w, p) w.on_read = function(path) if path == p.window then w.files[path].ino = 4242 end end end,
			function(w, p) w.on_read = function(path)
				if path == p.window then w.files[p.directory].permissions = "rwxr-xr-x" end
			end end,
			function(w, p) w.digest = function(bytes)
				if bytes == "window content" then w.files[p.directory].permissions = "rwxr-xr-x" end
				return digest(bytes)
			end end,
			function(w, p) w.digest = function(bytes)
				if bytes == "window content" then extra(w, p) end
				return digest(bytes)
			end end,
		}
		for index, arrange in ipairs(cases) do
			sealed(function(adapter, world, pull)
				arrange(world, pull)
				local settled, reason = adapter.retire(pull.task, 0)
				helpers.assert_eq(settled, false, "case " .. index)
				helpers.assert_eq(reason, "operation_files_mismatch", "case " .. index)
				helpers.assert_eq(world.removals, {})
			end)
		end
	end)

	helpers.it("refuses a census whose names differ from the two owned files", function()
		for _, names in ipairs({ { "authority.json", "other" }, { "authority.json" } }) do
			sealed(function(adapter, world, pull)
				world.listing = function() return { names = names, truncated = false } end
				unsettled(adapter, pull)
				helpers.assert_eq(world.removals, {})
			end)
		end
		sealed(function(adapter, world, pull)
			world.listing = function() return nil end
			unsettled(adapter, pull)
		end)
	end)

	helpers.it("never reports retirement when the census or directory turns foreign at any step", function()
		for step = 1, 9 do
			sealed(function(adapter, world, pull)
				local calls = 0
				world.listing = function(path)
					calls = calls + 1
					local names = {}
					for _, name in ipairs({ "authority.json", "window.json" }) do
						if world.files[path .. "/" .. name] then names[#names + 1] = name end
					end
					if calls >= step then names[#names + 1] = "extra" end
					return { names = names, truncated = false }
				end
				local settled = adapter.retire(pull.task, 0)
				if calls >= step then
					helpers.assert_eq(settled, false, "step " .. step)
					helpers.assert_eq(world.rmdirs, {}, "step " .. step)
					helpers.assert_true(world.files[pull.receipt] ~= nil)
				end
			end)
		end
		for step = 1, 40 do
			sealed(function(adapter, world, pull)
				local calls = 0
				world.on_classify = function(path)
					if path ~= pull.directory or not world.files[path] then return end
					calls = calls + 1
					if calls >= step then world.files[path].permissions = "rwxr-xr-x" end
				end
				local settled = adapter.retire(pull.task, 0)
				if calls >= step then
					helpers.assert_eq(settled, false, "step " .. step)
					helpers.assert_eq(world.rmdirs, {}, "step " .. step)
				end
			end)
		end
	end)

	helpers.it("keeps the files when an entry appears between two settlement attempts", function()
		sealed(function(adapter, world, pull)
			world.refuse_removal = pull.authority
			unsettled(adapter, pull)
			world.refuse_removal = nil
			world.put(pull.directory .. "/extra", "x")
			local settled, reason = adapter.retire(pull.task, 0)
			helpers.assert_eq(settled, false)
			helpers.assert_eq(reason, "operation_files_not_removed")
			helpers.assert_eq(world.removals, {})
		end)
		sealed(function(adapter, world, pull)
			world.on_remove = function(path)
				if path == pull.authority then world.put(pull.directory .. "/extra", "x") end
			end
			unsettled(adapter, pull)
			helpers.assert_eq(world.removals, { pull.authority })
		end)
	end)

	helpers.it("fences each unlink on the exact file and directory", function()
		for _, arrange in ipairs({
			function(w, p) w.files[p.directory].permissions = "rwxr-xr-x" end,
			function(w, p) w.files[p.authority].ino = 4242 end,
		}) do
			sealed(function(adapter, world, pull)
				world.on_remove = function(path) if path == pull.authority then arrange(world, pull) end end
				unsettled(adapter, pull)
				helpers.assert_eq(world.removals, {})
			end)
		end
		with_pull(function(adapter, world)
			local handle = adapter.prepare_owned("m", 11434, PYTHON)
			local exact = task()
			handle.bind_input(exact)
			world.on_remove = function(path) world.files[path].ino = 4242 end
			helpers.assert_eq(adapter.rollback(exact), false)
			helpers.assert_eq(world.removals, {})
		end)
	end)

	helpers.it("asks for no unlink of a replaced file and answers false", function()
		with_pull(function(adapter, world)
			local handle = adapter.prepare_owned("m", 11434, PYTHON)
			world.files["/private/r1"].ino = 4242
			helpers.assert_eq(handle.rollback(), false)
			helpers.assert_eq(world.remove_calls, 0)
			world.files["/private/r1"].ino = 101
			world.refuse_removal = "/private/r2"
			helpers.assert_eq(handle.rollback(), false)
		end)
	end)

	helpers.it("refuses to remove the directory without a working native rmdir", function()
		for _, arrange in ipairs({ function() hs.fs = nil end, function() hs.fs.rmdir = nil end,
			function() hs.fs.rmdir = function() error("refused") end end }) do
			sealed(function(adapter, _, pull)
				arrange()
				local settled, reason = adapter.retire(pull.task, 0)
				helpers.assert_eq(settled, false)
				helpers.assert_eq(reason, "operation_files_not_removed")
			end)
		end
	end)

	helpers.it("requires positive absence of the directory and of each removed file", function()
		for _, answer in ipairs({ { nil, "error" }, { { mode = "directory" }, "absent" } }) do
			sealed(function(adapter, world, pull)
				hs.fs.rmdir = function(path)
					world.files[path] = nil
					world.classify = { [path] = answer }
					return true
				end
				unsettled(adapter, pull)
				world.classify = nil
				helpers.assert_eq(adapter.retire(pull.task, 0), true)
			end)
			sealed(function(adapter, world, pull)
				world.remove = { [pull.receipt] = function()
					world.files[pull.receipt] = nil
					world.classify = { [pull.receipt] = answer }
					return false, "pending", { removed = true }, function() return true end
				end }
				unsettled(adapter, pull)
				unsettled(adapter, pull)
				world.classify = nil
				helpers.assert_eq(adapter.retire(pull.task, 0), true)
			end)
		end
	end)
end)

helpers.describe("owned retained removal capabilities", function()
	--- Makes the first unlink of `path` answer with a retained capability.
	local function refuse_once(world, path, unlink, receipt, answers)
		local retries = { count = 0 }
		world.remove = { [path] = function()
			world.remove = nil
			if unlink then world.files[path] = nil end
			return false, "pending", receipt, function()
				retries.count = retries.count + 1
				local answer = answers[retries.count] or answers[#answers]
				if answer == "raise" then error("refused") end
				return table.unpack(answer, 1, 3)
			end
		end }
		return retries
	end

	helpers.it("resumes the capability until it closes, then proves absence", function()
		for _, variant in ipairs({ { { removed = true }, { true } }, { { removed = false }, { true, nil, true } },
			{ nil, { true, nil, true } } }) do
			sealed(function(adapter, world, pull)
				local retries = refuse_once(world, pull.receipt, true, variant[1], { "raise", { false, nil, true }, variant[2] })
				unsettled(adapter, pull)
				unsettled(adapter, pull)
				unsettled(adapter, pull)
				helpers.assert_eq(adapter.retire(pull.task, 0), true)
				helpers.assert_eq(retries.count, 3)
			end)
		end
	end)

	helpers.it("removes afresh after a capability that released without unlinking", function()
		sealed(function(adapter, world, pull)
			local retries = refuse_once(world, pull.receipt, false, { removed = false }, { { true } })
			unsettled(adapter, pull)
			unsettled(adapter, pull)
			helpers.assert_true(world.files[pull.receipt] ~= nil)
			helpers.assert_eq(adapter.retire(pull.task, 0), true)
			helpers.assert_eq(retries.count, 1)
		end)
	end)

	helpers.it("records an unlink the refusal already reports", function()
		sealed(function(adapter, world, pull)
			world.remove = { [pull.receipt] = function()
				world.remove, world.files[pull.receipt] = nil, nil
				return false, "release", { removed = true }
			end }
			unsettled(adapter, pull)
			helpers.assert_eq(adapter.retire(pull.task, 0), true)
		end)
	end)

	helpers.it("ignores a capability that is not a function", function()
		sealed(function(adapter, world, pull)
			world.remove = { [pull.receipt] = function()
				world.remove = nil
				return false, "pending", nil, "not callable"
			end }
			unsettled(adapter, pull)
			helpers.assert_eq(adapter.retire(pull.task, 0), true)
		end)
	end)

	helpers.it("resumes a material lock before counting the directory entries", function()
		sealed(function(adapter, world, pull)
			local lock = pull.directory .. "/authority.lock"
			local closed = false
			world.remove = { [pull.authority] = function()
				world.remove, world.files[pull.authority] = nil, nil
				world.put(lock, "")
				return false, "pending", { removed = true }, function()
					if not closed then return false end
					world.files[lock] = nil
					return true
				end
			end }
			unsettled(adapter, pull)
			unsettled(adapter, pull)
			helpers.assert_true(world.files[pull.window] ~= nil)
			closed = true
			helpers.assert_eq(adapter.retire(pull.task, 0), true)
			helpers.assert_eq(world.rmdirs, { pull.directory })
		end)
	end)
end)

helpers.describe("cleanup worker isolation", function()
	local function pending_pull(adapter, world)
		local pull = dispatched(adapter, world)
		pull.seal()
		pull.receipt_write({ state = "pending", worker_status = 78, daemon_operation_retired = false })
		adapter.retire(pull.task, 78)
		return pull
	end

	local function retired_answer(world, pull, handle)
		local input = Json.decode(handle.input)
		world.files[input.receipt_path].bytes = Json.encode({ version = 1, nonce = input.nonce,
			original_nonce = pull.nonce, original_worker_status = 78, operation = OPERATION,
			authority_sha256 = digest("authority content"), window_sha256 = digest("window content"), state = "retired",
			worker_status = 0, request_reaped = true, daemon_operation_retired = true, source_admitted = true,
			listener_bound = true })
	end

	helpers.it("accepts no answer before dispatch and no worker of another pull", function()
		with_pull(function(adapter, world)
			local first, second = pending_pull(adapter, world), pending_pull(adapter, world)
			local workers = { task(), task() }
			local handles = {}
			for index, pull in ipairs({ first, second }) do
				handles[index] = adapter.prepare_cleanup(pull.task)
				handles[index].bind_input(workers[index])
				retired_answer(world, pull, handles[index])
			end
			helpers.assert_eq(adapter.finish_cleanup(second.task, workers[2], 0), false, "undispatched")
			handles[2].mark_start_attempted()
			helpers.assert_eq(adapter.finish_cleanup(first.task, workers[2], 0), false, "foreign worker")
			helpers.assert_eq(world.removals, {})
			helpers.assert_eq(adapter.finish_cleanup(second.task, workers[2], 0), true)
		end)
	end)

	helpers.it("frees the closed worker for a successor and closes nothing on a mismatch", function()
		with_pull(function(adapter, world)
			local pull = pending_pull(adapter, world)
			local handle = adapter.prepare_cleanup(pull.task)
			local worker = task()
			handle.bind_input(worker)
			handle.mark_start_attempted()
			retired_answer(world, pull, handle)
			world.files[pull.window].bytes = "changed"
			local retired, closed = adapter.finish_cleanup(pull.task, worker, 0)
			helpers.assert_eq(retired, false)
			helpers.assert_eq(closed, false)
			world.files[pull.window].bytes = "window content"
			helpers.assert_eq(adapter.finish_cleanup(pull.task, worker, 0), true)
		end)
		with_pull(function(adapter, world)
			local pull = pending_pull(adapter, world)
			local handle = adapter.prepare_cleanup(pull.task)
			local worker = task()
			handle.bind_input(worker)
			handle.mark_start_attempted()
			retired_answer(world, pull, handle)
			local receipt = world.files[Json.decode(handle.input).receipt_path]
			receipt.bytes = receipt.bytes:gsub('"state":"retired"', '"state":"pending"')
				:gsub('"worker_status":0', '"worker_status":78')
				:gsub('"daemon_operation_retired":true', '"daemon_operation_retired":false')
			local retired, closed = adapter.finish_cleanup(pull.task, worker, 78)
			helpers.assert_eq(retired, false)
			helpers.assert_eq(closed, true)
			helpers.assert_eq(adapter.prepare_cleanup(pull.task).bind_input(worker), true)
		end)
	end)

	helpers.it("refuses a request whose anchor or receipt moves while it is hashed", function()
		for _, name in ipairs({ "anchor", "receipt" }) do
			with_pull(function(adapter, world)
				local pull = pending_pull(adapter, world)
				world.digest = function(bytes)
					world.files[pull[name]].bytes = world.files[pull[name]].bytes .. " "
					return digest(bytes)
				end
				local handle, ready = adapter.prepare_cleanup(pull.task)
				helpers.assert_nil(handle, name)
				helpers.assert_eq(ready, false)
			end)
		end
		for _, name in ipairs({ "anchor", "receipt" }) do
			with_pull(function(adapter, world)
				local pull = pending_pull(adapter, world)
				adapter.prepare_cleanup(pull.task)
				world.files[pull[name]].bytes = world.files[pull[name]].bytes .. " "
				local handle, ready = adapter.prepare_cleanup(pull.task)
				helpers.assert_nil(handle)
				helpers.assert_eq(ready, false)
			end)
		end
	end)
end)

return true
