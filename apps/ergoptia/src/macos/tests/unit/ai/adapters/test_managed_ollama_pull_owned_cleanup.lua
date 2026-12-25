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
local Pull = require("tests.support.ai.managed_pull_anchor_fixture")
local PYTHON = Pull.PYTHON
local UID = Pull.UID
local OPERATION = Pull.OPERATION
local digest = Pull.digest
local with_pull = Pull.with_pull
local task = Pull.task
local dispatched = Pull.dispatched
local refused = Pull.refused

local function case(name, body)
	helpers.it(name, function()
		with_pull(function(adapter, world)
			local pull = dispatched(adapter, world)
			body(adapter, world, pull)
		end)
	end)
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
end)

helpers.describe("owned pull task ownership", function()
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
end)

helpers.describe("owned pull material mismatches", function()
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

return true
