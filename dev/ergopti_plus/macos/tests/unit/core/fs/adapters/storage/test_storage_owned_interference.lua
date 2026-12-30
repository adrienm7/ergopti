--- tests/unit/core/fs/adapters/storage/test_storage_owned_interference.lua

--- ==============================================================================
--- MODULE: Owned Settings Under Foreign Changes
--- DESCRIPTION:
--- hs.settings has no transaction across keys, so another writer can change an
--- alias between any two native calls. A foreign change is injected at every
--- single read of a publication and of a restore: the operation must refuse and
--- write nothing more, whatever the moment. The other cases fix what a later
--- retry may write again and what an old receipt may still undo.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.fs.owned_settings_fixture")

local with_storage, captured, published = Fixture.with_storage, Fixture.captured, Fixture.published
local present, ABSENT, refuses = Fixture.present, Fixture.ABSENT, Fixture.refuses

--- Runs one step with the last alias changed by another writer at read `at`.
--- Aliases are read in sorted order, so "z" is the last of every pass.
--- @param at number Index of the read, 0 for an undisturbed run.
--- @param step string "publish" or "restore".
--- @return boolean result
--- @return number reads Reads the step made.
--- @return number late Native writes made after the foreign change.
--- @return any value The last alias afterwards.
local function disturbed(at, step)
	local result, reads, late, value
	with_storage({ a = 1, b = 2, z = "mine" }, function(storage, state, values)
		local owner, receipt = captured(storage, { "a", "b", "z" })
		local updates = { a = present(10), b = present(20) }
		if step == "restore" then
			assert(storage.publish_owned(owner, receipt, updates, "/b", state.files))
		end
		state.take()
		state.reads = 0
		state.on.get = function()
			if state.reads == at then
				values["ergopti.z"] = "foreign"
				state.take()
			end
		end
		if step == "publish" then result = storage.publish_owned(owner, receipt, updates, "/b", state.files)
		else result = storage.restore_owned(owner, receipt) end
		state.on.get = nil
		reads, late, value = state.reads, #state.take(), values["ergopti.z"]
	end)
	return result, reads, late, value
end

helpers.describe("Owned settings under a foreign change", function()
	for _, step in ipairs({ "publish", "restore" }) do
		helpers.it(step .. " refuses it at every read and writes nothing after it", function()
			local result, reads = disturbed(0, step)
			helpers.assert_eq(result, true, "undisturbed")
			helpers.assert_true(reads >= 9, "the aliases are read before, between and after the writes: " .. reads)
			for at = 1, reads do
				local refused, _, late, value = disturbed(at, step)
				helpers.assert_eq(refused, false, step .. " at read " .. at)
				helpers.assert_eq(late, 0, step .. " wrote after read " .. at)
				helpers.assert_eq(value, "foreign", step .. " at read " .. at)
			end
		end)
	end

	helpers.it("a retried restore does not write an acknowledged alias again", function()
		with_storage({ a = 1, b = 2 }, function(storage, state, values)
			local owner, receipt = published(storage, state, { "a", "b" }, { a = present(10), b = present(20) })
			state.on.set = function(key)
				if key == "ergopti.a" then values["ergopti.b"] = "foreign"; return true end
			end
			refuses(storage.restore_owned(owner, receipt))
			helpers.assert_eq(state.take(), { "set ergopti.a" })
			state.on.set = nil
			values["ergopti.b"] = 20
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
			helpers.assert_eq(state.take(), { "set ergopti.b" })
			helpers.assert_eq(values, { ["ergopti.a"] = 1, ["ergopti.b"] = 2 })
		end)
	end)

	helpers.it("a publication without effect leaves nothing to undo", function()
		with_storage({ a = 1 }, function(storage, state, values)
			local owner, receipt = captured(storage, { "a" })
			state.on.set = function(key) values[key] = 1; return false end
			refuses(storage.publish_owned(owner, receipt, { a = present(2) }, "/b", state.files))
			state.take()
			values["ergopti.a"] = "foreign"
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
			helpers.assert_eq(state.take(), {})
			helpers.assert_eq(values["ergopti.a"], "foreign")
		end)
	end)
end)

helpers.describe("Owned settings generations", function()
	helpers.it("a direct change followed by another publication is still a later change", function()
		for _, method in ipairs({ "set", "delete", "delete_exact" }) do
			with_storage({ a = 1 }, function(storage, state)
				local cell = method == "set" and present(2) or ABSENT
				local owner, receipt = published(storage, state, { "a" }, { a = cell })
				assert(storage.release_owned(owner))
				assert(storage[method]("a", 2))
				local other, second = captured(storage, { "a" })
				assert(storage.publish_owned(other, second, { a = cell }, "/c", state.files))
				assert(storage.release_owned(other))
				assert(storage.acquire_owned(owner, { "a" }))
				state.take()
				refuses(storage.restore_owned(owner, receipt), method)
				helpers.assert_eq(state.take(), {}, method)
			end)
		end
	end)

	helpers.it("a restore retires a capture taken before it, even when the value comes back", function()
		with_storage({ a = 1 }, function(storage, state, values)
			local owner, receipt = published(storage, state, { "a" }, { a = present(2) })
			local later = assert(storage.capture_owned(owner))
			helpers.assert_eq(storage.validate_owned_capture(owner, later), true)
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
			values["ergopti.a"] = 2
			refuses(storage.validate_owned_capture(owner, later))
		end)
	end)
end)

return true
