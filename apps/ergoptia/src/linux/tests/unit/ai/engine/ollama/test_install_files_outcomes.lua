--- tests/unit/ai/engine/ollama/test_install_files_outcomes.lua

--- ==============================================================================
--- MODULE: User-Local Ollama Installation File Outcomes
--- DESCRIPTION:
--- Refuses or falsifies one native receipt of the installation at a time over
--- an in-memory file system and checks the closed reason, the exact commands
--- handed out, and what the cleanup removes or keeps.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.ollama.install_files"
local PARENT = "/fixture/app"
local TARGET = PARENT .. "/ollama"
local STAGE_PREFIX, DOWNLOAD_PREFIX = PARENT .. "/.ollama-stage-", PARENT .. "/.ollama-download-"
local SHA = string.rep("a", 64)

local function pack(...) return { n = select("#", ...), ... } end

--- Loads a private copy with luv given, or absent.
local function load(luv)
	local restore = helpers.keep_loaded({ "luv" })
	local preload = package.preload.luv
	package.loaded.luv = nil
	package.preload.luv = function()
		if luv == nil then error("no native binding") end
		return luv
	end
	local ok, module = pcall(helpers.fresh_module, MODULE)
	package.preload.luv = preload
	restore()
	if not ok then error(module, 0) end
	return module
end

local Files = load()

--- An in-memory file system with its owner. Every call is recorded; replacing
--- one function of f.fs refuses or falsifies that call.
local function fixture(target)
	local f = { nodes = {}, calls = {}, open = {}, inode = 0, temporary = 0 }
	function f.node(path, kind, mode, uid)
		f.inode = f.inode + 1
		f.nodes[path] = { type = kind, uid = uid or 1000, mode = mode or 448, size = 0, dev = 7, ino = f.inode }
		return f.nodes[path]
	end
	f.node("/", "directory", 493, 0); f.node("/fixture", "directory", 493, 0)
	local function record(...) f.calls[#f.calls + 1] = { ... } end
	f.fs = {
		getuid = function() return 1000 end,
		fs_lstat = function(path)
			local value = f.nodes[path]
			if value == nil then return nil, "missing", "ENOENT" end
			if type(value) ~= "table" then return value end
			local copy = {}
			for key, item in pairs(value) do copy[key] = item end
			return copy
		end,
		fs_access = function(path, mode) record("access", path, mode); return true end,
		fs_mkdir = function(path, mode) record("mkdir", path, mode); f.node(path, "directory", mode); return true end,
		fs_mkdtemp = function(template)
			record("mkdtemp", template)
			f.temporary = f.temporary + 1
			local path = template:gsub("XXXXXX$", "u" .. f.temporary)
			f.node(path, "directory", 493)
			return path
		end,
		fs_open = function(path, flags, mode)
			record("open", path, flags, mode)
			f.node(path, "file", mode); f.open[9] = true
			return 9
		end,
		fs_close = function(fd) record("close", fd); f.open[fd] = nil; return true end,
		fs_chmod = function(path, mode) record("chmod", path, mode); f.nodes[path].mode = mode; return true end,
		fs_scandir = function(path)
			local names = {}
			for entry, value in pairs(f.nodes) do
				local name = entry:sub(#path + 2)
				if entry:sub(1, #path + 1) == path .. "/" and not name:find("/", 1, true) then names[#names + 1] = { name, value.type } end
			end
			table.sort(names, function(a, b) return a[1] < b[1] end)
			return { names = names, index = 0 }
		end,
		fs_scandir_next = function(iterator)
			iterator.index = iterator.index + 1
			local row = iterator.names[iterator.index]
			if row then return row[1], row[2] end
		end,
		fs_unlink = function(path) record("unlink", path); f.nodes[path] = nil; return true end,
		fs_rmdir = function(path) record("rmdir", path); f.nodes[path] = nil; return true end,
	}
	f.owner = assert(Files.new(target or TARGET, f.fs))
	--- The recorded calls of one kind.
	function f.made(kind)
		local rows = {}
		for _, call in ipairs(f.calls) do if call[1] == kind then rows[#rows + 1] = call end end
		return rows
	end
	return f
end

local function receipt(stdout) return { ok = true, exit_code = 0, stdout = stdout } end

--- A prepared installation whose archive holds three bytes.
local function prepared()
	local f = fixture()
	f.paths = assert(f.owner.prepare())
	f.nodes[f.paths.archive].size = 3
	f.asset = { bytes = 3, sha256 = SHA }
	f.sum = SHA .. "  " .. f.paths.archive .. "\0"
	return f
end

local function verified()
	local f = prepared()
	assert(f.owner.admit_checksum(f.asset, receipt(f.sum)))
	return f
end

--- Puts a complete runtime tree in the stage.
local function unpack_tree(f)
	f.node(f.paths.stage .. "/bin", "directory"); f.node(f.paths.stage .. "/bin/ollama", "file", 420)
	f.node(f.paths.stage .. "/lib", "directory"); f.node(f.paths.stage .. "/lib/ollama", "directory")
end

local function extracted()
	local f = verified()
	unpack_tree(f)
	assert(f.owner.admit_extraction(receipt()))
	return f
end

--- Moves the stage to its final name, as mv does.
local function publish(f)
	local moved = {}
	for path, value in pairs(f.nodes) do
		if path == f.paths.stage or path:sub(1, #f.paths.stage + 1) == f.paths.stage .. "/" then moved[path] = value end
	end
	for path, value in pairs(moved) do f.nodes[path] = nil; f.nodes[TARGET .. path:sub(#f.paths.stage + 1)] = value end
end

--- A retained installation, whose archive never has a path.
local function retained()
	local f = fixture()
	f.paths = assert(f.owner.prepare_retained())
	return f
end

local function yes() return true end

--- The falsified answers no acknowledged call may give.
local UNACKNOWLEDGED = { ["false"] = function() return false end, one = function() return 1 end,
	raised = function() error(true) end, detail = function() return true, "EIO" end }

--- Replaces one call for the paths a predicate picks.
local function override(f, name, picks, answer)
	local original = f.fs[name]
	f.fs[name] = function(path, ...)
		if picks(path) then return answer(path, ...) end
		return original(path, ...)
	end
end

local function exactly(expected) return function(path) return path == expected end end

helpers.describe("User-local Ollama free space", function()
	local function volume(overrides)
		local v = { asked = {}, nodes = { ["/"] = { type = "directory" } }, stat = { bavail = 3, bsize = 4096 } }
		v.fs = {
			fs_lstat = function(path) v.asked[#v.asked + 1] = path; if v.nodes[path] then return v.nodes[path] end return nil, "x", "ENOENT" end,
			fs_statfs = function(path) v.volume = path; return v.stat end,
		}
		for name, value in pairs(overrides or {}) do v.fs[name] = value end
		return v
	end

	helpers.it("(install-files-outcomes) walks up to the root of the volume", function()
		local v = volume()
		helpers.assert_eq(pack(Files.free_bytes(v.fs, "/a/b")), { n = 1, 12288 })
		helpers.assert_eq(v.asked, { "/a/b", "/a", "/" })
		helpers.assert_eq(v.volume, "/")
		helpers.assert_eq(load(v.fs).free_bytes(nil, "/a"), 12288, "luv is the default binding")
	end)

	helpers.it("(install-files-outcomes) refuses a missing binding and an ambiguous path", function()
		for _, name in ipairs({ "fs_lstat", "fs_statfs" }) do
			local v = volume()
			v.fs[name] = nil
			helpers.assert_eq(pack(Files.free_bytes(v.fs, "/a")), { n = 2, nil, "native_filesystem_unavailable" }, name)
		end
		helpers.assert_eq(pack(Files.free_bytes(nil, "/a")), { n = 2, nil, "native_filesystem_unavailable" })
		for _, path in ipairs({ 7, "", "a/b", "/a/../b", "/a/.", "/a\0b" }) do
			helpers.assert_eq(pack(Files.free_bytes(volume().fs, path)), { n = 2, nil, "install_directory_invalid" }, tostring(path))
		end
		helpers.assert_eq(Files.free_bytes(volume().fs, "/a/..b/.c"), 12288, "a leading dot is an ordinary name")
		helpers.assert_eq(pack(Files.free_bytes(volume().fs, "/a/")), { n = 2, nil, "install_parent_invalid" })
	end)

	helpers.it("(install-files-outcomes) refuses every unreadable or impossible answer", function()
		for label, lstat in pairs({
			raised = function() error({ type = "directory" }) end,
			denied = function() return nil, "EACCES", "EACCES" end,
			["denied below a readable root"] = function(path)
				if path == "/" then return { type = "directory" } end
				return nil, "EACCES", "EACCES"
			end,
			["no root"] = function() return nil, "x", "ENOENT" end,
		}) do
			helpers.assert_eq(pack(Files.free_bytes(volume({ fs_lstat = lstat }).fs, "/a")), { n = 2, nil, "native_stat_refused" }, label)
		end
		for label, stat in pairs({
			number = 7, ["no blocks"] = { bsize = 1 }, ["no size"] = { bavail = 1 }, ["negative blocks"] = { bavail = -1, bsize = 1 },
			["zero size"] = { bavail = 1, bsize = 0 },
		}) do
			local v = volume()
			v.stat = stat
			helpers.assert_eq(pack(Files.free_bytes(v.fs, "/a")), { n = 2, nil, "native_statfs_refused" }, label)
		end
		helpers.assert_eq(pack(Files.free_bytes(volume({ fs_statfs = function() error({ bavail = 1, bsize = 1 }) end }).fs, "/a")),
			{ n = 2, nil, "native_statfs_refused" })
		local v = volume()
		v.stat = { bavail = 0, bsize = 1 }
		helpers.assert_eq(Files.free_bytes(v.fs, "/a"), 0, "a full volume is an answer")
	end)
end)

helpers.describe("User-local Ollama file owner", function()
	helpers.it("(install-files-outcomes) refuses an unusable directory, binding or user", function()
		local fs = fixture().fs
		for _, directory in ipairs({ 7, "fixture/ollama", "/fixture/../ollama", "/fixture/xollama", "/fixture/ollama/" }) do
			helpers.assert_eq(pack(Files.new(directory, fs)), { n = 2, nil, "install_directory_invalid" }, tostring(directory))
		end
		helpers.assert_eq(pack(Files.new("/ollama", fs)), { n = 2, nil, "install_parent_invalid" })
		helpers.assert_eq(pack(Files.new(TARGET)), { n = 2, nil, "native_filesystem_unavailable" })
		helpers.assert_true(load(fs).new(TARGET) ~= nil, "luv is the default binding")
		for _, name in ipairs({ "getuid", "fs_lstat", "fs_access", "fs_mkdir", "fs_mkdtemp", "fs_open", "fs_close", "fs_chmod",
			"fs_scandir", "fs_scandir_next", "fs_unlink", "fs_rmdir" }) do
			local f = fixture()
			f.fs[name] = nil
			helpers.assert_eq(pack(Files.new(TARGET, f.fs)), { n = 2, nil, "native_filesystem_unavailable" }, name)
		end
		for label, getuid in pairs({ raised = function() error(1000, 0) end, text = function() return "1000" end,
			negative = function() return -1 end, fraction = function() return 0.5 end }) do
			fs.getuid = getuid
			helpers.assert_eq(pack(Files.new(TARGET, fs)), { n = 2, nil, "native_user_identity_unavailable" }, label)
		end
		for _, uid in ipairs({ 0, 1001 }) do
			fs.getuid = function() return uid end
			local owner = assert(Files.new(TARGET, fs))
			helpers.assert_eq({ owner.directory, owner.published }, { TARGET, false })
		end
	end)

	helpers.it("(install-files-outcomes) nothing is handed out before the preparation", function()
		local f = fixture()
		local owner = f.owner
		helpers.assert_eq(pack(owner.admit_size({ bytes = 3 })), { n = 2, false, "archive_size_unavailable" })
		helpers.assert_eq(pack(owner.hash_command()), { n = 2, nil, "install_not_prepared" })
		helpers.assert_eq(pack(owner.extract_command()), { n = 2, nil, "archive_not_verified" })
		helpers.assert_eq(pack(owner.retained_stage(yes)), { n = 2, nil, "archive_not_verified" })
		helpers.assert_eq(pack(owner.admit_extraction(receipt())), { n = 2, false, "archive_extraction_refused" })
		helpers.assert_eq(pack(owner.publish_command()), { n = 2, nil, "install_stage_not_admitted" })
		helpers.assert_eq(pack(owner.observe_publication()), { n = 1, false })
		helpers.assert_eq(pack(owner.cleanup()), { n = 1, true })
		helpers.assert_eq(f.calls, {})
	end)

	helpers.it("(install-files-outcomes) the preparation makes the exact private files", function()
		local f = fixture()
		local paths = assert(f.owner.prepare())
		local workspace, stage = DOWNLOAD_PREFIX .. "u1", STAGE_PREFIX .. "u2"
		helpers.assert_eq(paths, { archive = workspace .. "/archive.tar.zst", stage = stage, directory = TARGET })
		helpers.assert_eq(f.calls, {
			{ "mkdir", PARENT, 448 },
			{ "mkdtemp", DOWNLOAD_PREFIX .. "XXXXXX" }, { "chmod", workspace, 448 },
			{ "mkdtemp", STAGE_PREFIX .. "XXXXXX" }, { "chmod", stage, 448 },
			{ "open", paths.archive, "wx", 384 }, { "close", 9 },
		})
		helpers.assert_eq(pack(f.owner.prepare()), { n = 2, nil, "install_prepare_already_owned" })
		helpers.assert_eq(pack(f.owner.prepare_retained()), { n = 2, nil, "install_prepare_already_owned" })
		paths.stage = "/elsewhere"
		helpers.assert_eq(f.owner.hash_command(), "sha256sum")
		helpers.assert_eq(select(2, f.owner.hash_command()), { "--zero", "--", paths.archive })
	end)

	helpers.it("(install-files-outcomes) the retained preparation makes only the stage", function()
		local f = fixture()
		local stage = STAGE_PREFIX .. "u1"
		helpers.assert_eq(pack(f.owner.prepare_retained()), { n = 1, { stage = stage, directory = TARGET } })
		helpers.assert_eq(f.calls, { { "mkdir", PARENT, 448 }, { "mkdtemp", STAGE_PREFIX .. "XXXXXX" }, { "chmod", stage, 448 } })
		helpers.assert_eq(pack(f.owner.prepare_retained()), { n = 2, nil, "install_prepare_already_owned" })
		helpers.assert_eq(pack(f.owner.prepare()), { n = 2, nil, "install_prepare_already_owned" })
		helpers.assert_eq(f.owner.retained_stage(yes), stage)
	end)

	helpers.it("(install-files-outcomes) creates every missing ancestor from the top", function()
		local f = fixture("/new/deep/ollama")
		assert(f.owner.prepare())
		helpers.assert_eq(f.made("mkdir"), { { "mkdir", "/new", 448 }, { "mkdir", "/new/deep", 448 } })
	end)

	helpers.it("(install-files-outcomes) both preparations refuse each unusable parent", function()
		local at = exactly(PARENT)
		for label, case in pairs({
			target = { "install_target_not_absent", function(f) f.node(TARGET, "directory") end },
			["a malformed target"] = { "install_target_not_absent", function(f) f.nodes[TARGET] = 7 end },
			["an unreadable target"] = { "install_target_not_absent", function(f)
				override(f, "fs_lstat", exactly(TARGET), function() return nil, "x", "EACCES" end) end },
			["a raised target"] = { "install_target_not_absent", function(f)
				override(f, "fs_lstat", exactly(TARGET), function() error() end) end },
			["an unreadable parent"] = { "native_stat_refused", function(f)
				override(f, "fs_lstat", at, function() return nil, "x", "EACCES" end) end },
			["a raised parent"] = { "native_stat_refused", function(f) override(f, "fs_lstat", at, function() error("ENOENT") end) end },
			["a malformed parent"] = { "native_stat_malformed", function(f) f.nodes[PARENT] = 7 end },
			["a parent that is a file"] = { "install_parent_not_directory", function(f) f.node(PARENT, "file") end },
			["an ancestor that is a file"] = { "install_parent_not_directory", function(f) f.node("/fixture", "file") end },
			["no root"] = { "install_parent_invalid", function(f) f.nodes = {} end },
			["another user's parent"] = { "install_parent_not_owned", function(f) f.node(PARENT, "directory", 448, 0) end },
			["a parent without a mode"] = { "install_parent_not_owned", function(f) f.node(PARENT, "directory").mode = "448" end },
			["a group-writable parent"] = { "install_parent_writable_by_others", function(f) f.node(PARENT, "directory", 448 + 16) end },
			["a world-writable parent"] = { "install_parent_writable_by_others", function(f) f.node(PARENT, "directory", 448 + 2) end },
			["a parent that vanished"] = { "absent", function(f) f.fs.fs_mkdir = yes end },
		}) do
			for _, name in ipairs({ "prepare", "prepare_retained" }) do
				local f = fixture()
				case[2](f)
				helpers.assert_eq(pack(f.owner[name]()), { n = 2, nil, case[1] }, label .. " " .. name)
				helpers.assert_eq(f.made("mkdtemp"), {}, label)
			end
		end
		for label, answer in pairs(UNACKNOWLEDGED) do
			local f = fixture()
			f.fs.fs_mkdir = function(path) f.node(path, "directory"); return answer() end
			helpers.assert_eq(pack(f.owner.prepare()), { n = 2, nil, "install_parent_create_refused" }, label)
		end
	end)

	helpers.it("(install-files-outcomes) read and execute bits of others are no write access", function()
		for _, bits in ipairs({ 1, 4, 8, 32, 45 }) do
			local f = fixture()
			f.node(PARENT, "directory", 448 + bits)
			helpers.assert_true(f.owner.prepare() ~= nil, tostring(bits))
		end
	end)

	helpers.it("(install-files-outcomes) a preparation that made nothing may be retried", function()
		local f = fixture()
		f.node(TARGET, "directory")
		helpers.assert_nil(f.owner.prepare())
		f.nodes[TARGET] = nil
		helpers.assert_true(f.owner.prepare() ~= nil)
	end)

	helpers.it("(install-files-outcomes) a private folder must have the asked name, identity and mode", function()
		for _, case in ipairs({ { "prepare", DOWNLOAD_PREFIX }, { "prepare", STAGE_PREFIX }, { "prepare_retained", STAGE_PREFIX } }) do
			local name, prefix = case[1], case[2]
			local ours = exactly(prefix .. "XXXXXX")
			for label, answer in pairs({
				raised = function() error(prefix .. "u1", 0) end, refused = function() return nil, "EACCES" end,
				foreign = function() return "/tmp/u1" end, renamed = function() return PARENT .. "/ollama-u1" end,
				nested = function() return prefix .. "u1/x" end, relative = function() return prefix:sub(2) .. "u1" end,
				traversal = function() return prefix .. "u1/.." end,
			}) do
				local f = fixture()
				override(f, "fs_mkdtemp", ours, function(...)
					f.node(prefix .. "u1", "directory"); f.node(prefix .. "u1/x", "directory")
					return answer(...)
				end)
				helpers.assert_eq(pack(f.owner[name]()), { n = 2, nil, "install_stage_create_refused" }, name .. prefix .. label)
			end
			local function mine(path) return path:sub(1, #prefix) == prefix end
			for field, value in pairs({ type = "file", uid = 0, dev = "7", ino = "7" }) do
				local f = fixture()
				override(f, "fs_mkdtemp", ours, function() f.node(prefix .. "u1", "directory")[field] = value; return prefix .. "u1" end)
				helpers.assert_eq(pack(f.owner[name]()), { n = 2, nil, "install_stage_identity_refused" }, name .. prefix .. field)
				helpers.assert_eq(pack(f.owner[name]()), { n = 2, nil, "install_prepare_already_owned" }, "a doubtful folder stays owned")
				helpers.assert_eq(f.owner.cleanup(), false, "and is never removed")
			end
			for label, answer in pairs(UNACKNOWLEDGED) do
				local f = fixture()
				override(f, "fs_chmod", mine, answer)
				helpers.assert_eq(pack(f.owner[name]()), { n = 2, nil, "install_stage_permissions_refused" }, name .. prefix .. label)
				helpers.assert_eq(f.owner.cleanup(), true, "the captured folder is removed")
			end
		end
	end)

	helpers.it("(install-files-outcomes) the archive must be created, identified and closed", function()
		for label, open in pairs({ raised = function() error(9, 0) end, refused = function() return nil, "EEXIST" end }) do
			local f = fixture()
			f.fs.fs_open = open
			helpers.assert_eq(pack(f.owner.prepare()), { n = 2, nil, "install_archive_create_refused" }, label)
			helpers.assert_eq(f.made("close"), {}, label)
		end
		local f = fixture()
		local open = f.fs.fs_open
		f.fs.fs_open = function(path, ...) local fd = open(path, ...); f.nodes[path].type = "link"; return fd end
		helpers.assert_eq(pack(f.owner.prepare()), { n = 2, nil, "install_archive_identity_refused" })
		helpers.assert_eq(f.owner.hash_command(), nil, "a refused preparation hands out nothing")
		helpers.assert_eq(f.owner.cleanup(), true)
		helpers.assert_eq(f.owner.cleanup(), true)
		helpers.assert_eq(f.made("close"), { { "close", 9 } }, "the cleanup closes the descriptor once, as its number may be reused")
		helpers.assert_eq(f.open, {})
		for label, answer in pairs(UNACKNOWLEDGED) do
			f = fixture()
			f.fs.fs_close = answer
			helpers.assert_eq(pack(f.owner.prepare()), { n = 2, nil, "install_archive_close_refused" }, label)
			helpers.assert_eq(f.owner.cleanup(), false, label)
			f.fs.fs_close = function() return 0 end
			helpers.assert_eq(f.owner.cleanup(), true, "a zero status is an acknowledgement")
		end
	end)

	helpers.it("(install-files-outcomes) the size is a positive whole pinned number", function()
		local f = prepared()
		for label, asset in pairs({ number = 7, none = {}, text = { bytes = "3" }, zero = { bytes = 0 }, negative = { bytes = -1 },
			fraction = { bytes = 0.5 } }) do
			helpers.assert_eq(pack(f.owner.admit_size(asset)), { n = 2, false, "archive_size_unavailable" }, label)
		end
		helpers.assert_eq(pack(f.owner.admit_size({ bytes = 3 })), { n = 1, true })
		helpers.assert_eq(pack(f.owner.admit_size({ bytes = 4 })), { n = 2, false, "archive_size_mismatch" })
		f.nodes[f.paths.archive].size = 1
		helpers.assert_eq(f.owner.admit_size({ bytes = 1 }), true)
	end)

	helpers.it("(install-files-outcomes) each part of the archive's identity is fenced", function()
		for label, damage in pairs({ dev = function(n) n.dev = 8 end, ino = function(n) n.ino = 99 end,
			uid = function(n) n.uid = 0 end, type = function(n) n.type = "link" end }) do
			local f = verified()
			damage(f.nodes[f.paths.archive])
			helpers.assert_eq(pack(f.owner.admit_size(f.asset)), { n = 2, false, "archive_identity_changed" }, label)
			helpers.assert_eq(pack(f.owner.extract_command()), { n = 2, nil, "archive_identity_changed" }, label)
		end
		local f = verified()
		f.nodes[f.paths.archive] = nil
		helpers.assert_eq(pack(f.owner.admit_size(f.asset)), { n = 2, false, "archive_identity_changed" }, "gone")
		helpers.assert_eq(pack(f.owner.extract_command()), { n = 2, nil, "archive_identity_changed" }, "gone")
	end)

	helpers.it("(install-files-outcomes) a refused checksum withdraws an earlier admission", function()
		for label, case in pairs({
			size = { "archive_size_mismatch", { bytes = 4, sha256 = SHA } },
			number = { "archive_checksum_receipt_refused", nil, 7 },
			ok = { "archive_checksum_receipt_refused", nil, { ok = 1, exit_code = 0 } },
			exit = { "archive_checksum_receipt_refused", nil, { ok = true, exit_code = 1 } },
			output = { "archive_checksum_receipt_refused", nil, { ok = true, exit_code = 0, stdout = 7 } },
			["no pinned digest"] = { "archive_checksum_mismatch", { bytes = 3 } },
			["a short pinned digest"] = { "archive_checksum_mismatch", { bytes = 3, sha256 = "aa" }, nil, "aa" },
			["a short digest"] = { "archive_checksum_mismatch", nil, nil, "aa" },
			["another digest"] = { "archive_checksum_mismatch", nil, nil, string.rep("b", 64) },
			["an upper-case digest"] = { "archive_checksum_mismatch", { bytes = 3, sha256 = SHA:upper() }, nil, SHA:upper() },
			["another path"] = { "archive_checksum_mismatch", nil, nil, SHA, "/tmp/archive.tar.zst" },
			["no text"] = { "archive_checksum_mismatch", nil, nil, "" },
		}) do
			local f = verified()
			local result = case[3] or receipt((case[4] or SHA) .. "  " .. (case[5] or f.paths.archive) .. "\0")
			if type(result) == "table" and result.stdout == nil then result.stdout = f.sum end
			helpers.assert_eq(pack(f.owner.admit_checksum(case[2] or f.asset, result)), { n = 2, false, case[1] }, label)
			helpers.assert_eq(pack(f.owner.extract_command()), { n = 2, nil, "archive_not_verified" }, label)
			helpers.assert_eq(pack(f.owner.admit_checksum(f.asset, receipt(f.sum))), { n = 1, true }, label)
		end
	end)

	helpers.it("(install-files-outcomes) the extraction names the archive, the stage and the driver's own zstd", function()
		local f = verified()
		local option, refusal = "--use-compress-program=/opt/zstd", nil
		local restore = helpers.keep_loaded({ "settings.engine.preferences.owned_programs" })
		package.loaded["settings.engine.preferences.owned_programs"] = { zstd_tar_option = function() return option, refusal end }
		local admitted = pack(f.owner.extract_command())
		option, refusal = nil, "owned_zstd_path_has_blank"
		local refused = pack(f.owner.extract_command())
		restore()
		helpers.assert_eq(admitted, { n = 2, "tar", { "--use-compress-program=/opt/zstd", "--extract", "--file", f.paths.archive,
			"--directory", f.paths.stage, "--no-same-owner", "--no-same-permissions" } })
		helpers.assert_eq(refused, { n = 2, nil, "owned_zstd_path_has_blank" })
		f.nodes[f.paths.stage].ino = 99
		helpers.assert_eq(pack(f.owner.extract_command()), { n = 2, nil, "archive_not_verified" })
	end)

	helpers.it("(install-files-outcomes) an incomplete or foreign runtime tree is refused", function()
		for label, result in pairs({ number = 7, ok = { ok = 1, exit_code = 0 }, exit = { ok = true, exit_code = 1 } }) do
			local f = verified()
			unpack_tree(f)
			helpers.assert_eq(pack(f.owner.admit_extraction(result)), { n = 2, false, "archive_extraction_refused" }, label)
		end
		local f = prepared()
		unpack_tree(f)
		helpers.assert_eq(pack(f.owner.admit_extraction(receipt())), { n = 2, false, "archive_extraction_refused" }, "unverified")
		f = verified()
		unpack_tree(f)
		f.nodes[f.paths.stage].dev = 8
		helpers.assert_eq(pack(f.owner.admit_extraction(receipt())), { n = 2, false, "archive_extraction_refused" }, "replaced stage")
		for _, part in ipairs({ "/bin", "/lib", "/bin/ollama", "/lib/ollama" }) do
			for label, damage in pairs({ absent = function(tree, path) tree.nodes[path] = nil end,
				foreign = function(tree, path) tree.nodes[path].uid = 0 end, link = function(tree, path) tree.nodes[path].type = "link" end }) do
				f = verified()
				unpack_tree(f)
				local before = #f.made("chmod")
				damage(f, f.paths.stage .. part)
				helpers.assert_eq(pack(f.owner.admit_extraction(receipt())), { n = 2, false, "archive_runtime_tree_incomplete" }, part .. label)
				helpers.assert_eq(#f.made("chmod"), before, "nothing in a refused tree is changed")
				helpers.assert_eq(f.owner.publish_command(), nil)
			end
		end
	end)

	helpers.it("(install-files-outcomes) a folder replaced while the tree is read is refused", function()
		for _, part in ipairs({ "/bin", "/lib" }) do
			local f = verified()
			unpack_tree(f)
			local folder = f.paths.stage .. part
			override(f, "fs_lstat", exactly(folder .. "/ollama"), function(path)
				f.nodes[folder].ino = 99
				return f.nodes[path]
			end)
			helpers.assert_eq(pack(f.owner.admit_extraction(receipt())), { n = 2, false, "archive_runtime_tree_changed" }, part)
		end
	end)

	helpers.it("(install-files-outcomes) the binary is made executable and proved so", function()
		local f = extracted()
		local binary = f.paths.stage .. "/bin/ollama"
		helpers.assert_eq(f.nodes[binary].mode, 493)
		helpers.assert_eq(f.made("access"), { { "access", binary, "X" } })
		for _, call in ipairs({ "fs_chmod", "fs_access" }) do
			for label, answer in pairs(UNACKNOWLEDGED) do
				f = verified()
				unpack_tree(f)
				f.fs[call] = answer
				helpers.assert_eq(pack(f.owner.admit_extraction(receipt())), { n = 2, false, "archive_binary_not_executable" }, call .. label)
				helpers.assert_eq(f.owner.publish_command(), nil)
			end
		end
	end)

	helpers.it("(install-files-outcomes) a refused second extraction receipt withdraws the publication", function()
		local f = extracted()
		helpers.assert_eq(pack(f.owner.publish_command()),
			{ n = 2, "mv", { "--no-clobber", "--no-target-directory", "--", f.paths.stage, TARGET } })
		f.owner.admit_extraction({ ok = false })
		helpers.assert_eq(pack(f.owner.publish_command()), { n = 2, nil, "install_stage_not_admitted" })
		f = extracted()
		f.nodes[f.paths.stage].ino = 99
		helpers.assert_eq(pack(f.owner.publish_command()), { n = 2, nil, "install_stage_not_admitted" }, "a replaced stage")
	end)

	helpers.it("(install-files-outcomes) the retained stage needs two literal answers around one identity", function()
		local f = prepared()
		helpers.assert_eq(pack(f.owner.retained_stage(yes)), { n = 2, nil, "archive_not_verified" }, "a stage with a visible archive")
		f = retained()
		helpers.assert_eq(pack(f.owner.retained_stage(yes)), { n = 1, f.paths.stage })
		helpers.assert_eq(pack(f.owner.retained_stage(7)), { n = 2, nil, "archive_not_verified" })
		for turn = 1, 2 do
			for label, answer in pairs({ truthy = function() return 1 end, raised = function() error(true) end }) do
				local calls = 0
				helpers.assert_eq(pack(f.owner.retained_stage(function()
					calls = calls + 1
					if calls == turn then return answer() end
					return true
				end)), { n = 2, nil, "archive_not_verified" }, label .. turn)
				helpers.assert_eq(calls, turn, "the first refusal ends the admission")
			end
			local g, calls = retained(), 0
			helpers.assert_eq(pack(g.owner.retained_stage(function()
				calls = calls + 1
				if calls == turn then g.nodes[g.paths.stage].ino = 99 end
				return true
			end)), { n = 2, nil, "archive_not_verified" }, "replaced at " .. turn)
			helpers.assert_eq(calls, turn)
		end
	end)

	helpers.it("(install-files-outcomes) a retained extraction keeps the tree's reason and its admission", function()
		local f = retained()
		helpers.assert_eq(pack(f.owner.admit_retained_extraction(receipt(), yes)), { n = 2, false, "archive_runtime_tree_incomplete" })
		local asked = 0
		helpers.assert_eq(pack(f.owner.admit_retained_extraction(receipt(), function() asked = asked + 1; return asked < 3 end)),
			{ n = 2, false, "archive_runtime_tree_incomplete" }, "a refused tree is told whatever the source does next")
		unpack_tree(f)
		helpers.assert_eq(pack(f.owner.admit_retained_extraction(receipt(), function() return false end)),
			{ n = 2, false, "archive_extraction_refused" })
		helpers.assert_eq(f.made("access"), {}, "nothing is read without the admission")
		helpers.assert_eq((f.owner.admit_retained_extraction(receipt(), yes)), true)
		helpers.assert_eq(f.owner.publish_command(), "mv")
		local calls = 0
		helpers.assert_eq(pack(f.owner.admit_retained_extraction(receipt(), function() calls = calls + 1; return calls < 3 end)),
			{ n = 2, false, "archive_extraction_refused" }, "withdrawn after the tree was admitted")
		helpers.assert_eq(f.owner.publish_command(), nil)
	end)
end)

helpers.describe("User-local Ollama publication and cleanup", function()
	helpers.it("(install-files-outcomes) only the moved stage is a publication", function()
		local f = extracted()
		local refused = { n = 2, false, "install_publication_not_owned" }
		helpers.assert_eq(pack(f.owner.admit_publication(receipt())), refused, "nothing moved")
		publish(f)
		for label, result in pairs({ number = 7, ok = { ok = 1, exit_code = 0 }, exit = { ok = true, exit_code = 1 } }) do
			helpers.assert_eq(pack(f.owner.admit_publication(result)), { n = 2, false, "install_publication_refused" }, label)
			helpers.assert_eq(f.owner.published, false, label)
		end
		helpers.assert_eq(pack(f.owner.admit_publication(receipt())), { n = 1, true })
		helpers.assert_eq(f.owner.published, true)
		for field, value in pairs({ dev = 8, ino = 99, uid = 0, type = "link" }) do
			f = extracted()
			publish(f)
			f.nodes[TARGET][field] = value
			helpers.assert_eq(pack(f.owner.admit_publication(receipt())), refused, field)
			helpers.assert_eq(f.owner.published, false, field)
		end
	end)

	helpers.it("(install-files-outcomes) a stage that is present or unreadable was not moved", function()
		for label, damage in pairs({
			present = function(f) f.node(f.paths.stage, "directory") end,
			unreadable = function(f) override(f, "fs_lstat", exactly(f.paths.stage), function() return nil, "x", "EACCES" end) end,
		}) do
			local f = extracted()
			publish(f)
			damage(f)
			helpers.assert_eq(f.owner.observe_publication(), false, label)
			helpers.assert_eq(f.owner.published, false, label)
		end
	end)

	helpers.it("(install-files-outcomes) a moved stage without an admitted extraction is no publication", function()
		local f = verified()
		unpack_tree(f)
		publish(f)
		helpers.assert_eq(f.owner.observe_publication(), false)
		helpers.assert_eq(f.owner.published, false)
	end)

	helpers.it("(install-files-outcomes) the cleanup removes both private folders, contents first", function()
		local f = verified()
		unpack_tree(f)
		local workspace = f.paths.archive:match("^(.*)/")
		local before = #f.calls
		helpers.assert_eq(pack(f.owner.cleanup()), { n = 1, true })
		local removed = {}
		for index = before + 1, #f.calls do removed[#removed + 1] = f.calls[index] end
		local stage = f.paths.stage
		helpers.assert_eq(removed, {
			{ "unlink", f.paths.archive }, { "rmdir", workspace },
			{ "unlink", stage .. "/bin/ollama" }, { "rmdir", stage .. "/bin" },
			{ "rmdir", stage .. "/lib/ollama" }, { "rmdir", stage .. "/lib" }, { "rmdir", stage },
		})
		helpers.assert_true(f.nodes[PARENT] ~= nil, "the parent is the user's durable folder")
		helpers.assert_eq(f.owner.cleanup(), true, "absent folders are clean")
	end)

	helpers.it("(install-files-outcomes) an unreadable private folder is not a clean one", function()
		local f = prepared()
		override(f, "fs_lstat", exactly(f.paths.stage), function() return nil, "x", "EACCES" end)
		helpers.assert_eq(pack(f.owner.cleanup()), { n = 1, false })
	end)

	helpers.it("(install-files-outcomes) an entry that vanished is removed, an unreadable one is not", function()
		for label, case in pairs({ vanished = { "ENOENT", true }, unreadable = { "EACCES", false } }) do
			local f = prepared()
			local gone = f.paths.stage .. "/gone"
			f.node(gone, "file")
			override(f, "fs_lstat", exactly(gone), function() return nil, "x", case[1] end)
			helpers.assert_eq(f.owner.cleanup(), case[2], label)
			helpers.assert_eq(f.nodes[f.paths.stage] == nil, case[2], label)
		end
	end)

	helpers.it("(install-files-outcomes) a refused removal is a debt, never a success", function()
		for _, call in ipairs({ "fs_unlink", "fs_rmdir" }) do
			for label, answer in pairs(UNACKNOWLEDGED) do
				local f = prepared()
				f.node(f.paths.stage .. "/file", "file")
				local original = f.fs[call]
				f.fs[call] = answer
				helpers.assert_eq(pack(f.owner.cleanup()), { n = 1, false }, call .. label)
				f.fs[call] = original
				helpers.assert_eq(f.owner.cleanup(), true, "a later cleanup settles it")
			end
		end
	end)

	helpers.it("(install-files-outcomes) a refused or impossible listing keeps the folder", function()
		local answers = {
			["step raised"] = function() error() end, ["step refused"] = function() return "a", "file", "EIO" end,
			["end with a kind"] = function() return nil, "EIO" end, ["no kind"] = function() return "a" end,
			["name that is no text"] = function() return 7, "file" end, dot = function() return ".", "file" end,
			["dot dot"] = function() return "..", "file" end, slash = function() return "a/b", "file" end,
			["leading slash"] = function() return "/a", "file" end, ["zero byte"] = function() return "a\0b", "file" end,
			["leading zero byte"] = function() return "\0b", "file" end,
		}
		for label, answer in pairs(answers) do
			local f = prepared()
			local steps = 0
			override(f, "fs_scandir", exactly(f.paths.stage), function() return "stage" end)
			override(f, "fs_scandir_next", exactly("stage"), function()
				steps = steps + 1
				if steps == 1 then return answer() end
			end)
			helpers.assert_eq(f.owner.cleanup(), false, label)
			helpers.assert_true(f.nodes[f.paths.stage] ~= nil, label)
		end
		for label, open in pairs({ raised = function() error("stage", 0) end, refused = function() return nil end }) do
			local f = prepared()
			override(f, "fs_scandir", exactly(f.paths.stage), open)
			local step = f.fs.fs_scandir_next
			f.fs.fs_scandir_next = function(iterator) if type(iterator) == "table" then return step(iterator) end end
			helpers.assert_eq(f.owner.cleanup(), false, "open " .. label)
			helpers.assert_true(f.nodes[f.paths.stage] ~= nil, label)
		end
	end)

	helpers.it("(install-files-outcomes) a replaced private folder is left to its new owner", function()
		for field, value in pairs({ dev = 8, ino = 99, uid = 0 }) do
			local f = prepared()
			f.nodes[f.paths.stage][field] = value
			helpers.assert_eq(f.owner.cleanup(), false, field)
			helpers.assert_true(f.nodes[f.paths.stage] ~= nil, field)
		end
	end)
end)
