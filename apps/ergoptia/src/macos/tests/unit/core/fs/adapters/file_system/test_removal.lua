--- tests/unit/core/fs/adapters/file_system/test_removal.lua

--- ==============================================================================
--- MODULE: FileSystem Conditional Removal
--- DESCRIPTION:
--- remove_if_unchanged() undoes a file the driver created. It may unlink only
--- the exact bytes it was told about, once, and its receipt settles the lock
--- without ever unlinking what another process put there since.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

local returns = World.assert_returns
local pack = table.pack
local refuse, raise, hold_lock = World.refuse, World.raise, World.hold_lock
local NOT_RELEASED, STILL_HELD = World.NOT_RELEASED, World.STILL_HELD

local LOCKED, UNLOCK = "open a+ LOCK\nlock LOCK\n", "unlock LOCK"
local REMOVED = LOCKED .. "remove /w/a\n" .. UNLOCK
local OURS = { status = "ok", content = "ours" }


--- Runs a scenario over an existing /w/a, once per diagnostic owner.
--- `remove` calls the adapter and `reports()` joins what its owner or the log got.
local function each_owner(scenario, options)
	for _, owned in ipairs({ true, false }) do
		World.with(function(world, fs)
			world.directory(World.LOCK_DIRECTORY)
			world.file("/w/a", "ours")
			local categories = {}
			local on_error = owned and function(category) categories[#categories + 1] = category end or nil
			local function remove(admission, path) return fs.remove_if_unchanged(path or "/w/a", OURS, on_error, admission) end
			local function reports() return owned and table.concat(categories, ",") or world.levels() end
			scenario(world, remove, reports, owned)
			if owned then helpers.assert_eq(world.log, {}) end
		end, options)
	end
end


-- { what happens, how, detail with an owner, detail without, trace, categories, severities }
local CHANGED = "conditional removal source changed"

local UNTOUCHED = LOCKED .. UNLOCK

local CHANGES = {
	{ "other bytes", function(world) world.after.lock = function() world.edit("/w/a", "mine") end end,
		CHANGED, CHANGED, UNTOUCHED, "removal", "error" },
	{ "a file gone", function(world) world.after.lock = function() world.nodes["/w/a"] = nil end end,
		CHANGED, "source changed before removal: absent", UNTOUCHED, "removal", "error" },
	{ "an unreadable file", function(world) world.before.read = refuse(nil, "denied") end,
		CHANGED, "source changed before removal: denied", UNTOUCHED, "read,removal", "error,error" },
	{ "a folder in its place", function(world) world.after.lock = function() world.nodes["/w/a"].mode = "directory" end end,
		"conditional removal final entry changed", nil, UNTOUCHED, "removal", "error" },
	{ "a link in its place", function(world)
		world.file("/w/b", "ours")
		world.after.lock = function() world.link("/w/a", "/w/b") end
	end, "resolved target changed before publication", nil, UNTOUCHED, "removal", "error" },
	{ "an entry it cannot inspect", function(world) world.at_probe("/w/a", 4, refuse(5)) end,
		"conditional removal final entry changed", nil, UNTOUCHED, "removal", "error" },
	{ "a route it cannot prove after the read", function(world) world.at_probe("/w/a", 8, refuse(5)) end,
		"lstat returned an unexpected value for '/w/a'", nil, UNTOUCHED, "removal", "error" },
	{ "a refused unlink", function(world) world.before.remove = refuse(nil, "denied") end, "denied", nil, UNTOUCHED, "removal", "error" },
	{ "a raised unlink", function(world) world.before.remove = raise("boom") end, "boom", nil, UNTOUCHED, "removal", "error" },
	{ "an error raised meanwhile", function(world)
		world.after.lock = function()
			world.nodes["/w/a"] = nil
			require("core.fs.engine.dir").try_entries = raise("listing raised")
		end
	end, "listing raised", nil, UNTOUCHED, "removal", "error" },
}

-- The proofs that read a parent link: 1 resolves the route, 2 to 8 surround the
-- source read under the lock, 9 to 14 prove the absence after the unlink.
local TARGET, MOVED = "symlink target changed: /w/link", "resolved target changed before publication"


helpers.describe("FileSystem.remove_if_unchanged", function()
	helpers.it("unlinks the exact bytes under the lock and proves the absence", function()
		each_owner(function(world, remove, reports)
			local removed, detail, receipt, cleanup = remove()
			helpers.assert_eq({ removed, detail }, { true })
			helpers.assert_eq(world.take_trace(), REMOVED)
			helpers.assert_eq({ world.names("/w"), reports() }, { "cwd,home", "" })
			helpers.assert_eq({ receipt.path, receipt.expected, receipt.removed }, { "/w/a", OURS, true })
			returns(pack(receipt.is_settled()), true)
			returns(pack(receipt.retry()), true)
			returns(pack(cleanup()), true, nil, true)
			helpers.assert_eq((receipt.matches_source()), true)
			helpers.assert_eq({ rawequal(receipt.retry_cleanup, cleanup), world.take_trace() }, { true, "" })
			world.file("/w/a", "foreign")
			returns(pack(receipt.matches_source()), false, "conditional removal source was recreated")
			returns(pack(receipt.retry()), false, "conditional removal source was recreated")
			helpers.assert_eq(world.bytes("/w/a"), "foreign")
		end)
	end)

	helpers.it("needs an exact regular source and a callable admission", function()
		World.with(function(world, fs)
			world.file("/w/a", "ours")
			for _, case in ipairs({
				{ "", OURS }, { 5, OURS }, { "/w/a", nil }, { "/w/a", "ours" }, { "/w/a", { status = "absent" } },
				{ "/w/a", { status = "absent", content = "ours" } }, { "/w/a", { status = "ok" } }, { "/w/a", { content = "ours" } },
			}) do
				returns(pack(fs.remove_if_unchanged(case[1], case[2])), false, "conditional removal requires an exact regular source")
			end
			returns(pack(fs.remove_if_unchanged("/w/a", OURS, nil, true)), false, "removal admission must be a function")
			helpers.assert_eq({ world.take_trace(), world.log }, { "", {} })
		end)
	end)

	helpers.it("refuses a final entry that is no regular file, before the lock", function()
		for _, arrange in ipairs({
			function(world) world.file("/w/b", "ours"); world.link("/w/a", "/w/b") end,
			function(world) world.nodes["/w/a"] = nil end,
			function(world) world.nodes["/w/a"].mode = "directory" end,
			function(world) world.at_probe("/w/a", 1, refuse(5)) end,
		}) do
			each_owner(function(world, remove, reports)
				arrange(world)
				returns(pack(remove()), false, "conditional removal requires a regular final entry")
				helpers.assert_eq({ world.take_trace(), reports() }, { "", "" })
			end)
		end
	end)

	helpers.it("reports an unresolved route, then a refused lock", function()
		each_owner(function(world, remove, reports, owned)
			world.at_probe("/w/a", 2, refuse(5))
			returns(pack(remove()), false, "lstat returned an unexpected value for '/w/a'")
			helpers.assert_eq(reports(), "")
			world.before.lock = refuse(nil, "busy")
			returns(pack(remove()), false, "busy")
			helpers.assert_eq({ reports(), world.take_trace() }, { owned and "removal" or "error", "open a+ LOCK" })
		end)
	end)
end)


helpers.describe("FileSystem.remove_if_unchanged refusals", function()
	for _, case in ipairs(CHANGES) do
		helpers.it("keeps the entry after " .. case[1], function()
			each_owner(function(world, remove, reports, owned)
				case[2](world)
				local removed, detail, receipt, cleanup = remove()
				helpers.assert_eq({ removed, detail }, { false, owned and case[3] or case[4] or case[3] })
				helpers.assert_eq({ receipt.removed, receipt.is_settled() }, { false, true })
				returns(pack(cleanup()), true, nil, false)
				helpers.assert_eq({ world.take_trace(), reports() }, { case[5], owned and case[6] or case[7] })
				if not owned then helpers.assert_contains(world.log[#world.log].text, detail) end
			end)
		end)
	end

	for nth, detail in ipairs({
		false, TARGET, MOVED, TARGET, TARGET, TARGET, TARGET, MOVED,
		TARGET, MOVED, "conditional removal final entry changed", TARGET, TARGET, MOVED,
	}) do
		helpers.it("notices a parent link retargeted before proof " .. nth, function()
			World.with(function(world, fs)
				world.file("/w/old/a", "ours")
				world.file("/w/new/a", "ours")
				world.link("/w/link", "/w/old")
				world.at_probe("/w/link", nth, function() world.nodes["/w/link"].target = "/w/new" end)
				local removed, reason, receipt = fs.remove_if_unchanged("/w/link/a", OURS)
				helpers.assert_eq({ removed, reason }, { detail == false, detail or nil })
				helpers.assert_eq(receipt.removed, detail == false or nth >= 9)
				helpers.assert_eq({ world.bytes("/w/old/a") ~= nil, world.bytes("/w/new/a") ~= nil }, { nth < 9, nth > 1 })
			end)
		end)
	end

	helpers.it("asks its admission once, after the last read", function()
		each_owner(function(world, remove)
			local asked = {}
			local removed = remove(function(...)
				asked[#asked + 1] = select("#", ...)
				helpers.assert_eq(world.bytes("/w/a"), "ours")
				return true
			end)
			helpers.assert_eq({ removed, asked }, { true, { 0 } })
		end)
		for _, refusal in ipairs({ function() return false end, function() return "yes" end, function() end, raise("boom") }) do
			each_owner(function(world, remove, reports, owned)
				local removed, detail, receipt = remove(refusal)
				helpers.assert_eq({ removed, detail, receipt.removed }, { false, "removal admission refused", false })
				helpers.assert_eq({ world.bytes("/w/a"), world.take_trace() }, { "ours", UNTOUCHED })
				helpers.assert_eq(reports(), owned and "removal" or "error")
			end)
		end
	end)

	helpers.it("refuses to call a recreated file removed", function()
		each_owner(function(world, remove, reports, owned)
			world.after.remove = function() world.file("/w/a", "ours") end
			local removed, detail, receipt, cleanup = remove()
			helpers.assert_eq({ removed, detail, receipt.removed }, { false, "conditional removal source was recreated", true })
			returns(pack(cleanup()), true, nil, true)
			helpers.assert_eq({ world.bytes("/w/a"), world.take_trace(), reports() }, { "ours", REMOVED, owned and "removal" or "error" })
		end)
	end)
end)


helpers.describe("FileSystem.remove_if_unchanged release", function()
	helpers.it("succeeds with the reason of a partial release", function()
		each_owner(function(world, remove, reports, owned)
			world.before.unlock = refuse(nil, "unlock refused")
			local removed, detail, receipt = remove()
			helpers.assert_eq({ removed, detail, receipt.is_settled() }, { true, "unlock refused", true })
			helpers.assert_eq(reports(), owned and "cleanup" or "warn")
		end)
	end)

	-- The third column is the reason given beside a success.
	for _, case in ipairs({
		{ "unlock", refuse(nil, "unlock refused"), "unlock refused" }, { "unlock", refuse(false), "explicit unlock failed" },
		{ "unlock", refuse(nil), "explicit unlock failed" }, { "unlock", refuse("yes"), "yes" }, { "unlock", raise("boom"), "boom" },
		{ "close", refuse(nil, "close refused"), "close refused" }, { "close", refuse(false), "lock handle close failed" },
		{ "close", refuse(nil), "lock handle close failed" }, { "close", refuse("yes"), "yes" }, { "close", raise("boom"), "boom" },
	}) do
		helpers.it("names a partial " .. case[1] .. " as " .. case[3], function()
			World.with(function(world, fs)
				world.directory(World.LOCK_DIRECTORY)
				world.file("/w/a", "ours")
				world.before[case[1]] = function(path) if world.readable(path) == "LOCK" then return case[2]() end end
				local removed, detail = fs.remove_if_unchanged("/w/a", OURS)
				helpers.assert_eq({ removed, detail, world.levels() }, { true, case[3], "warn" })
			end)
		end)
	end

	helpers.it("keeps a removal pending until its lock settles, without unlinking again", function()
		each_owner(function(world, remove, reports, owned)
			hold_lock(world)
			local removed, detail, receipt, cleanup = remove()
			helpers.assert_eq({ removed, detail }, { false, NOT_RELEASED })
			helpers.assert_eq({ receipt.removed, receipt.is_settled() }, { true, false })
			returns(pack(cleanup()), false, STILL_HELD, true)
			returns(pack(receipt.retry()), false, STILL_HELD)
			-- The next request answers with the same owner.
			local again = pack(remove())
			helpers.assert_eq({ again.n, again[1], again[2] }, { 4, false, STILL_HELD })
			helpers.assert_eq({ rawequal(again[3], receipt), rawequal(again[4], cleanup) }, { true, true })
			helpers.assert_eq(reports(), owned and "cleanup,cleanup,cleanup,cleanup" or "error,error,error,error")
			world.take_trace()
			world.before.unlock = refuse(true)
			again = pack(remove())
			helpers.assert_eq({ again.n, again[1], again[2], rawequal(again[3], receipt) }, { 4, true, nil, true })
			helpers.assert_eq(world.take_trace(), "", "the settled removal is acknowledged without a native call")
			helpers.assert_eq({ receipt.is_settled(), reports():match("[^,]+$") }, { true, owned and "cleanup" or "warn" })
			-- Nothing is pending any more: a later request is a new one.
			world.before = {}
			returns(pack(remove()), false, "conditional removal requires a regular final entry")
		end, { held = true })
	end)

	helpers.it("reports the settlement of its cleanup callback exactly once", function()
		each_owner(function(world, remove, reports, owned)
			hold_lock(world)
			local _, _, receipt, cleanup = remove()
			world.before.unlock = refuse(true)
			returns(pack(cleanup()), true, "attempt to use a closed file", true)
			returns(pack(cleanup()), true, nil, true)
			helpers.assert_eq({ receipt.is_settled(), reports() }, { true, owned and "cleanup,cleanup" or "error,warn" })
			world.before = {}
			world.file("/w/a", "ours")
			helpers.assert_eq((remove()), true)
		end, { held = true })
	end)
end)


helpers.describe("FileSystem.remove_if_unchanged pending owner", function()
	helpers.it("settles silently when both receipts finally answer", function()
		World.with(function(world, fs)
			world.directory(World.LOCK_DIRECTORY)
			world.file("/w/a", "ours")
			-- A stream that survives its refused close, unlike the host's own.
			local settled = false
			world.before.open = function(path)
				if world.readable(path) ~= "LOCK" then return end
				return world.reply({ close = function() return settled, not settled and "close refused" or nil end })
			end
			world.before.lock = refuse(true)
			world.before.unlock = function() return world.reply(settled, not settled and "unlock refused" or nil) end
			local removed, detail, _, cleanup = fs.remove_if_unchanged("/w/a", OURS)
			helpers.assert_eq({ removed, detail, world.levels() }, { false, NOT_RELEASED, "error" })
			settled = true
			returns(pack(cleanup()), true, nil, true)
			helpers.assert_eq(world.levels(), "error")
		end)
	end)

	helpers.it("answers only the pending request, and refuses it once the file came back", function()
		World.with(function(world, fs)
			world.directory(World.LOCK_DIRECTORY)
			world.file("/w/a", "ours")
			world.file("/w/b", "ours")
			hold_lock(world)
			local _, _, receipt, cleanup = fs.remove_if_unchanged("/w/a", OURS)
			returns(pack(fs.remove_if_unchanged("/w/b", OURS)), false, "conditional removal owner changed")
			returns(pack(fs.remove_if_unchanged("/w/a", { status = "ok", content = "other" })), false,
				"conditional removal owner changed")
			world.file("/w/a", "foreign")
			local again = pack(fs.remove_if_unchanged("/w/a", OURS))
			helpers.assert_eq({ again.n, again[1], again[2] }, { 4, false, "conditional removal source was recreated" })
			helpers.assert_eq({ rawequal(again[3], receipt), rawequal(again[4], cleanup) }, { true, true })
			helpers.assert_eq(world.bytes("/w/a"), "foreign")
			-- The cleanup alone does not depend on the file.
			world.before.unlock = refuse(true)
			returns(pack(cleanup()), true, "attempt to use a closed file", true)
		end, { held = true })
	end)

	helpers.it("removes on the next request what a refused unlink left", function()
		each_owner(function(world, remove)
			hold_lock(world)
			world.before.remove = refuse(nil, "denied")
			local removed, detail, receipt, cleanup = remove()
			helpers.assert_eq({ removed, detail, receipt.removed }, { false, "denied", false })
			returns(pack(cleanup()), false, STILL_HELD, false)
			world.take_trace()
			world.before = { unlock = function()
				world.before.unlock = nil
				return world.reply(true)
			end }
			local second = pack(remove())
			helpers.assert_eq({ second[1], second[2], rawequal(second[3], receipt) }, { true, nil, false })
			helpers.assert_eq({ world.take_trace(), world.bytes("/w/a") }, { REMOVED })
		end, { held = true })
	end)
end)


helpers.describe("FileSystem.remove_if_unchanged_admitted", function()
	local function yes() return true end

	helpers.it("needs a plain classified source and an admission", function()
		World.with(function(world, fs)
			world.file("/w/a", "ours")
			local both, exact = "classified source and removal admission required", "exact regular source required"
			for _, case in ipairs({
				{ "ours", yes, both }, { nil, yes, both }, { OURS, nil, both }, { OURS, true, both },
				{ setmetatable({ status = "ok", content = "ours" }, {}), yes, both },
				{ { status = "ok" }, yes, exact }, { { status = "absent", content = "ours" }, yes, exact }, { {}, yes, exact },
			}) do
				returns(pack(fs.remove_if_unchanged_admitted("/w/a", case[1], nil, case[2])), false, case[3])
			end
			helpers.assert_eq(world.take_trace(), "")
		end)
	end)

	helpers.it("removes through the same owner, diagnostics and admission", function()
		World.with(function(world, fs)
			world.file("/w/a", "ours")
			local categories = {}
			local function on_error(category) categories[#categories + 1] = category end
			local removed, detail = fs.remove_if_unchanged_admitted("/w/a", OURS, on_error, function() return false end)
			helpers.assert_eq({ removed, detail, categories }, { false, "removal admission refused", { "removal" } })
			local receipt
			removed, detail, receipt = fs.remove_if_unchanged_admitted("/w/a", OURS, on_error, yes)
			helpers.assert_eq({ removed, detail, receipt.expected, world.bytes("/w/a") }, { true, nil, OURS })
		end)
	end)
end)

return true
