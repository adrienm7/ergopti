--- tests/unit/core/fs/adapters/storage/test_storage_owned_transaction.lua

--- ==============================================================================
--- MODULE: Owned Settings Transaction Edges
--- DESCRIPTION:
--- The script manager changes several preferences as one transaction: capture,
--- durable backup, native writes, then restore on refusal. test_exact.lua replays
--- the whole protocol; these cases fix its edges: what is written and what is
--- not, which refusal still owes a restore, and that a receipt loses its rights as
--- soon as anything it captured is replaced.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local Fixture = require("tests.support.core.fs.owned_settings_fixture")

local with_storage, captured, published = Fixture.with_storage, Fixture.captured, Fixture.published
local present, ABSENT, refuses = Fixture.present, Fixture.ABSENT, Fixture.refuses

helpers.describe("Owned settings capture", function()
	helpers.it("returns a detached cell for every alias", function()
		with_storage({ a = { 1, 2 }, off = false }, function(storage, state, values)
			local _, receipt, cells = captured(storage, { "off", "none", "a" })
			helpers.assert_eq(cells, { a = present({ 1, 2 }), off = present(false), none = ABSENT })
			helpers.assert_type(receipt, "table")
			helpers.assert_nil(next(receipt), "the receipt shows nothing of the journal")
			helpers.assert_true(not rawequal(cells.a.value, values["ergopti.a"]))
			helpers.assert_eq(state.effects, {})
		end)
	end)

	helpers.it("answers nil without a gate, on a failed read and during another step", function()
		with_storage({ a = 1 }, function(storage, state)
			helpers.assert_nil(storage.capture_owned({}), "no gate")
			local owner = {}
			assert(storage.acquire_owned(owner, { "a" }))
			state.on.get = function() error("read refused") end
			helpers.assert_eq(table.pack(storage.capture_owned(owner))[1], nil)
			helpers.assert_eq(state.errors, 1, "the native refusal is logged")
			local nested = "unset"
			state.on.get = function() nested = storage.capture_owned(owner) end
			helpers.assert_type(storage.capture_owned(owner), "table")
			helpers.assert_nil(nested, "a reentrant capture is refused")
		end)
	end)

	helpers.it("answers nil when the provider or the adapter changes while it reads", function()
		for _, name in ipairs({ "provider", "get", "set", "clear", "method", "module" }) do
			with_storage({ a = 1 }, function(storage, state)
				local owner = {}
				assert(storage.acquire_owned(owner, { "a" }))
				state.on.get = function()
					if name == "provider" then
						local copy = {}
						for key, value in pairs(state.settings) do copy[key] = value end
						hs.settings = copy
					elseif name == "method" then storage.delete = function() return true end
					elseif name == "module" then package.loaded["core.fs.adapters.storage"] = {}
					else
						local native = state.settings[name]
						state.settings[name] = function(...) return native(...) end
					end
				end
				helpers.assert_nil(storage.capture_owned(owner), name)
			end)
		end
	end)

	helpers.it("keeps only the newest receipt usable", function()
		with_storage({ a = 1 }, function(storage, state)
			local owner, first = captured(storage, { "a" })
			helpers.assert_eq(storage.validate_owned_capture(owner, first), true)
			local second = assert(storage.capture_owned(owner))
			refuses(storage.validate_owned_capture(owner, first), "superseded")
			helpers.assert_eq(storage.validate_owned_capture(owner, second), true)
			refuses(storage.publish_owned(owner, first, { a = present(2) }, "/b", state.files))
			helpers.assert_eq(state.take(), {})
			-- A new gate of the same owner and aliases is another epoch.
			assert(storage.release_owned(owner)); assert(storage.acquire_owned(owner, { "a" }))
			refuses(storage.validate_owned_capture(owner, second), "an earlier gate")
		end)
	end)
end)

helpers.describe("Owned settings capture validation", function()
	helpers.it("is validated against the live values and natives", function()
		for _, change in ipairs({ "value", "absence", "read", "provider", "get", "set", "clear" }) do
			with_storage({ a = 1, b = 2 }, function(storage, state, values)
				local owner, receipt = captured(storage, { "a", "b" })
				if change == "value" then values["ergopti.b"] = 3
				elseif change == "absence" then values["ergopti.b"] = nil
				elseif change == "read" then state.on.get = function() error("read refused") end
				elseif change == "provider" then
					local copy = {}
					for key, value in pairs(state.settings) do copy[key] = value end
					hs.settings = copy
				else
					local native = state.settings[change]
					state.settings[change] = function(...) return native(...) end
				end
				refuses(storage.validate_owned_capture(owner, receipt), change)
				refuses(storage.publish_owned(owner, receipt, { a = present(9) }, "/b", state.files), change)
				helpers.assert_eq(state.take(), {}, change)
				helpers.assert_eq(state.backups, {}, change)
				refuses(storage.pending_owned(owner, receipt), change)
			end)
		end
	end)
end)

helpers.describe("Owned settings publication", function()
	helpers.it("refuses a malformed request and leaves the receipt usable", function()
		with_storage({ a = 1 }, function(storage, state, values)
			local owner, receipt = captured(storage, { "a" })
			local updates, files = { a = present(2) }, state.files
			for label, request in pairs({
				["no updates"] = { nil, "/b", files }, ["foreign alias"] = { { z = present(1) }, "/b", files },
				["empty path"] = { updates, "", files }, ["NUL in the path"] = { updates, "/b\0c", files }, ["NUL first"] = { updates, "\0b", files },
				["numeric path"] = { updates, 42, files }, ["no files"] = { updates, "/b", nil },
				["no reader"] = { updates, "/b", { write_if_unchanged = files.write_if_unchanged } },
				["no writer"] = { updates, "/b", { read_with_status = files.read_with_status } },
			}) do
				refuses(storage.publish_owned(owner, receipt, request[1], request[2], request[3]), label)
				helpers.assert_eq(storage.validate_owned_capture(owner, receipt), true, label)
			end
			refuses(storage.publish_owned({}, receipt, updates, "/b", files), "another owner")
			helpers.assert_eq(state.backups, {})
			helpers.assert_eq(state.errors, 0, "a refused request is no native failure")
			helpers.assert_eq(storage.publish_owned(owner, receipt, updates, "/b", files), true)
			helpers.assert_eq(values["ergopti.a"], 2)
			refuses(storage.validate_owned_capture(owner, receipt), "a used receipt captures nothing any more")
		end)
	end)

	helpers.it("backs up every captured cell, then writes only what changes", function()
		with_storage({ a = 1, b = "same", c = 3, d = 4 }, function(storage, state, values)
			local owner, receipt = captured(storage, { "a", "b", "c", "d", "none" })
			local updates = { a = present(9), b = present("same"), c = ABSENT, none = ABSENT }
			helpers.assert_eq(storage.publish_owned(owner, receipt, updates, "/b", state.files), true)
			helpers.assert_eq(state.take(), { "set ergopti.a", "clear ergopti.c" })
			helpers.assert_eq(values, { ["ergopti.a"] = 9, ["ergopti.b"] = "same", ["ergopti.d"] = 4 })
			helpers.assert_eq(Json.decode(state.backups["/b"]), { format = "ergopti-owned-settings-v1",
				cells = { a = present(1), b = present("same"), c = present(3), d = present(4), none = ABSENT } })
			refuses(storage.pending_owned(owner, receipt))
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
			helpers.assert_eq(state.take(), { "set ergopti.a", "set ergopti.c" }, "only what was written is restored")
			helpers.assert_eq(values,
				{ ["ergopti.a"] = 1, ["ergopti.b"] = "same", ["ergopti.c"] = 3, ["ergopti.d"] = 4 })
			helpers.assert_eq(storage.restore_owned(owner, receipt), true, "restoring twice is done once")
			helpers.assert_eq(state.take(), {})
		end)
	end)

	helpers.it("writes nothing without its own readable backup, and owes nothing", function()
		for _, kind in ipairs({ "taken", "other bytes", "gone" }) do
			with_storage({ a = 1 }, function(storage, state)
				local owner, receipt = captured(storage, { "a" })
				if kind == "taken" then state.backups["/b"] = "someone's file"
				else state.on.backup = function(path)
					state.backups[path] = kind == "other bytes" and "other" or nil
					return true
				end end
				refuses(storage.publish_owned(owner, receipt, { a = present(2) }, "/b", state.files), kind)
				helpers.assert_eq(state.take(), {}, kind)
				refuses(storage.pending_owned(owner, receipt), kind)
				if kind == "taken" then helpers.assert_eq(state.backups["/b"], "someone's file") end
				helpers.assert_type(storage.capture_owned(owner), "table", "the gate is free for a new attempt: " .. kind)
				helpers.assert_eq(storage.release_owned(owner), true, kind)
			end)
		end
	end)
end)

helpers.describe("Owned settings publication debt", function()
	helpers.it("keeps an unsettled backup cleanup as debt, before any native write", function()
		with_storage({ a = 1 }, function(storage, state, values)
			local owner, receipt = captured(storage, { "a" })
			local attempts, settled = 0, false
			state.on.backup = function()
				return false, "lock kept", function() attempts = attempts + 1; return settled, "still locked", true end
			end
			refuses(storage.publish_owned(owner, receipt, { a = present(2) }, "/b", state.files))
			helpers.assert_eq(attempts, 1)
			helpers.assert_eq(state.take(), {})
			helpers.assert_eq(storage.pending_owned(owner, receipt), true)
			refuses(storage.release_owned(owner), "debt holds the gate")
			helpers.assert_nil(storage.capture_owned(owner), "and refuses a new capture")
			refuses(storage.restore_owned(owner, receipt), "still unsettled")
			helpers.assert_eq(attempts, 2)
			settled = true
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
			helpers.assert_eq(attempts, 3)
			refuses(storage.pending_owned(owner, receipt))
			helpers.assert_eq(values["ergopti.a"], 1)
			helpers.assert_eq(storage.release_owned(owner), true)
		end)
	end)

	helpers.it("refuses, without debt, a backup whose cleanup settled after a refused write", function()
		with_storage({ a = 1 }, function(storage, state, values)
			local owner, receipt = captured(storage, { "a" })
			state.on.backup = function() return false, "lock kept", function() return true, nil, false end end
			refuses(storage.publish_owned(owner, receipt, { a = present(2) }, "/b", state.files))
			helpers.assert_eq(state.take(), {})
			refuses(storage.pending_owned(owner, receipt))
			helpers.assert_eq(values["ergopti.a"], 1)
			helpers.assert_eq(storage.release_owned(owner), true)
		end)
	end)

	helpers.it("refuses reentry while it runs", function()
		with_storage({ a = 1 }, function(storage, state, values)
			local owner, receipt = captured(storage, { "a" })
			local nested = {}
			state.on.set = function()
				nested = { storage.validate_owned_capture(owner, receipt), storage.restore_owned(owner, receipt),
					storage.publish_owned(owner, receipt, { a = present(5) }, "/c", state.files), storage.release_owned(owner) }
			end
			helpers.assert_eq(storage.publish_owned(owner, receipt, { a = present(2) }, "/b", state.files), true)
			helpers.assert_eq(nested, { false, false, false, false })
			helpers.assert_eq(values["ergopti.a"], 2)
			helpers.assert_nil(state.backups["/c"])
		end)
	end)
end)

helpers.describe("Owned settings publication refusals", function()
	helpers.it("stops at a refused write and says whether it owes a restore", function()
		for _, case in ipairs({
			-- A setter that undid its effect owes nothing; one that kept it does.
			{ "first write refused without effect", function(values, key) if key == "ergopti.a" then values[key] = 1; return false end end,
				{ "set ergopti.a" }, false },
			{ "second write refused without effect", function(values, key) if key == "ergopti.b" then values[key] = 2; return false end end,
				{ "set ergopti.a", "set ergopti.b" }, true },
			{ "first write refused after its effect", function(_, key) if key == "ergopti.a" then return false end end,
				{ "set ergopti.a" }, true },
			{ "acknowledged without effect", function(values, key) if key == "ergopti.a" then values[key] = 1; return true end end,
				{ "set ergopti.a" }, false },
			{ "a third value appears", function(values, key) if key == "ergopti.a" then values[key] = 77 end end,
				{ "set ergopti.a" }, true },
		}) do
			with_storage({ a = 1, b = 2, c = 3 }, function(storage, state, values)
				local owner, receipt = captured(storage, { "a", "b", "c" })
				state.on.set = function(key)
					local result = case[2](values, key)
					if result ~= nil then return result end
				end
				local updates = { a = present(10), b = present(20), c = present(30) }
				refuses(storage.publish_owned(owner, receipt, updates, "/b", state.files), case[1])
				helpers.assert_eq(state.take(), case[3], case[1])
				helpers.assert_eq(storage.pending_owned(owner, receipt), case[4], case[1])
				helpers.assert_eq(storage.release_owned(owner), not case[4], case[1])
			end)
		end
	end)
end)

helpers.describe("Owned settings restore", function()
	helpers.it("closes an unused receipt without writing", function()
		with_storage({ a = 1 }, function(storage, state, values)
			local owner, receipt = captured(storage, { "a" })
			refuses(storage.restore_owned({}, receipt), "another owner")
			refuses(storage.restore_owned(owner, {}), "a forged receipt")
			-- Nothing was published, so a foreign change is not ours to undo.
			values["ergopti.a"] = 5
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
			helpers.assert_eq(values["ergopti.a"], 5)
			helpers.assert_eq(state.take(), {})
			helpers.assert_eq(storage.release_owned(owner), true)
		end)
	end)

	helpers.it("clears what was absent, sets what was present, and nothing else", function()
		with_storage({ a = 1, b = 2 }, function(storage, state, values)
			local owner, receipt = published(storage, state, { "a", "b", "new" },
				{ a = ABSENT, new = present("n") })
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
			helpers.assert_eq(state.take(), { "set ergopti.a", "clear ergopti.new" })
			helpers.assert_eq(values, { ["ergopti.a"] = 1, ["ergopti.b"] = 2 })
			refuses(storage.pending_owned(owner, receipt))
		end)
	end)

	helpers.it("keeps its debt through a refused step and finishes on retry", function()
		for _, case in ipairs({
			{ "refused without effect", function(values, key) values[key] = 20; return false end },
			{ "refused after its effect", function() return false end },
			{ "raised after its effect", function() error("interrupted") end },
		}) do
			with_storage({ a = 1, b = 2 }, function(storage, state, values)
				local owner, receipt = published(storage, state, { "a", "b" }, { a = present(10), b = present(20) })
				state.on.set = function(key) if key == "ergopti.b" then return case[2](values, key) end end
				refuses(storage.restore_owned(owner, receipt), case[1])
				helpers.assert_eq(state.take(), { "set ergopti.a", "set ergopti.b" }, case[1])
				helpers.assert_eq(storage.pending_owned(owner, receipt), true, case[1])
				refuses(storage.release_owned(owner), case[1])
				helpers.assert_nil(storage.capture_owned(owner), case[1])
				state.on.set = nil
				helpers.assert_eq(storage.restore_owned(owner, receipt), true, case[1])
				helpers.assert_eq(state.take(), { "set ergopti.b" }, "a restored alias is not written again: " .. case[1])
				helpers.assert_eq(values, { ["ergopti.a"] = 1, ["ergopti.b"] = 2 }, case[1])
				refuses(storage.pending_owned(owner, receipt), case[1])
				helpers.assert_eq(storage.release_owned(owner), true, case[1])
			end)
		end
	end)
end)

helpers.describe("Owned settings restore admission", function()
	helpers.it("stops when another alias changes between two restored ones", function()
		with_storage({ a = 1, b = 2 }, function(storage, state, values)
			local owner, receipt = published(storage, state, { "a", "b" }, { a = present(10), b = present(20) })
			state.on.set = function(key) if key == "ergopti.a" then values["ergopti.b"] = "foreign" end end
			refuses(storage.restore_owned(owner, receipt))
			helpers.assert_eq(state.take(), { "set ergopti.a" })
			helpers.assert_eq(values["ergopti.b"], "foreign", "the foreign value is never overwritten")
			helpers.assert_eq(storage.pending_owned(owner, receipt), true)
		end)
	end)

	helpers.it("refuses once a pinned file method was replaced after publication", function()
		for _, method in ipairs({ "read_with_status", "write_if_unchanged" }) do
			with_storage({ a = 1 }, function(storage, state, values)
				local owner, receipt = published(storage, state, { "a" }, { a = present(2) })
				local native = state.files[method]
				state.files[method] = function(...) return native(...) end
				refuses(storage.restore_owned(owner, receipt), method)
				helpers.assert_eq(state.take(), {}, method)
				state.files[method] = native
				helpers.assert_eq(storage.restore_owned(owner, receipt), true, method)
				helpers.assert_eq(values["ergopti.a"], 1, method)
			end)
		end
	end)

	helpers.it("never undoes a later change that left the same value", function()
		for _, later in ipairs({ "set", "delete", "delete_exact", "publish", "restore" }) do
			with_storage({ a = 1 }, function(storage, state, values)
				local gone = later:find("delete", 1, true) ~= nil
				local owner, receipt = published(storage, state, { "a" }, { a = gone and ABSENT or present(2) })
				assert(storage.release_owned(owner))
				if later == "set" then assert(storage.set("a", 2))
				elseif gone then assert(storage[later]("a"))
				else
					local other, second = captured(storage, { "a" })
					assert(storage.publish_owned(other, second, { a = present(later == "restore" and 3 or 2) }, "/c", state.files))
					if later == "restore" then assert(storage.restore_owned(other, second)) end
					assert(storage.release_owned(other))
				end
				state.take()
				assert(storage.acquire_owned(owner, { "a" }))
				refuses(storage.restore_owned(owner, receipt), later)
				helpers.assert_eq(state.take(), {}, later)
				helpers.assert_eq(values["ergopti.a"], (not gone) and 2 or nil, later)
			end)
		end
	end)

	helpers.it("leaves an unrelated earlier receipt valid", function()
		with_storage({ a = 1, b = 1 }, function(storage, state, values)
			local owner, receipt = published(storage, state, { "a" }, { a = present(2) })
			local other, second = captured(storage, { "b" })
			assert(storage.publish_owned(other, second, { b = present(5) }, "/c", state.files))
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
			helpers.assert_eq(values, { ["ergopti.a"] = 1, ["ergopti.b"] = 5 })
		end)
	end)
end)

return true
