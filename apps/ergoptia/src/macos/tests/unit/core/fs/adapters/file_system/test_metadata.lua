--- tests/unit/core/fs/adapters/file_system/test_metadata.lua

--- ==============================================================================
--- MODULE: FileSystem Metadata Preservation
--- DESCRIPTION:
--- An atomic replacement creates a new inode. The user's permissions, owner,
--- ACLs and extended attributes must be on it before it takes the old name, or
--- the old file stays. Every field is altered at each capture, and every native
--- answer the proof relies on is refused in turn.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

local returns = World.assert_returns
local pack = table.pack
local refuse, raise = World.refuse, World.raise

local STAGE, PAYLOAD = "/w/a.STAGE1", "/w/a.STAGE1/payload"
local RESERVED = "open a+ LOCK\nlock LOCK\nmkdir " .. STAGE .. "\n"
local COPIED = RESERVED .. "cp /w/a " .. PAYLOAD .. "\n"
local WRITTEN = COPIED .. "open w " .. PAYLOAD .. "\nwrite 3 " .. PAYLOAD .. "\n"
local CLEANED = "remove " .. PAYLOAD .. "\nrmdir " .. STAGE .. "\nunlock LOCK"
local UNSEEDED = RESERVED .. "rmdir " .. STAGE .. "\nunlock LOCK"

local function replace(arrange, check)
	World.with(function(world, fs)
		world.directory(World.LOCK_DIRECTORY)
		local node = world.file("/w/a", "old", { permissions = "rw-------", uid = 502, gid = 80,
			acl = " 0: user:me allow read\n 1: group:x deny write\n",
			xattrs = { ["b.second"] = "2", ["a.first"] = "1", ["c.empty"] = true } })
		arrange(world, node)
		check(world, pack(fs.write("/w/a", "new")))
	end)
end

local function assert_refused(arrange, detail, trace)
	replace(arrange, function(world, result)
		returns(result, false, detail)
		helpers.assert_eq(world.take_trace(), trace)
		helpers.assert_eq({ world.bytes("/w/a"), world.names("/w") }, { "old", "a,cwd,home" })
		helpers.assert_eq(world.levels(), "error")
		helpers.assert_contains(world.log[1].text, detail)
	end)
end

--- Answers the nth call of one native operation in its place.
local function at_call(operation, nth, answer)
	return function(world)
		local calls = 0
		world.before[operation] = function(...)
			calls = calls + 1
			if calls == nth then return answer(...) end
		end
	end
end


helpers.describe("FileSystem.write metadata", function()
	helpers.it("publishes a new inode with every field of the old one", function()
		replace(function() end, function(world, result)
			returns(result, true, nil)
			local node = world.nodes["/w/a"]
			helpers.assert_eq({ node.content, node.permissions, node.uid, node.gid, node.acl }, { "new", "rw-------", 502, 80,
				" 0: user:me allow read\n 1: group:x deny write\n" })
			helpers.assert_eq(node.xattrs, { ["b.second"] = "2", ["a.first"] = "1", ["c.empty"] = true })
		end)
	end)

	helpers.it("lists the source around its copy in one command, and the copy in another", function()
		replace(function() end, function(world)
			local commands = {}
			for index, command in ipairs(world.commands) do commands[index] = world.readable(command) end
			helpers.assert_eq(commands, {
				"LC_ALL=C /bin/ls -led '/w/a' && printf '\\000' && /bin/cp -p '/w/a' '" .. PAYLOAD
					.. "' && LC_ALL=C /bin/ls -led '/w/a'",
				"LC_ALL=C /bin/ls -led '" .. PAYLOAD .. "'",
			})
			local Stats = require("diagnostics.adapters.metadata_command_stats")
			helpers.assert_eq((Stats.snapshot()), 2)
		end)
	end)

	helpers.it("charges each command from before it starts", function()
		replace(function(world)
			local now = 0
			world.hs.timer = { absoluteTime = function() return now end }
			world.before.execute = function() now = now + 3000000 end
		end, function()
			local count, milliseconds = require("diagnostics.adapters.metadata_command_stats").snapshot()
			helpers.assert_eq({ count, milliseconds }, { 2, 6.0 })
		end)
	end)

	helpers.it("quotes a path the shell would split", function()
		World.with(function(world, fs)
			world.file("/w/it's && here", "old")
			returns(pack(fs.write("/w/it's && here", "new")), true, nil)
			helpers.assert_eq(world.bytes("/w/it's && here"), "new")
		end)
	end)

	helpers.it("reads the attributes in name order, on the source twice and on the stage once", function()
		local read = {}
		replace(function(world)
			world.before.xattr_get = function(path, name) read[#read + 1] = world.readable(path) .. " " .. name end
		end, function()
			local expected = {}
			for _, path in ipairs({ "/w/a", "/w/a", PAYLOAD }) do
				for _, name in ipairs({ "a.first", "b.second", "c.empty" }) do expected[#expected + 1] = path .. " " .. name end
			end
			helpers.assert_eq(read, expected)
		end)
	end)

	helpers.it("treats a listing of one line as a file without an ACL", function()
		for listing = 1, 3 do
			replace(function(world, node)
				node.acl = ""
				at_call("ls", listing, refuse("-rw------- no newline", 0))(world)
			end, function(_, result) returns(result, true, nil) end)
			assert_refused(at_call("ls", listing, refuse("-rw------- no newline", 0)), listing == 3
				and "file metadata field changed: acl" or "metadata source changed during copy: file metadata field changed: acl",
				(listing == 3 and WRITTEN or COPIED) .. CLEANED)
		end
	end)
end)


helpers.describe("FileSystem.write metadata proof", function()
	local FIELDS = {
		{ "permissions", "rwxrwxrwx", "file metadata field changed: permissions" },
		{ "uid", 0, "file metadata field changed: uid" },
		{ "gid", 0, "file metadata field changed: gid" },
		{ "acl", "", "file metadata field changed: acl" },
		{ "acl", "x0: user:me allow read\n 1: group:x deny write\n", "file metadata field changed: acl" },
		{ "xattrs", { ["b.second"] = "2", ["c.empty"] = true }, "extended attribute changed: a.first" },
		{ "xattrs", { ["a.first"] = "x", ["b.second"] = "2", ["c.empty"] = true }, "extended attribute changed: a.first" },
		{ "xattrs", { ["a.first"] = "1", ["b.second"] = "2", ["c.empty"] = true, extra = "" },
			"unexpected extended attribute appeared: extra" },
	}

	for index, case in ipairs(FIELDS) do
		helpers.it("refuses a stage that differs by case " .. index .. ": " .. case[3], function()
			assert_refused(function(world)
				world.after.cp = function(_, _, staged) world.nodes[staged][case[1]] = case[2] end
			end, case[3], WRITTEN .. CLEANED)
		end)
		helpers.it("refuses a source changed during the copy by case " .. index .. ": " .. case[3], function()
			assert_refused(function(world)
				world.after.cp = function(source) world.nodes[source][case[1]] = case[2] end
			end, "metadata source changed during copy: " .. case[3], COPIED .. CLEANED)
		end)
	end

	helpers.it("refuses a source replaced during the copy, inode or device", function()
		for _, field in ipairs({ "dev", "ino" }) do
			assert_refused(function(world)
				world.after.cp = function(source) world.nodes[source][field] = 1 end
			end, "metadata source changed during copy: file metadata field changed: " .. field, COPIED .. CLEANED)
		end
	end)

	helpers.it("compares only the fields the source had", function()
		for _, field in ipairs({ "permissions", "uid", "gid" }) do
			replace(function(world)
				world.after.attributes = function(path, result) if path == "/w/a" then result[1][field] = nil end end
				world.after.cp = function(_, _, staged) world.nodes[staged][field] = "other" end
			end, function(_, result) returns(result, true, nil) end)
		end
	end)

	helpers.it("ignores the attributes only macOS can set, in both directions", function()
		for _, name in ipairs({ "com.apple.provenance", "com.apple.macl" }) do
			for _, where in ipairs({ "source", "stage", "both" }) do
				replace(function(world, node)
					if where ~= "stage" then node.xattrs[name] = "old" end
					world.after.cp = function(_, _, staged) world.nodes[staged].xattrs[name] = where ~= "source" and "new" or nil end
				end, function(_, result) returns(result, true, nil) end)
			end
		end
	end)
end)


-- The three captures: the source before the copy, the source after it, the stage.
local CAPTURES = { UNSEEDED, COPIED .. CLEANED, WRITTEN .. CLEANED }

local NAMES = { "a.first", "b.second", "c.empty" }


helpers.describe("FileSystem.write metadata probes", function()
	for _, case in ipairs({
		{ "attributes", raise("boom"), "boom" }, { "attributes", refuse(nil, "denied"), "denied" },
		{ "attributes", refuse(nil), "metadata source is not a regular file" },
		{ "attributes", refuse({ mode = "directory" }), "metadata source is not a regular file" },
		{ "xattr_list", raise("boom"), "boom" }, { "xattr_list", refuse(nil), "xattr list failed" },
		{ "xattr_list", refuse("names"), "names" },
		{ "xattr_list", refuse({ "a.first", 5 }), "xattr list returned an invalid name" },
		{ "xattr_list", refuse({ "" }), "xattr list returned an invalid name" },
		{ "xattr_list", refuse({ "a.first", "b.second", "a.first" }), "xattr list returned a duplicate name" },
		{ "xattr_get", raise("boom"), "boom" }, { "xattr_get", refuse(nil), "xattr disappeared while capturing metadata" },
		{ "xattr_get", refuse(5), "xattr returned an invalid value" }, { "xattr_get", refuse(false), "xattr returned an invalid value" },
	}) do
		helpers.it("stops at each capture when " .. case[1] .. " answers " .. case[3], function()
			for capture, trace in ipairs(CAPTURES) do
				local per_capture = case[1] == "xattr_get" and #NAMES or 1
				assert_refused(at_call(case[1], (capture - 1) * per_capture + 1, case[2]), case[3], trace)
			end
		end)
	end

	helpers.it("needs the native metadata ports", function()
		for _, case in ipairs({
			{ function(world) world.hs.fs.attributes = nil end, "hs.fs.attributes is unavailable" },
			{ function(world) world.hs.fs.xattr = nil end, "hs.fs.xattr inspection is unavailable" },
			{ function(world) world.hs.fs.xattr.list = nil end, "hs.fs.xattr inspection is unavailable" },
			{ function(world) world.hs.fs.xattr.get = nil end, "hs.fs.xattr inspection is unavailable" },
			{ function(world) world.hs.execute = nil end, "hs.execute is unavailable for metadata-preserving copy" },
		}) do assert_refused(case[1], case[2], UNSEEDED) end
	end)

	helpers.it("reports a host that lost hs.fs once the stage was reserved", function()
		World.with(function(world, fs)
			world.file("/w/a", "old")
			local proofs = 0
			world.after.symlinkAttributes = function(path)
				if world.readable(path) == STAGE then proofs = proofs + 1 end
				if proofs == 2 then world.hs.fs = nil end
			end
			returns(pack(fs.write_reporting("/w/a", "new", function() world.hs.fs, proofs = world.fs, 3 end)), false,
				"hs.fs.attributes is unavailable")
			helpers.assert_eq({ world.bytes("/w/a"), world.names("/w") }, { "old", "a,cwd,home" })
		end)
	end)

	for _, case in ipairs({
		{ raise("boom"), "boom" },
		{ refuse("", nil, "exit", 1), "%s failed (status=nil, type=exit, rc=1)" },
		{ refuse("", true, "signal", 0), "%s failed (status=true, type=signal, rc=0)" },
		{ refuse("", true, "exit", 2), "%s failed (status=true, type=exit, rc=2)" },
		{ refuse("", 1, "exit", 0), "%s failed (status=1, type=exit, rc=0)" },
		{ refuse(nil, true, "exit", 0), "%s returned non-string output" },
	}) do
		helpers.it("accepts only an exit zero with its output: " .. case[2], function()
			assert_refused(at_call("execute", 1, case[1]), (case[2]:gsub("%%s", "metadata-preserving copy")), UNSEEDED)
			assert_refused(at_call("execute", 2, case[1]), (case[2]:gsub("%%s", "ACL inspection")), WRITTEN .. CLEANED)
		end)
	end

	helpers.it("needs exactly one separator between the two listings", function()
		for _, output in ipairs({ "one\ntwo\n", "one\0two\0three", "\0\0" }) do
			assert_refused(at_call("execute", 1, refuse(output, true, "exit", 0)),
				"metadata-preserving copy returned malformed ACL listings", UNSEEDED)
		end
	end)

	helpers.it("removes the partial copy of a failed command", function()
		assert_refused(function(world)
			world.after.cp = refuse("", 1)
		end, "metadata-preserving copy failed (status=nil, type=exit, rc=1)", COPIED .. CLEANED)
	end)
end)


helpers.describe("FileSystem.write metadata stage claim", function()
	helpers.it("claims no copy it cannot identify", function()
		replace(function(world)
			world.at_probe(PAYLOAD, 2, refuse({ mode = "file", dev = 7 }))
		end, function(world, result)
			returns(result, false, "staging payload identity is unavailable; "
				.. "prior staging cleanup remains pending: staging payload identity is unavailable")
			helpers.assert_eq(world.take_trace(), COPIED .. "unlock LOCK")
		end)
	end)
end)

return true
