--- _shared/tests/lua/settings_migration/legacy_folder_moves_mutation_contract.lua

--- ==============================================================================
--- MODULE: Legacy Folder Moves Failure Contract
--- DESCRIPTION:
--- Runs the folder moves of the legacy migration over an in-memory file tree
--- whose native effects can refuse, and compares the whole report, the exact
--- effects asked for and the tree that is left. The old data is either at its
--- new place, in its backup or still where it was, and the report says which.
--- ==============================================================================

local helpers

local Migration = require("settings.engine.migration.legacy_folder_migration_core")
local MemoryTree = require("tests.lua.settings.legacy_folder_migration_contract")

--- Ports over a tree, with the effects asked for in order. As on a real
--- file system, a rename needs the parent of its destination and comparing
--- two entries needs both.
local function fixture(tree)
	local ports, snapshot = MemoryTree.memory_ports(tree)
	local effects = {}
	local native = {}
	for name, port in pairs(ports) do native[name] = port end
	function ports.rename(from, to)
		effects[#effects + 1] = "rename " .. from .. " " .. to
		local parent = to:match("^(.*)/[^/]+$")
		if parent and parent ~= "" and not native.exists(parent) then return nil, "No such file or directory" end
		return native.rename(from, to)
	end
	function ports.make_dir(path)
		effects[#effects + 1] = "make_dir " .. path
		return native.make_dir(path)
	end
	function ports.remove_empty_dir(path)
		effects[#effects + 1] = "remove_empty_dir " .. path
		return native.remove_empty_dir(path)
	end
	function ports.same_object(a, b)
		assert(native.exists(a) and native.exists(b), "only two existing entries can be compared")
		return native.same_object(a, b)
	end
	return { ports = ports, effects = effects, snapshot = snapshot, native = native }
end

--- A complete report from the rows that are not empty.
local function report_of(rows)
	return { moved = rows.moved or {}, backed_up = rows.backed_up or {}, kept = rows.kept or {},
		removed = rows.removed or {}, aliased = rows.aliased or {} }
end

local MOVE = { from = "/h/old", to = "/h/new", backup = "/h/bak/old" }
local MERGE = { from_dir = "/h/old", to_dir = "/h/new", backup_dir = "/h/new/bak/old" }

--- The message a call raises, or nil.
local function error_of(fn, ...)
	local ok, err = pcall(fn, ...)
	-- Without the source position the assertion may carry in front.
	return not ok and (tostring(err):gsub("^[^\n]-%.lua:%d+: ", "")) or nil
end





-- ============================
-- ============================
-- ======= 1/ One entry =======
-- ============================
-- ============================

--- Registers the cases of "one entry" (part 1 of 2).
local function cases_one_entry_1()
	helpers.it("creates the parent, then renames once", function()
		local f = fixture({ "/h/old/", "/h/old/a" })
		local report = Migration.apply({ { from = "/h/old", to = "/h/root/config", backup = "/h/root/bak/old" } },
			f.ports)
		helpers.assert_eq(report, report_of({ moved = { { from = "/h/old", to = "/h/root/config" } } }))
		helpers.assert_eq(f.effects, { "make_dir /h/root", "rename /h/old /h/root/config" })
		helpers.assert_eq(f.snapshot(), { "/h/root/", "/h/root/config/", "/h/root/config/a" })
	end)

	helpers.it("asks for no parent at the root of the file system or for a bare name", function()
		for _, to in ipairs({ "/new", "new" }) do
			local f = fixture({ "/h/old/a" })
			f.ports.make_dir = function(path) error("nothing to create, asked for " .. path) end
			local report = Migration.apply({ { from = "/h/old", to = to, backup = "/h/bak/old" } }, f.ports)
			helpers.assert_eq(report, report_of({ moved = { { from = "/h/old", to = to } } }), to)
			helpers.assert_eq(f.effects, { "rename /h/old " .. to })
		end
	end)

	helpers.it("touches nothing when the old entry is absent", function()
		local f = fixture({ "/h/new/" })
		helpers.assert_eq(Migration.apply({ MOVE }, f.ports), report_of({}))
		helpers.assert_eq(f.effects, {})
		helpers.assert_eq(f.snapshot(), { "/h/new/" })
	end)

	helpers.it("keeps the old entry when the destination folder cannot be created", function()
		local f = fixture({ "/h/old/a" })
		f.ports.make_dir = function() return false end
		local report = Migration.apply({ { from = "/h/old", to = "/h/r/new", backup = "/h/bak/old" } }, f.ports)
		helpers.assert_eq(report,
			report_of({ kept = { { from = "/h/old", to = "/h/r/new", reason = "parent_unavailable" } } }))
		helpers.assert_eq(f.effects, {}, "no rename is tried")
		helpers.assert_eq(f.snapshot(), { "/h/old/a" })
	end)

	helpers.it("keeps the old entry when the rename is refused, with the system's reason", function()
		local f = fixture({ "/h/old/a" })
		f.ports.rename = function() return nil, "Device or resource busy" end
		helpers.assert_eq(Migration.apply({ MOVE }, f.ports), report_of({ kept = {
			{ from = "/h/old", to = "/h/new", reason = "rename_failed", detail = "Device or resource busy" } } }))
		helpers.assert_eq(f.snapshot(), { "/h/old/a" })
	end)

	helpers.it("replaces an empty destination and nothing else", function()
		local f = fixture({ "/h/old/a", "/h/new/" })
		helpers.assert_eq(Migration.apply({ MOVE }, f.ports),
			report_of({ moved = { { from = "/h/old", to = "/h/new" } } }))
		helpers.assert_eq(f.effects, { "remove_empty_dir /h/new", "make_dir /h", "rename /h/old /h/new" })

		f = fixture({ "/h/old/a", "/h/new/b" })
		helpers.assert_eq(Migration.apply({ MOVE }, f.ports),
			report_of({ backed_up = { { from = "/h/old", to = "/h/bak/old", taken = "/h/new" } } }))
		helpers.assert_eq(f.effects, { "make_dir /h/bak", "rename /h/old /h/bak/old" },
			"a folder holding something is never removed")
		helpers.assert_eq(f.snapshot(), { "/h/bak/", "/h/bak/old/a", "/h/new/b" })
	end)
end

--- Registers the cases of "one entry" (part 2 of 2).
local function cases_one_entry_2()
	helpers.it("backs up when the destination is a file, or an empty folder that will not go", function()
		local backed_up = report_of({ backed_up = { { from = "/h/old", to = "/h/bak/old", taken = "/h/new" } } })
		local f = fixture({ "/h/old/a", "/h/new" })
		helpers.assert_eq(Migration.apply({ MOVE }, f.ports), backed_up)
		helpers.assert_eq(f.snapshot(), { "/h/bak/", "/h/bak/old/a", "/h/new" })

		f = fixture({ "/h/old/a", "/h/new/" })
		f.ports.remove_empty_dir = function() return false end
		helpers.assert_eq(Migration.apply({ MOVE }, f.ports), backed_up)
		helpers.assert_eq(f.snapshot(), { "/h/bak/", "/h/bak/old/a", "/h/new/" })
	end)

	helpers.it("backs up when the destination arrives between the check and the rename", function()
		local f = fixture({ "/h/old/a" })
		local rename = f.ports.rename
		f.ports.rename = function(from, to)
			if to == "/h/new" then f.native.make_dir("/h/new/newer") end
			return rename(from, to)
		end
		helpers.assert_eq(Migration.apply({ MOVE }, f.ports),
			report_of({ backed_up = { { from = "/h/old", to = "/h/bak/old", taken = "/h/new" } } }))
		helpers.assert_eq(f.snapshot(), { "/h/bak/", "/h/bak/old/a", "/h/new/", "/h/new/newer/" })
	end)

	helpers.it("reports the folder it could not create even if the name appears meanwhile", function()
		local f = fixture({ "/h/old/a" })
		f.ports.make_dir = function() f.native.make_dir("/h/new"); return false end
		helpers.assert_eq(Migration.apply({ MOVE }, f.ports),
			report_of({ kept = { { from = "/h/old", to = "/h/new", reason = "parent_unavailable" } } }))
		f = fixture({ "/h/old/a", "/h/new/b" })
		f.ports.make_dir = function() f.native.make_dir("/h/bak/old"); return false end
		helpers.assert_eq(Migration.apply({ MOVE }, f.ports),
			report_of({ kept = { { from = "/h/old", to = "/h/bak/old", reason = "parent_unavailable" } } }))
	end)

	helpers.it("leaves one entry reached by two names alone", function()
		local f = fixture({ "/h/old/a", "/h/new/a" })
		local compared = {}
		f.ports.same_object = function(a, b) compared[#compared + 1] = a .. " " .. b; return true end
		helpers.assert_eq(Migration.apply({ MOVE }, f.ports),
			report_of({ aliased = { { from = "/h/old", to = "/h/new" } } }))
		helpers.assert_eq(f.effects, {})
		helpers.assert_eq(compared, { "/h/old /h/new" })
	end)
end





-- ==================================
-- ==================================
-- ======= 2/ The backup slot =======
-- ==================================
-- ==================================

--- Registers the cases of "the backup slot".
local function cases_the_backup_slot()
	helpers.it("never replaces a taken slot", function()
		local tree = { "/h/bak/old/first", "/h/new/b", "/h/old/a" }
		local f = fixture(tree)
		helpers.assert_eq(Migration.apply({ MOVE }, f.ports),
			report_of({ kept = { { from = "/h/old", to = "/h/bak/old", reason = "backup_exists" } } }))
		helpers.assert_eq(f.effects, {})
		helpers.assert_eq(f.snapshot(), tree)
	end)

	helpers.it("keeps the old entry when the slot is taken during the rename", function()
		local f = fixture({ "/h/new/b", "/h/old/a" })
		local rename = f.ports.rename
		f.ports.rename = function(from, to) f.native.make_dir(to); return rename(from, to) end
		helpers.assert_eq(Migration.apply({ MOVE }, f.ports),
			report_of({ kept = { { from = "/h/old", to = "/h/bak/old", reason = "backup_exists" } } }))
		helpers.assert_eq(f.snapshot(), { "/h/bak/", "/h/bak/old/", "/h/new/b", "/h/old/a" })
	end)

	helpers.it("keeps the old entry when the rename into the free slot is refused", function()
		local f = fixture({ "/h/new/b", "/h/old/a" })
		f.ports.rename = function() return nil, "Read-only file system" end
		local report = Migration.apply({ MOVE }, f.ports)
		helpers.assert_eq(report, report_of({ kept = {
			{ from = "/h/old", to = "/h/bak/old", reason = "rename_failed", detail = "Read-only file system" } } }))
		helpers.assert_eq(Migration.failures(report), report.kept, "and the boot stops on it")
	end)

	helpers.it("keeps the old entry when the backup folder cannot be created", function()
		local f = fixture({ "/h/new/b", "/h/old/a" })
		f.ports.make_dir = function() return false end
		helpers.assert_eq(Migration.apply({ MOVE }, f.ports),
			report_of({ kept = { { from = "/h/old", to = "/h/bak/old", reason = "parent_unavailable" } } }))
		helpers.assert_eq(f.effects, {})
		helpers.assert_eq(f.snapshot(), { "/h/new/b", "/h/old/a" })
	end)
end





-- =================================
-- =================================
-- ======= 3/ A folder merge =======
-- =================================
-- =================================

--- Registers the cases of "a folder merge" (part 1 of 2).
local function cases_a_folder_merge_1()
	helpers.it("moves in name order, backs up the clash and removes the emptied folder", function()
		local f = fixture({ "/h/old/", "/h/old/b", "/h/old/a", "/h/old/c", "/h/new/b" })
		local list = f.ports.list
		f.ports.list = function(dir)
			local names = list(dir)
			if names and #names == 3 then return { "c", "a", "b" } end
			return names
		end
		helpers.assert_eq(Migration.apply({ MERGE }, f.ports), report_of({
			moved = { { from = "/h/old/a", to = "/h/new/a" }, { from = "/h/old/c", to = "/h/new/c" } },
			backed_up = { { from = "/h/old/b", to = "/h/new/bak/old/b", taken = "/h/new/b" } },
			removed = { "/h/old" },
		}))
		helpers.assert_eq(f.effects, { "make_dir /h/new", "rename /h/old/a /h/new/a",
			"make_dir /h/new/bak/old", "rename /h/old/b /h/new/bak/old/b",
			"make_dir /h/new", "rename /h/old/c /h/new/c", "remove_empty_dir /h/old" })
		helpers.assert_eq(f.snapshot(),
			{ "/h/new/a", "/h/new/b", "/h/new/bak/", "/h/new/bak/old/", "/h/new/bak/old/b", "/h/new/c" })
	end)

	helpers.it("accepts target folders written with trailing separators", function()
		local f = fixture({ "/h/old/", "/h/old/a", "/h/old/b", "/h/new/b" })
		local report = Migration.apply({ { from_dir = "/h/old", to_dir = "/h/new//", backup_dir = "/h/bak/" } },
			f.ports)
		helpers.assert_eq(report, report_of({ moved = { { from = "/h/old/a", to = "/h/new/a" } },
			backed_up = { { from = "/h/old/b", to = "/h/bak/b", taken = "/h/new/b" } }, removed = { "/h/old" } }))
	end)

	helpers.it("keeps another owner's entries and their folder, silently", function()
		local f = fixture({ "/h/old/", "/h/old/clones/x", "/h/old/data", "/h/old/other" })
		local step = { from_dir = "/h/old", to_dir = "/h/new", backup_dir = "/h/new/bak", left = { "other", "clones" } }
		helpers.assert_eq(Migration.apply({ step }, f.ports),
			report_of({ moved = { { from = "/h/old/data", to = "/h/new/data" } } }))
		helpers.assert_eq(f.effects, { "make_dir /h/new", "rename /h/old/data /h/new/data" })
		helpers.assert_eq(f.snapshot(), { "/h/new/", "/h/new/data", "/h/old/", "/h/old/clones/x", "/h/old/other" })
	end)

	helpers.it("moves only the named entries and leaves the caller's list as it was", function()
		local f = fixture({ "/h/old/", "/h/old/a", "/h/old/b", "/h/old/z" })
		local entries = { "z", "a", "absent" }
		local step = { from_dir = "/h/old", to_dir = "/h/new", backup_dir = "/h/new/bak", entries = entries }
		helpers.assert_eq(Migration.apply({ step }, f.ports), report_of({
			moved = { { from = "/h/old/a", to = "/h/new/a" }, { from = "/h/old/z", to = "/h/new/z" } } }))
		helpers.assert_eq(entries, { "z", "a", "absent" }, "the generated table is never reordered")
		helpers.assert_eq(f.ports.list("/h/old"), { "b" })
	end)

	helpers.it("does nothing for an absent folder", function()
		local f = fixture({ "/h/new/a" })
		f.ports.list = function(dir) error("an absent folder is never listed: " .. dir) end
		helpers.assert_eq(Migration.apply({ MERGE }, f.ports), report_of({}))
		helpers.assert_eq(f.effects, {})
	end)

	helpers.it("asks nothing more of a folder that left with its entries", function()
		local f = fixture({ "/h/old/a" })
		helpers.assert_eq(Migration.apply({ MERGE }, f.ports),
			report_of({ moved = { { from = "/h/old/a", to = "/h/new/a" } } }))
		helpers.assert_eq(f.effects, { "make_dir /h/new", "rename /h/old/a /h/new/a" })
	end)
end

--- Registers the cases of "a folder merge" (part 2 of 2).
local function cases_a_folder_merge_2()
	helpers.it("moves nothing out of a folder it cannot list", function()
		local tree = { "/h/new/b", "/h/old/", "/h/old/a" }
		local f = fixture(tree)
		f.ports.list = function() return nil, "Permission denied" end
		helpers.assert_eq(Migration.apply({ MERGE }, f.ports), report_of({ kept = {
			{ from = "/h/old", to = "/h/new", reason = "list_failed", detail = "Permission denied" } } }))
		helpers.assert_eq(f.effects, {})
		helpers.assert_eq(f.snapshot(), tree)
	end)

	helpers.it("never removes a folder it cannot list again after the moves", function()
		local f = fixture({ "/h/old/", "/h/old/a" })
		local list, asked = f.ports.list, 0
		f.ports.list = function(dir)
			asked = asked + 1
			if asked == 2 then return nil, "Input/output error" end
			return list(dir)
		end
		helpers.assert_eq(Migration.apply({ MERGE }, f.ports), report_of({
			moved = { { from = "/h/old/a", to = "/h/new/a" } },
			kept = { { from = "/h/old", to = "/h/new", reason = "list_failed", detail = "Input/output error" } } }))
		helpers.assert_eq(f.effects, { "make_dir /h/new", "rename /h/old/a /h/new/a" })
	end)

	helpers.it("reports an emptied folder that will not go, without stopping the boot", function()
		local f = fixture({ "/h/old/" })
		f.ports.remove_empty_dir = function() return false end
		local report = Migration.apply({ MERGE }, f.ports)
		helpers.assert_eq(report,
			report_of({ kept = { { from = "/h/old", to = "/h/old", reason = "remove_failed" } } }))
		helpers.assert_eq(Migration.failures(report), {})
	end)

	helpers.it("leaves a folder that is the new one under another name", function()
		local f = fixture({ "/h/old/a", "/h/new/a" })
		f.ports.same_object = function(a, b) return a == "/h/old" and b == "/h/new" end
		helpers.assert_eq(Migration.apply({ MERGE }, f.ports),
			report_of({ aliased = { { from = "/h/old", to = "/h/new" } } }))
		helpers.assert_eq(f.effects, {})
	end)

	helpers.it("runs every step of a plan, each on what the previous one left", function()
		local f = fixture({ "/h/one/a", "/h/two/a", "/h/three" })
		local report = Migration.apply({
			{ from_dir = "/h/one", to_dir = "/h/new", backup_dir = "/h/bak/one" },
			{ from_dir = "/h/two", to_dir = "/h/new", backup_dir = "/h/bak/two" },
			{ from = "/h/three", to = "/h/new/three", backup = "/h/bak/three" },
		}, f.ports)
		helpers.assert_eq(report, report_of({
			moved = { { from = "/h/one/a", to = "/h/new/a" }, { from = "/h/three", to = "/h/new/three" } },
			backed_up = { { from = "/h/two/a", to = "/h/bak/two/a", taken = "/h/new/a" } } }))
	end)
end





-- ================================
-- ================================
-- ======= 4/ Refused plans =======
-- ================================
-- ================================

--- Registers the cases of "refused plans".
local function cases_refused_plans()
	helpers.it("names what the plan or its ports lack", function()
		local f = fixture({ "/h/old/a" })
		helpers.assert_eq(error_of(Migration.apply, nil, f.ports), "legacy folder migration needs a plan")
		helpers.assert_eq(error_of(Migration.apply, {}, nil), "legacy folder migration needs its ports")
		for _, name in ipairs({ "exists", "list", "rename", "make_dir", "remove_empty_dir", "same_object" }) do
			local ports = {}
			for key, port in pairs(f.ports) do ports[key] = port end
			ports[name] = nil
			helpers.assert_eq(error_of(Migration.apply, {}, ports),
				"legacy folder migration port missing: " .. name)
		end
	end)

	helpers.it("names the step without its destination or its backup, before moving it", function()
		local first = { from = "/h/none", to = "/h/x", backup = "/h/y" }
		local cases = {
			{ { from = "/h/old", backup = "/h/bak" }, "legacy folder migration step 2 needs to and backup" },
			{ { from = "/h/old", to = "/h/new" }, "legacy folder migration step 2 needs to and backup" },
			{ { to_dir = "/h/new", backup_dir = "/h/bak" }, "legacy folder migration step 2 needs from_dir, to_dir and backup_dir" },
			{ { from_dir = "/h/old", backup_dir = "/h/bak" }, "legacy folder migration step 2 needs from_dir, to_dir and backup_dir" },
			{ { from_dir = "/h/old", to_dir = "/h/new" }, "legacy folder migration step 2 needs from_dir, to_dir and backup_dir" },
		}
		for index, case in ipairs(cases) do
			local f = fixture({ "/h/old/a" })
			helpers.assert_eq(error_of(Migration.apply, { first, case[1] }, f.ports), case[2], "case " .. index)
			helpers.assert_eq(f.effects, {}, "case " .. index)
		end
	end)
end




--- Registers the contract on a driver's test helpers.
--- @param test_helpers table The driver's helpers module.
return function(test_helpers)
	helpers = test_helpers
	helpers.describe("legacy folder moves: one entry", function()
		cases_one_entry_1()
		cases_one_entry_2()
	end)
	helpers.describe("legacy folder moves: the backup slot", function()
		cases_the_backup_slot()
	end)
	helpers.describe("legacy folder moves: a folder merge", function()
		cases_a_folder_merge_1()
		cases_a_folder_merge_2()
	end)
	helpers.describe("legacy folder moves: refused plans", function()
		cases_refused_plans()
	end)
end
