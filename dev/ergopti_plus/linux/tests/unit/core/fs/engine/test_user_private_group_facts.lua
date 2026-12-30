--- tests/unit/core/fs/engine/test_user_private_group_facts.lua

--- ==============================================================================
--- MODULE: User Private Group Facts
--- DESCRIPTION:
--- The managed Ollama installer trusts a group-writable folder only when the
--- group is the user's own. These cases drive the reading of the system account
--- databases with C structures of the test's choosing, and every malformed fact:
--- anything the driver cannot establish must count as a shared group.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local ffi = require("ffi")
local Group = helpers.fresh_module("core.fs.engine.user_private_group")
-- Reading the real databases once declares the C structures the cases build.
Group.is_current_user_private(require("luv").getgid())

--- Builds a passwd record; the anchors keep its C strings alive.
--- @param anchors table
--- @param entry table { name = string|nil, uid = number, gid = number }
--- @return ffi.cdata* record
local function passwd(anchors, entry)
	local record = ffi.new("struct ergopti_upg_passwd")
	if entry.name then
		local name = ffi.new("char[?]", #entry.name + 1, entry.name)
		anchors[#anchors + 1], record.pw_name = name, name
	end
	record.pw_uid, record.pw_gid = entry.uid, entry.gid
	anchors[#anchors + 1] = record
	return record
end

--- Asks the driver about a group over account databases given as plain tables.
--- @param facts table { user, group = { name, gid, members|nil }, accounts, ffi = overrides }
--- @param gid number|nil Group asked about, the user's by default.
--- @return boolean answer
--- @return table calls Names of the database calls, in order.
local function ask(facts, gid)
	local anchors, calls, cursor = {}, {}, 0
	local null_passwd = ffi.cast("struct ergopti_upg_passwd *", nil)
	local double = { typeof = ffi.typeof, cdef = ffi.cdef, string = ffi.string }
	double.C = {
		getuid = function() return 1000 end,
		ergopti_upg_getpwuid = function(uid)
			helpers.assert_eq(tonumber(uid), 1000)
			return facts.user and passwd(anchors, facts.user) or null_passwd
		end,
		getgrgid = function(asked)
			calls[#calls + 1] = "getgrgid " .. tonumber(asked)
			if not facts.group then return ffi.cast("struct ergopti_upg_group *", nil) end
			local record = ffi.new("struct ergopti_upg_group")
			anchors[#anchors + 1] = record
			if facts.group.name then
				local name = ffi.new("char[?]", #facts.group.name + 1, facts.group.name)
				anchors[#anchors + 1], record.gr_name = name, name
			end
			record.gr_gid = facts.group.gid
			if facts.group.members then
				local list = ffi.new("char *[?]", #facts.group.members + 1)
				for index, member in ipairs(facts.group.members) do
					local text = ffi.new("char[?]", #member + 1, member)
					anchors[#anchors + 1], list[index - 1] = text, text
				end
				anchors[#anchors + 1], record.gr_mem = list, list
			end
			return record
		end,
		setpwent = function() calls[#calls + 1] = "setpwent"; cursor = 0 end,
		getpwent = function()
			cursor = cursor + 1
			local entry = facts.accounts[cursor]
			return entry and passwd(anchors, entry) or null_passwd
		end,
		endpwent = function() calls[#calls + 1] = "endpwent" end,
	}
	for name, value in pairs(facts.ffi or {}) do double[name] = value end
	local previous = package.loaded.ffi
	package.loaded.ffi = double
	local ok, answer = pcall(Group.is_current_user_private, gid or 1000)
	package.loaded.ffi = previous
	if not ok then error(answer, 0) end
	return answer, calls
end

local ALICE = { name = "alice", uid = 1000, gid = 1000 }
local ROOT = { name = "root", uid = 0, gid = 0 }

--- A private group of alice, with some facts replaced.
--- @param changes table|nil
--- @return table facts
local function facts_with(changes)
	local facts = { user = ALICE, group = { name = "alice", gid = 1000, members = {} }, accounts = { ROOT, ALICE } }
	for key, value in pairs(changes or {}) do facts[key] = value or nil end
	return facts
end

helpers.describe("user private group: the account databases", function()
	helpers.it("admits the user's own group and closes the walk it opened", function()
		local answer, calls = ask(facts_with())
		helpers.assert_eq(answer, true)
		helpers.assert_eq(calls, { "getgrgid 1000", "setpwent", "endpwent" })
	end)

	helpers.it("reads every member and every account before it admits", function()
		for name, case in pairs({
			["no member list at all"] = { { group = { name = "alice", gid = 1000 } }, true },
			["the user listed alone"] = { { group = { name = "alice", gid = 1000, members = { "alice" } } }, true },
			["a second member"] = { { group = { name = "alice", gid = 1000, members = { "alice", "bob" } } }, false },
			["a third member"] = { { group = { name = "alice", gid = 1000, members = { "alice", "alice", "bob" } } }, false },
			["a first account sharing the gid"] = { { accounts = { { name = "bob", uid = 1001, gid = 1000 }, ALICE } }, false },
			["a last account sharing the gid"] = { { accounts = { ROOT, ALICE, { name = "bob", uid = 1001, gid = 1000 } } }, false },
			["a nameless account sharing the gid"] = { { accounts = { ALICE, { uid = 1000, gid = 1000 } } }, false },
			["the user's name under another uid"] = { { accounts = { ALICE, { name = "alice", uid = 1001, gid = 1000 } } }, false },
			["another name under the user's uid"] = { { accounts = { ALICE, { name = "alias", uid = 1000, gid = 1000 } } }, false },
			["the group of another name"] = { { group = { name = "staff", gid = 1000, members = {} } }, false },
		}) do
			helpers.assert_eq((ask(facts_with(case[1]))), case[2], name)
		end
	end)

	helpers.it("counts a group as shared when a record is missing or nameless", function()
		for name, changes in pairs({
			["no user record"] = { user = false },
			["a user without a name"] = { user = { uid = 1000, gid = 1000 } },
			["no group record"] = { group = false },
			["a group without a name"] = { group = { gid = 1000, members = {} } },
		}) do
			helpers.assert_eq((ask(facts_with(changes))), false, name)
		end
	end)

	helpers.it("declares the C structures only when the process lacks them", function()
		local declared = 0
		local function count() declared = declared + 1 end
		helpers.assert_eq((ask(facts_with({ ffi = { cdef = count } }))), true)
		helpers.assert_eq(declared, 0, "a second declaration of a structure raises")
		helpers.assert_eq((ask(facts_with({ ffi = { cdef = count, typeof = function() error("undeclared") end } }))), true)
		helpers.assert_eq(declared, 1)
		local refuse = function() error("refused") end
		helpers.assert_eq((ask(facts_with({ ffi = { cdef = refuse, typeof = refuse } }))), false)
	end)

	helpers.it("asks the databases only for a group id the system can hold", function()
		local root = { user = { name = "root", uid = 0, gid = 0 }, group = { name = "root", gid = 0, members = {} }, accounts = { ROOT } }
		helpers.assert_eq((ask(root, 0)), true, "root's own group is id 0")
		local one = { user = { name = "bin", uid = 1, gid = 1 }, group = { name = "bin", gid = 1 }, accounts = {} }
		helpers.assert_eq((ask(one, 1)), true)
		for _, gid in ipairs({ -1, 1000.5, "1000", false }) do
			local answer, calls = false, {}
			if gid then answer, calls = ask(facts_with(), gid) else answer = Group.is_current_user_private(nil) end
			helpers.assert_eq(answer, false)
			helpers.assert_eq(calls, {})
		end
	end)

	helpers.it("counts a group as shared on a runtime without the C interface", function()
		local loaded, preload = package.loaded.ffi, package.preload.ffi
		package.loaded.ffi, package.preload.ffi = nil, function() error("no ffi") end
		local ok, answer = pcall(Group.is_current_user_private, 1000)
		package.loaded.ffi, package.preload.ffi = loaded, preload
		helpers.assert_eq({ ok, answer }, { true, false })
	end)
end)

helpers.describe("user private group: malformed facts", function()
	helpers.it("refuses each fact of the wrong type", function()
		local group, accounts = { name = "alice", gid = 1000, members = {} }, { ALICE }
		helpers.assert_eq(Group.is_private(ALICE, group, accounts), true, "the reference case is private")
		local empty = { name = "", uid = 1000, gid = 1000 }
		for name, case in pairs({
			["user"] = { "alice", group, accounts },
			["group"] = { ALICE, "alice", accounts },
			["accounts"] = { ALICE, group, "alice" },
			["user name"] = { { uid = 1000, gid = 1000 }, { gid = 1000, members = {} }, {} },
			["empty name"] = { empty, { name = "", gid = 1000, members = {} }, { empty } },
			["user gid"] = { { name = "alice", uid = 1000 }, group, accounts },
			["group gid"] = { { name = "alice", uid = 1000, gid = "1000" }, { name = "alice", gid = "1000", members = {} }, {} },
			["group gid alone"] = { ALICE, { name = "alice", members = {} }, {} },
			["members"] = { ALICE, { name = "alice", gid = 1000, members = "alice" }, accounts },
			["one account"] = { ALICE, group, { ALICE, "bob" } },
		}) do
			helpers.assert_eq(Group.is_private(case[1], case[2], case[3]), false, name)
		end
	end)
end)
