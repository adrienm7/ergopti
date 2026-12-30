--- tests/unit/core/fs/test_engine_storage_owned_gates.lua

--- ==============================================================================
--- MODULE: Storage Owned-Alias Gate Boundaries
--- DESCRIPTION:
--- Drives core/fs/engine/storage_owned at the edges the shared contract leaves
--- open: each gate condition on its own, reentry from a pending() callback, the
--- weak receipt tables and the exact refusal log.
--- ==============================================================================

local helpers = require("tests.helpers")
local json = require("core.text.engine.json")
local Owned = require("core.fs.engine.storage_owned")

local SUBJECT = "tests.virtual.storage_owned_gates"
-- The adapter capabilities a receipt pins, spelled from the Storage port.
local PINNED = { "acquire_owned", "release_owned", "capture_owned", "publish_owned", "restore_owned",
	"pending_owned", "forget_owned", "set", "delete", "clear" }

--- A valid declaration with overrides applied.
local function declaration(overrides)
	local options = { name = SUBJECT, module = {}, logical_key = function() return true end,
		logger = { error = function() end }, log = "tests.gates" }
	for key, value in pairs(overrides or {}) do options[key] = value end
	return options
end

--- Runs body with a fresh adapter without optional hooks, loaded under SUBJECT.
--- @param body function Receives owned, adapter, logged.
--- @param overrides table|nil Declaration overrides.
local function with_owned(body, overrides)
	local adapter, logged = {}, {}
	for _, method in ipairs(PINNED) do adapter[method] = function() end end
	local options = declaration(overrides)
	options.module = adapter
	options.logger = { error = function(tag, template, detail)
		logged[#logged + 1] = { tag = tag, template = template, detail = detail }
	end }
	local owned = Owned.new(options)
	local previous = package.loaded[SUBJECT]
	package.loaded[SUBJECT] = adapter
	local ok, failure = xpcall(body, debug.traceback, owned, adapter, logged)
	package.loaded[SUBJECT] = previous
	if not ok then error(failure, 0) end
end

--- Records a receipt as an adapter's capture does.
local function capture(owned, owner, fields)
	local gate = assert(owned.gates[owner])
	gate.sequence = gate.sequence + 1
	local receipt = {}
	local record = { owner = owner, keys = Owned.copy(gate.keys), epoch = gate.epoch, sequence = gate.sequence,
		pending = false, methods = owned.methods() }
	for key, value in pairs(fields or {}) do record[key] = value end
	owned.receipts[receipt] = record
	return receipt, record
end

--- An owner holding one released receipt.
local function released(owned)
	local owner = {}
	assert(owned.acquire(owner, { "a" }))
	local receipt, record = capture(owned, owner)
	assert(owned.release(owner))
	return owner, receipt, record
end

helpers.describe("storage owned: live adapter (engine-storage-owned)", function()
	helpers.it("admits acquisition, authority and pinned methods when the adapter declares no hook", function()
		with_owned(function(owned)
			local owner = {}
			helpers.assert_true(owned.acquire(owner, { "a" }))
			local receipt, record = capture(owned, owner)
			helpers.assert_type(owned.authority(owner, receipt, true), "table")
			helpers.assert_true(owned.live(record))
		end)
	end)

	helpers.it("pins exactly the port's methods and each optional one the adapter has", function()
		with_owned(function(owned, adapter)
			local expected = {}
			for _, method in ipairs(PINNED) do expected[method] = adapter[method] end
			local function assert_pins()
				local methods, count = owned.methods(), 0
				for method, callback in pairs(methods) do
					count = count + 1
					helpers.assert_true(rawequal(callback, expected[method]), method)
				end
				for method in pairs(expected) do helpers.assert_true(methods[method] ~= nil, method) end
				return count
			end
			helpers.assert_eq(assert_pins(), 10)
			adapter.set_many, adapter.delete_exact = function() end, function() end
			expected.set_many, expected.delete_exact = adapter.set_many, adapter.delete_exact
			helpers.assert_eq(assert_pins(), 12)
		end)
	end)
end)

helpers.describe("storage owned: alias gates (engine-storage-owned)", function()
	helpers.it("returns a sorted detached alias list and nil for every malformed one", function()
		with_owned(function(owned)
			local source = { "c", "a", "b" }
			local list = owned.alias_list(source)
			helpers.assert_eq(list, { "a", "b", "c" })
			helpers.assert_eq(source, { "c", "a", "b" }, "the caller's list is left as it was")
			for label, bad in pairs({
				["not a table"] = "a", empty = {}, zero = { [0] = "a" }, fraction = { "a", [1.5] = "b" },
				textual = { "a", key = "b" }, number = { 1 }, blank = { "" }, nul = { "a\0b" },
				repeated = { "a", "a" }, metatable = setmetatable({ "a" }, {}),
			}) do
				helpers.assert_nil(owned.alias_list(bad), label)
			end
			helpers.assert_nil(owned.alias_list(nil), "nil")
		end)
	end)

	helpers.it("opens a gate at sequence zero with a growing epoch", function()
		with_owned(function(owned)
			local first, second = {}, {}
			helpers.assert_true(owned.acquire(first, { "a" }))
			helpers.assert_true(owned.acquire(second, { "b" }))
			helpers.assert_eq(owned.gates[first].sequence, 0)
			helpers.assert_eq(owned.gates[first].busy, false)
			helpers.assert_eq(owned.gates[second].epoch, owned.gates[first].epoch + 1)
		end)
	end)

	helpers.it("refuses a receipt captured before its gate was reopened", function()
		with_owned(function(owned)
			local owner = {}
			helpers.assert_true(owned.acquire(owner, { "a" }))
			local stale = capture(owned, owner)
			helpers.assert_true(owned.release(owner))
			helpers.assert_true(owned.acquire(owner, { "a" }))
			local fresh = capture(owned, owner)
			owned.receipts[stale].sequence = owned.gates[owner].sequence
			helpers.assert_nil(owned.authority(owner, stale, true), "another epoch cannot publish")
			helpers.assert_type(owned.authority(owner, stale, false), "table", "but may still restore")
			helpers.assert_type(owned.authority(owner, fresh, true), "table")
		end)
	end)

	helpers.it("refuses authority without a gate, or over other aliases", function()
		with_owned(function(owned)
			local owner = {}
			helpers.assert_true(owned.acquire(owner, { "a" }))
			local receipt = capture(owned, owner)
			local gate, record = owned.authority(owner, receipt, true)
			helpers.assert_true(rawequal(gate, owned.gates[owner]) and rawequal(record, owned.receipts[receipt]))
			helpers.assert_true(owned.release(owner))
			helpers.assert_nil(owned.authority(owner, receipt, false), "no gate")
			helpers.assert_true(owned.acquire(owner, { "b" }))
			helpers.assert_nil(owned.authority(owner, receipt, false), "another alias set")
		end)
	end)

	helpers.it("refuses authority once another module sits under the adapter's name", function()
		with_owned(function(owned, adapter)
			local owner = {}
			helpers.assert_true(owned.acquire(owner, { "a" }))
			local receipt = capture(owned, owner)
			package.loaded[SUBJECT] = {}
			local result = owned.authority(owner, receipt, false)
			package.loaded[SUBJECT] = adapter
			helpers.assert_nil(result)
		end)
	end)
end)

helpers.describe("storage owned: release and debt (engine-storage-owned)", function()
	helpers.it("refuses a release from inside pending() and releases every alias after it", function()
		with_owned(function(owned)
			local calls, nested = 0, nil
			local owner = {}
			owner.pending = function()
				calls = calls + 1
				if calls == 1 then nested = owned.release(owner) end
				return false
			end
			helpers.assert_true(owned.acquire(owner, { "a", "b" }))
			helpers.assert_true(owned.release(owner))
			helpers.assert_eq(nested, false)
			helpers.assert_eq(calls, 1)
			helpers.assert_nil(owned.aliases.a)
			helpers.assert_nil(owned.aliases.b)
		end)
	end)

	helpers.it("keeps the gate for a pending field that does not answer false", function()
		with_owned(function(owned)
			for label, pending in pairs({ flag = false, text = "no", ["silent function"] = function() end }) do
				local owner = { pending = pending }
				helpers.assert_true(owned.acquire(owner, { label }))
				helpers.assert_eq(owned.release(owner), false, label)
				owner.pending = nil
				helpers.assert_true(owned.release(owner), label)
			end
		end)
	end)

	helpers.it("reads only the owner's own pending field", function()
		with_owned(function(owned)
			local owner = setmetatable({}, { __index = { pending = function() return true end } })
			helpers.assert_true(owned.acquire(owner, { "a" }))
			helpers.assert_true(owned.release(owner))
		end)
	end)

	helpers.it("reports pending debt only for this owner's record marked exactly true", function()
		with_owned(function(owned)
			local owner = {}
			helpers.assert_true(owned.acquire(owner, { "a" }))
			local receipt, record = capture(owned, owner)
			helpers.assert_eq(owned.pending(owner, {}), false)
			record.pending = true
			helpers.assert_eq(owned.pending({}, receipt), false)
			helpers.assert_eq(owned.pending(owner, receipt), true)
			record.pending = "later"
			helpers.assert_eq(owned.pending(owner, receipt), false)
		end)
	end)
end)

helpers.describe("storage owned: detached updates (engine-storage-owned)", function()
	helpers.it("returns exactly the validated cells", function()
		with_owned(function(owned)
			local owner = {}
			helpers.assert_true(owned.acquire(owner, { "a", "b" }))
			local out = owned.updates(owner, { a = { present = true, value = false }, b = { present = false } })
			helpers.assert_eq(out, { a = { present = true, value = false }, b = { present = false } })
		end)
	end)

	helpers.it("refuses a non-table, a foreign alias and every malformed cell", function()
		with_owned(function(owned)
			local owner, other = {}, {}
			helpers.assert_true(owned.acquire(owner, { "a" }))
			helpers.assert_true(owned.acquire(other, { "b" }))
			helpers.assert_nil(owned.updates(owner, nil))
			helpers.assert_nil(owned.updates(owner, "a"))
			helpers.assert_nil(owned.updates(owner, setmetatable({ a = { present = false } }, {})))
			helpers.assert_nil(owned.updates(nil, { { present = false } }), "a non-text key")
			for label, cell in pairs({
				["a foreign alias"] = false, ["a non-table cell"] = "x",
				["a cell with a metatable"] = setmetatable({ present = false }, {}),
				["a numeric presence"] = { present = 1, value = 1 },
				["no presence"] = {},
				["an unsupported value"] = { present = true, value = print },
				["an extra field"] = { present = false, other = 1 },
			}) do
				local updates = cell == false and { b = { present = false } } or { a = cell }
				helpers.assert_nil(owned.updates(owner, updates), label)
			end
		end)
	end)
end)

helpers.describe("storage owned: finalization (engine-storage-owned)", function()
	helpers.it("refuses an unknown receipt and a non-table owner", function()
		with_owned(function(owned)
			local owner = released(owned)
			helpers.assert_eq(owned.forget(owner, {}), false)
			helpers.assert_eq(owned.forget(nil, {}), false)
			local text_receipt = {}
			owned.receipts[text_receipt] = { owner = "owner", pending = false }
			helpers.assert_eq(owned.forget("owner", text_receipt), false, "a text owner")
		end)
	end)

	helpers.it("forgets a journal without pending() and refuses a non-function pending field", function()
		with_owned(function(owned)
			local owner, receipt = released(owned)
			owner.pending = true
			helpers.assert_eq(owned.forget(owner, receipt), false)
			owner.pending = false
			helpers.assert_eq(owned.forget(owner, receipt), false)
			owner.pending = nil
			helpers.assert_eq(owned.forget(owner, receipt), true)
		end)
	end)

	helpers.it("refuses a pending() that throws, stays silent or replaces itself", function()
		with_owned(function(owned)
			local owner, receipt = released(owned)
			for label, pending in pairs({
				throws = function() error("modelled") end,
				silent = function() end,
				replaced = function() owner.pending = function() return false end; return false end,
			}) do
				owner.pending = pending
				helpers.assert_eq(owned.forget(owner, receipt), false, label)
			end
			owner.pending = function() return false end
			helpers.assert_eq(owned.forget(owner, receipt), true, "a refusal leaves no finalizing mark")
		end)
	end)
end)

helpers.describe("storage owned: finalization reentry (engine-storage-owned)", function()
	helpers.it("refuses new work and a second finalization while pending() runs", function()
		with_owned(function(owned)
			local owner, receipt = released(owned)
			local acquired, forgotten, calls = nil, nil, 0
			owner.pending = function()
				calls = calls + 1
				if calls == 1 then
					acquired = owned.acquire(owner, { "b" })
					forgotten = owned.forget(owner, receipt)
				end
				return false
			end
			helpers.assert_eq(owned.forget(owner, receipt), true)
			helpers.assert_eq(acquired, false)
			helpers.assert_eq(forgotten, false)
			helpers.assert_eq(calls, 1)
			helpers.assert_true(owned.acquire(owner, { "b" }), "the mark is lifted afterwards")
		end)
	end)

	helpers.it("refuses a journal that pending() left unsettled or replaced", function()
		with_owned(function(owned)
			local owner, receipt, record = released(owned)
			owner.pending = function() record.pending = true; return false end
			helpers.assert_eq(owned.forget(owner, receipt), false)
			helpers.assert_true(rawequal(record.owner, owner))
			record.pending = false
			owner.pending = function()
				owned.receipts[receipt] = { owner = owner, pending = false }
				return false
			end
			helpers.assert_eq(owned.forget(owner, receipt), false)
		end)
	end)

	helpers.it("lets a forgotten owner and a dropped receipt be collected", function()
		with_owned(function(owned)
			local receipt
			do
				local owner
				owner, receipt = released(owned)
				assert(owned.forget(owner, receipt))
			end
			collectgarbage(); collectgarbage()
			helpers.assert_nil(owned.receipts[receipt].owner_box[1], "the tombstone holds its owner weakly")
			receipt = nil
			collectgarbage(); collectgarbage()
			helpers.assert_nil(next(owned.receipts), "a dropped receipt leaves the table")
		end)
	end)
end)

helpers.describe("storage owned: guarded native step (engine-storage-owned)", function()
	helpers.it("logs a throw under the adapter's tag with the failure text", function()
		with_owned(function(owned, _, logged)
			local gate = { busy = false }
			local result, cells = owned.guard(gate, function() error("native refusal", 0) end)
			helpers.assert_eq(result, false)
			helpers.assert_nil(cells)
			helpers.assert_eq(logged, { { tag = "tests.gates", template = "Owned storage operation refused — %s.",
				detail = "native refusal" } })
			helpers.assert_eq(gate.busy, false)
		end)
	end)
end)

helpers.describe("storage owned: exact alias bytes and pending markers (engine-storage-owned)", function()
	helpers.it("refuses an alias that starts with a NUL byte", function()
		with_owned(function(owned)
			helpers.assert_nil(owned.alias_list({ "\0a" }))
			helpers.assert_eq(owned.acquire({}, { "\0a" }), false)
		end)
	end)

	helpers.it("holds the gate while pending is not a plain function, even a callable object", function()
		with_owned(function(owned)
			local owner = {}
			helpers.assert_true(owned.acquire(owner, { "a" }))
			owner.pending = setmetatable({}, { __call = function() return false end })
			helpers.assert_eq(owned.release(owner), false)
			owner.pending = function() return false end
			helpers.assert_eq(owned.release(owner), true)
		end)
	end)
end)
