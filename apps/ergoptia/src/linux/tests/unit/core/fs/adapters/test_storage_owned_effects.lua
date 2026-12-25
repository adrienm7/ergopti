--- tests/unit/core/fs/adapters/test_storage_owned_effects.lua

--- ==============================================================================
--- MODULE: Storage Owned Effects
--- DESCRIPTION:
--- A change of configuration folder or of scripts holds some settings, writes
--- them after a verified backup, and puts them back when a later step fails.
--- These cases drive each native receipt of that journey: refused, claimed but
--- not done, done but not claimed, and done with a cleanup still owed.
--- ==============================================================================

local Fixture = require("tests.support.core.fs.storage_adapter_fixture")
local helpers, with_store = Fixture.helpers, Fixture.storage_cohort_fixture
local json = require("core.text.engine.json")

local CHANGE = { a = { present = true, value = 2 } }

--- Runs a body with one owner of "a" and its captured receipt.
--- @param source string|nil Initial store.
--- @param body function Receives one table: storage, path, backup, write, read, owner, receipt,
---   cells and port, a file adapter whose native answers a case replaces by path.
local function with_receipt(source, body)
	with_store(source, function(storage, files, path, backup, write, read)
		local held = { storage = storage, path = path, backup = backup, write = write, read = read, owner = {}, calls = {} }
		held.answers = {}
		held.port = {
			write_if_unchanged = function(target, content, expected)
				held.calls[#held.calls + 1] = "write " .. (target == path and "store" or "backup")
				local answer = held.answers[target]
				if answer then return answer(files.write_if_unchanged, target, content, expected) end
				return files.write_if_unchanged(target, content, expected)
			end,
			delete = function(target)
				held.calls[#held.calls + 1] = "delete " .. (target == path and "store" or "backup")
				if held.on_delete then return held.on_delete(files.delete, target) end
				return files.delete(target)
			end,
		}
		helpers.assert_eq(storage.acquire_owned(held.owner, { "a" }), true)
		held.receipt, held.cells = storage.capture_owned(held.owner)
		helpers.assert_eq(type(held.receipt), "table")
		held.publish = function(updates) return storage.publish_owned(held.owner, held.receipt, updates or CHANGE, backup, held.port) end
		held.restore = function() return storage.restore_owned(held.owner, held.receipt) end
		held.pending = function() return storage.pending_owned(held.owner, held.receipt) end
		body(held)
	end)
end

helpers.describe("storage owned effects: a capture", function()
	helpers.it("gives detached cells of the file as it is now, and refreshes the store", function()
		with_store('{"a":{"x":1},"free":1}', function(storage, _, path, _, write)
			helpers.assert_eq(storage.get("free"), 1)
			local owner = {}
			helpers.assert_eq(storage.acquire_owned(owner, { "a", "none" }), true)
			write(path, '{"a":{"x":2},"free":2}')
			local receipt, cells = storage.capture_owned(owner)
			helpers.assert_eq(cells, { a = { present = true, value = { x = 2 } }, none = { present = false } })
			helpers.assert_eq(storage.get("free"), 2)
			cells.a.value.x = 9
			helpers.assert_eq(storage.get("a"), { x = 2 })
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
		end)
	end)

	helpers.it("is refused without an owner, a readable store or numbers it can put back", function()
		for source, expected in pairs({ ['{"a":1}'] = true, ["broken"] = false, ["[1]"] = false, ['{"a":9007199254740993}'] = false,
			['{"a":1,"free":9007199254740993}'] = true }) do
			with_store(source, function(storage, _, path, _, _, read)
				helpers.assert_eq({ storage.capture_owned({}) }, {})
				local owner = {}
				helpers.assert_eq(storage.acquire_owned(owner, { "a" }), true)
				helpers.assert_eq(storage.capture_owned(owner) ~= nil, expected, source)
				helpers.assert_eq(read(path), source, "a capture never repairs")
				helpers.assert_nil(storage.recovery_status())
				helpers.assert_eq(storage.release_owned(owner), true)
			end)
		end
	end)

	helpers.it("replaces the one before it", function()
		with_receipt('{"a":1}', function(held)
			local first = held.receipt
			held.receipt = held.storage.capture_owned(held.owner)
			helpers.assert_eq(held.storage.publish_owned(held.owner, first, CHANGE, held.backup, held.port), false)
			helpers.assert_eq(held.calls, {})
			helpers.assert_eq(held.publish(), true)
		end)
	end)
end)

helpers.describe("storage owned effects: a publication", function()
	helpers.it("backs up the exact source first, then writes the held settings alone", function()
		for source, expected in pairs({ ['{ "a": 1, "free": 0.10 }'] = '{ "a": 2, "free": 0.10 }', [false] = '{"a":2}' }) do
			with_receipt(source or nil, function(held)
				helpers.assert_eq(held.publish(), true)
				helpers.assert_eq(held.calls, { "write backup", "write store" })
				helpers.assert_eq({ held.read(held.path), held.storage.get("a"), held.pending() }, { expected, 2, false })
				local backup = json.decode(held.read(held.backup))
				helpers.assert_eq(backup, { format = "ergopti-owned-storage-v1", cells = { a = { present = source ~= false, value = source and 1 or nil } },
					source = { status = source and "ok" or "absent", content = source or nil } })
				helpers.assert_eq(held.publish(), false, "a receipt publishes once")
				helpers.assert_eq(#held.calls, 2)
				helpers.assert_eq({ held.storage.release_owned(held.owner), held.storage.forget_owned(held.owner, held.receipt) }, { true, true })
			end)
		end
	end)

	helpers.it("can remove a held setting", function()
		with_receipt('{"a":1,"b":2}', function(held)
			helpers.assert_eq(held.publish({ a = { present = false } }), true)
			helpers.assert_eq({ held.read(held.path), held.storage.has("a") }, { '{"b":2}', false })
			helpers.assert_eq(held.restore(), true)
			helpers.assert_eq({ held.read(held.path), held.storage.get("a") }, { '{"a":1,"b":2}', 1 })
		end)
	end)

	helpers.it("refuses a request it could not carry out, and leaves the receipt usable", function()
		with_receipt('{"a":1}', function(held)
			local storage, port = held.storage, held.port
			for _, case in ipairs({
				{ { a = 2 }, held.backup, port }, { { free = CHANGE.a }, held.backup, port }, { nil, held.backup, port },
				{ CHANGE, "", port }, { CHANGE, nil, port }, { CHANGE, 12, port }, { CHANGE, held.path, port },
				{ CHANGE, "\0" .. held.backup, port }, { CHANGE, held.backup .. "\0", port },
				{ CHANGE, held.backup, nil }, { CHANGE, held.backup, "files" }, { CHANGE, held.backup, { delete = port.delete } },
				{ CHANGE, held.backup, { write_if_unchanged = port.write_if_unchanged } },
				{ { a = { present = true, value = 0 / 0 } }, held.backup, port },
			}) do
				helpers.assert_eq(storage.publish_owned(held.owner, held.receipt, case[1], case[2], case[3]), false)
			end
			helpers.assert_eq(storage.publish_owned({}, held.receipt, CHANGE, held.backup, port), false)
			helpers.assert_eq(storage.publish_owned(held.owner, {}, CHANGE, held.backup, port), false)
			helpers.assert_eq({ held.read(held.path), held.read(held.backup), #held.calls }, { '{"a":1}', nil, 0 })
			helpers.assert_eq(held.publish(), true)
		end)
	end)

	helpers.it("refuses a held setting that changed, and keeps other changes", function()
		with_receipt('{"a":1}', function(held)
			held.write(held.path, '{"a":5}')
			helpers.assert_eq(held.publish(), false)
			held.write(held.path, "broken")
			helpers.assert_eq(held.publish(), false)
			helpers.assert_eq({ held.read(held.path), held.read(held.backup), #held.calls }, { "broken", nil, 0 })
			held.write(held.path, '{"new":[],"a":1}')
			helpers.assert_eq(held.publish(), true)
			helpers.assert_eq(held.read(held.path), '{"new":[],"a":2}')
		end)
	end)
end)

helpers.describe("storage owned effects: a publication that stops", function()
	helpers.it("stops at a backup that is refused, or that does not hold what was written", function()
		for name, answer in pairs({
			refused = function() return false, "no space" end,
			unacknowledged = function() return 1 end,
			raising = function() error("raised") end,
			["claimed only"] = function() return true end,
			["other bytes"] = function(native, target, content, expected) return native(target, content .. " ", expected) end,
		}) do
			with_receipt('{"a":1}', function(held)
				held.answers[held.backup] = answer
				helpers.assert_eq(held.publish(), false, name)
				helpers.assert_eq(held.calls, { "write backup" }, name)
				helpers.assert_eq({ held.read(held.path), held.pending(), held.storage.get("a") }, { '{"a":1}', false, 1 }, name)
				helpers.assert_eq({ held.publish(), #held.calls }, { false, 1 }, "a spent receipt")
				helpers.assert_eq({ held.restore(), #held.calls }, { true, 1 }, "nothing was written, nothing to put back")
				helpers.assert_eq(held.storage.release_owned(held.owner), true)
			end)
		end
	end)

	helpers.it("stops when the store changed while the backup was written", function()
		for name, text in pairs({ held = '{"a":3}', free = '{"a":1,"free":1}' }) do
			with_receipt('{"a":1}', function(held)
				held.answers[held.backup] = function(native, ...)
					held.write(held.path, text)
					return native(...)
				end
				helpers.assert_eq(held.publish(), false, name)
				helpers.assert_eq({ held.calls, held.pending(), held.read(held.path) }, { { "write backup" }, false, text }, name)
				helpers.assert_eq(held.restore(), true)
				helpers.assert_eq(held.read(held.path), text)
			end)
		end
	end)

	helpers.it("knows from the file, not from the answer, whether it wrote", function()
		for name, case in pairs({
			["refused, not done"] = { function() return false, "refused" end, false },
			["claimed, not done"] = { function() return true end, false },
			["raised, not done"] = { function() error("raised") end, false },
			["refused, done"] = { function(native, ...) native(...); return false, "refused" end, true },
			["raised, done"] = { function(native, ...) native(...); error("raised") end, true },
		}) do
			with_receipt('{"a":1}', function(held)
				held.answers[held.path] = case[1]
				helpers.assert_eq(held.publish(), false, name)
				helpers.assert_eq({ held.pending(), held.storage.get("a") }, { case[2], case[2] and 2 or 1 }, name)
				helpers.assert_eq(held.storage.release_owned(held.owner), not case[2], name)
				if case[2] then
					held.answers[held.path] = nil
					helpers.assert_eq({ held.restore(), held.pending(), held.read(held.path) }, { true, false, '{"a":1}' }, name)
					helpers.assert_eq({ held.storage.get("a"), held.storage.release_owned(held.owner) }, { 1, true })
				end
			end)
		end
	end)
end)

helpers.describe("storage owned effects: a publication among other writers", function()
	helpers.it("owes a file another writer replaced, and puts nothing over it", function()
		with_receipt('{"a":1}', function(held)
			held.answers[held.path] = function(native, ...)
				native(...)
				held.write(held.path, '{"a":7}')
				return true
			end
			helpers.assert_eq(held.publish(), false)
			helpers.assert_eq({ held.pending(), held.restore(), held.read(held.path) }, { true, false, '{"a":7}' })
			-- The original came back by another hand: nothing is owed any more.
			held.write(held.path, '{"a":1}')
			helpers.assert_eq({ held.restore(), held.pending(), held.read(held.path) }, { true, false, '{"a":1}' })
		end)
	end)

	helpers.it("refuses every other write to the store while it writes", function()
		with_receipt('{"a":1,"free":1}', function(held)
			local during
			held.answers[held.path] = function(native, ...)
				during = { held.storage.set("free", 2), held.storage.delete("free"), held.storage.set_many({ free = 2 }), held.publish(), held.restore(),
					held.storage.release_owned(held.owner) }
				return native(...)
			end
			helpers.assert_eq(held.publish(), true)
			helpers.assert_eq(during, { false, false, false, false, false, false })
			helpers.assert_eq({ held.read(held.path), held.storage.set("free", 3) }, { '{"a":2,"free":1}', true })
		end)
	end)

	helpers.it("lets other settings be written while the backup is", function()
		with_receipt('{"a":1}', function(held)
			local during
			held.answers[held.backup] = function(native, ...) during = held.storage.set("free", 2); return native(...) end
			helpers.assert_eq(held.publish(), false, "the store is no longer the one backed up")
			helpers.assert_eq({ during, held.read(held.path) }, { true, '{"a":1,"free":2}' })
		end)
	end)
end)

helpers.describe("storage owned effects: a cleanup still owed", function()
	--- A native write that is done, and keeps a cleanup until a case settles it.
	--- @param state table { settle = boolean, published = any, cleanups = n }
	--- @return function answer
	local function owing(state)
		return function(native, target, content, expected)
			if state.published ~= false then native(target, content, expected) end
			return false, "cleanup owed", function()
				state.cleanups = (state.cleanups or 0) + 1
				if not state.settle then return false, "refused" end
				return true, nil, state.published
			end
		end
	end

	helpers.it("after the backup holds the receipt until it settles", function()
		with_receipt('{"a":1}', function(held)
			local state = { published = true }
			held.answers[held.backup] = owing(state)
			helpers.assert_eq(held.publish(), false)
			helpers.assert_eq({ held.pending(), held.restore(), held.storage.release_owned(held.owner), state.cleanups }, { true, false, false, 2 })
			helpers.assert_eq(held.calls, { "write backup" })
			state.settle = true
			helpers.assert_eq({ held.restore(), held.pending(), held.storage.release_owned(held.owner) }, { true, false, true })
			helpers.assert_eq({ held.read(held.path), state.cleanups }, { '{"a":1}', 3 })
		end)
	end)

	helpers.it("after the store refuses every write until it settles, then puts the source back", function()
		with_receipt('{"a":1,"free":1}', function(held)
			local state, other = { published = true }, {}
			held.answers[held.path] = owing(state)
			helpers.assert_eq(held.publish(), false)
			helpers.assert_eq({ held.pending(), held.storage.set("free", 2), held.storage.delete("free"), held.storage.set_many({ free = 2 }),
				held.storage.clear(), held.storage.capture_string_edit("free") == nil }, { true, false, false, false, false, true })
			helpers.assert_eq(held.restore(), false)
			helpers.assert_eq(held.read(held.path), '{"a":2,"free":1}')
			state.settle = true
			held.answers[held.path] = nil
			helpers.assert_eq({ held.restore(), held.pending(), held.read(held.path) }, { true, false, '{"a":1,"free":1}' })
			helpers.assert_eq({ held.storage.set("free", 2), held.storage.acquire_owned(other, { "free" }) }, { true, true })
		end)
	end)

	helpers.it("that settles at once lets the publication end", function()
		for published, committed in pairs({ [true] = false, [false] = false }) do
			with_receipt('{"a":1}', function(held)
				held.answers[held.path] = owing({ published = published, settle = true })
				helpers.assert_eq(held.publish(), committed)
				helpers.assert_eq(held.pending(), published)
				held.answers[held.path] = nil
				helpers.assert_eq({ held.restore(), held.read(held.path), held.pending() }, { true, '{"a":1}', false })
			end)
		end
	end)

	helpers.it("after the return is settled before anything else", function()
		with_receipt('{"a":1}', function(held)
			helpers.assert_eq(held.publish(), true)
			local state = { published = true }
			held.answers[held.path] = owing(state)
			helpers.assert_eq({ held.restore(), held.pending(), held.storage.set("free", 1) }, { false, true, false })
			helpers.assert_eq({ held.restore(), #held.calls, state.cleanups }, { false, 3, 1 })
			state.settle = true
			helpers.assert_eq({ held.restore(), #held.calls, held.read(held.path), held.pending() }, { true, 3, '{"a":1}', false })
			helpers.assert_eq({ held.storage.set("free", 1), held.storage.get("a") }, { true, 1 })
		end)
	end)
end)

helpers.describe("storage owned effects: a return to the source", function()
	helpers.it("needs no write before a publication, and is answered twice alike", function()
		with_receipt('{"a":1}', function(held)
			helpers.assert_eq({ held.restore(), held.restore(), held.calls }, { true, true, {} })
			helpers.assert_eq(held.storage.restore_owned({}, held.receipt), false)
			helpers.assert_eq(held.storage.restore_owned(held.owner, {}), false)
		end)
	end)

	helpers.it("gives back the exact bytes, or keeps what others changed since", function()
		for name, case in pairs({
			exact = { '{ "a": 1 , "b": 0.10 }', nil, '{ "a": 1 , "b": 0.10 }' },
			["another setting"] = { '{"a":1,"b":1}', '{"a":2,"b":9007199254740993}', '{"a":1,"b":9007199254740993}' },
			absent = { nil, nil, nil },
			["absent, respelled"] = { nil, '{ "a": 2 }', nil },
			["absent, another setting"] = { nil, '{"a":2,"b":3}', '{"b":3}' },
			["the last setting removed"] = { '{"b":1}', '{"a":2}', "{}" },
		}) do
			with_receipt(case[1], function(held)
				helpers.assert_eq(held.publish(), true, name)
				if case[2] then held.write(held.path, case[2]) end
				helpers.assert_eq({ held.restore(), held.pending(), held.restore() }, { true, false, true }, name)
				helpers.assert_eq(held.read(held.path), case[3], name)
				helpers.assert_eq(held.storage.get("a"), case[1] and case[1]:find('"a"', 1, true) and 1 or nil, name)
				helpers.assert_eq(held.storage.release_owned(held.owner), true)
			end)
		end
	end)
end)

helpers.describe("storage owned effects: a return that is refused", function()
	helpers.it("is refused over a held setting changed since, and over a broken file", function()
		for _, text in ipairs({ '{"a":3}', "{}", "broken" }) do
			with_receipt('{"a":1}', function(held)
				helpers.assert_eq(held.publish(), true)
				held.write(held.path, text)
				helpers.assert_eq({ held.restore(), held.read(held.path) }, { false, text })
			end)
		end
	end)

	helpers.it("is owed until the native write is done, and can be asked again", function()
		for name, answer in pairs({ refused = function() return false, "no space" end, raising = function() error("raised") end,
			["claimed only"] = function() return true end }) do
			with_receipt('{"a":1}', function(held)
				helpers.assert_eq(held.publish(), true)
				held.answers[held.path] = answer
				helpers.assert_eq({ held.restore(), held.pending(), held.read(held.path) }, { false, true, '{"a":2}' }, name)
				if name ~= "claimed only" then
					held.answers[held.path] = nil
					helpers.assert_eq({ held.restore(), held.pending(), held.read(held.path) }, { true, false, '{"a":1}' }, name)
				end
			end)
		end
		with_receipt(nil, function(held)
			helpers.assert_eq(held.publish(), true)
			held.on_delete = function() return false end
			helpers.assert_eq({ held.restore(), held.pending(), held.read(held.path) }, { false, true, '{"a":2}' })
			held.on_delete = nil
			helpers.assert_eq({ held.restore(), held.pending(), held.read(held.path) }, { true, false, nil })
			helpers.assert_eq(held.calls[#held.calls], "delete store")
		end)
	end)

	helpers.it("makes an older receipt of the same setting stale, even for equal values", function()
		with_receipt('{"a":1}', function(held)
			helpers.assert_eq(held.publish(), true)
			helpers.assert_eq(held.storage.release_owned(held.owner), true)
			local later = {}
			helpers.assert_eq(held.storage.acquire_owned(later, { "a" }), true)
			local receipt = held.storage.capture_owned(later)
			helpers.assert_eq(held.storage.publish_owned(later, receipt, CHANGE, held.backup .. "2", held.port), true)
			helpers.assert_eq(held.storage.release_owned(later), true)
			helpers.assert_eq(held.storage.acquire_owned(held.owner, { "a" }), true)
			helpers.assert_eq({ held.restore(), held.read(held.path) }, { false, '{"a":2}' }, "the later owner's value is not undone")
			helpers.assert_eq(held.storage.release_owned(held.owner), false, "what could not be put back is still owed")
		end)
	end)
end)
