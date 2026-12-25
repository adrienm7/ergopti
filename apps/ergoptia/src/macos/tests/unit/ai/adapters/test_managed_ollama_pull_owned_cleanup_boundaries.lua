--- tests/unit/ai/adapters/test_managed_ollama_pull_owned_cleanup_boundaries.lua

--- ==============================================================================
--- MODULE: Owned Pull Identity And Interference Boundaries
--- DESCRIPTION:
--- Pins the exact identity and size limits of the owned files, the reads and
--- removals that are interfered with, and the retained removal capabilities.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Pull = require("tests.support.ai.managed_pull_anchor_fixture")
local PYTHON = Pull.PYTHON
local digest = Pull.digest
local with_pull = Pull.with_pull
local task = Pull.task
local dispatched = Pull.dispatched
local sealed = Pull.sealed
local unsettled = Pull.unsettled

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
end)

helpers.describe("owned dispatch boundaries", function()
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
end)

helpers.describe("owned private input limits", function()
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
end)

helpers.describe("owned census under interference", function()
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
end)

helpers.describe("owned unlinks under interference", function()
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
end)

helpers.describe("owned absence proof", function()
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

return true
