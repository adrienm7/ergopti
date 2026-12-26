--- tests/unit/updater/engine/installer/test_install_transaction.lua

--- ==============================================================================
--- MODULE: Standalone Install Transaction
--- DESCRIPTION:
--- After any step of an update fails, what stands where: the previous version
--- stays or comes back, and a tree the updater cannot prove it owns is never
--- deleted or put live.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.install_world")

local ROOT, BACKUP, WORK = World.ROOT, World.BACKUP, World.WORK

local function said(world, options, ok, detail)
	helpers.assert_eq({ world.install(options) }, { ok, detail }, detail)
	return world
end

--- A failure that leaves the user on the previous version with no staging.
local function kept(setup, detail)
	local w = said(World.new(setup), nil, false, detail)
	helpers.assert_true(w.old_is_live(), "the previous installation stays live: " .. detail)
	helpers.assert_true(not w.staging_left(), "staging is removed: " .. detail)
	return w
end

local function fails() return false end

local RETIRE = "previous backup could not be retired"
local SMOKE = "updated wrapper smoke failed; previous installation restored"
local MOVED = "updated installation ownership changed; rollback refused; backup remains at " .. BACKUP

local function no_smoke() return false end

--- Fails the moves of those numbers, counted over the whole install.
local function move_fails(...)
	local numbers = { ... }
	return function(w, real, ...)
		for _, number in ipairs(numbers) do
			if w.counts.move == number then return false end
		end
		return real(...)
	end
end

--- Answers one ownership proof, counted from the candidate's (the first).
local function proof(number, ...)
	local answer = { ... }
	return function(w, real, ...)
		if w.counts.backup_is_owned == number then return unpack(answer, 1, 2) end
		return real(...)
	end
end

--- The candidate is proof 1, the live tree after the smoke is proof 2 and the
--- displaced tree proof 3.
local function proofs(answers)
	return function(w, real, ...)
		local answer = answers[w.counts.backup_is_owned]
		if answer then return answer[1], answer[2] end
		return real(...)
	end
end

--- A refusal over an older backup leaves that backup where it was.
local function untouched(setup, detail)
	setup.backup = true
	local w = kept(setup, detail)
	helpers.assert_eq(w.dirs[BACKUP], "older", "the older backup stays: " .. detail)
	return w
end

helpers.describe("standalone install", function()
	helpers.it("(install-swap) puts the new version live and keeps the old one as the backup", function()
		local w = World.new()
		helpers.assert_eq({ w.install() }, { true })
		helpers.assert_eq({ w.dirs[ROOT], w.dirs[BACKUP], w.dirs[ROOT .. "/linux"], w.dirs[ROOT .. "/_shared"],
			w.dirs[ROOT .. "/bin"] }, { "new", "old", "new-linux", "new-_shared", "new-bin" })
		helpers.assert_true(not w.staging_left())
		helpers.assert_eq({ w.counts.compile_bytecode, w.counts.remove_file, w.counts.smoke }, { 1, 1, 1 })
	end)

	helpers.it("(install-swap) retires an older backup only once it is proven its own", function()
		local w = World.new({ backup = true })
		helpers.assert_eq({ w.install() }, { true })
		helpers.assert_eq({ w.dirs[ROOT], w.dirs[BACKUP] }, { "new", "old" })
		for _, tree in pairs(w.dirs) do helpers.assert_true(tree ~= "older", "the older backup is gone") end
	end)

	helpers.it("(install-context) refuses a context that is not one standalone root in its parent", function()
		local unsafe = "standalone installation paths are unsafe"
		for _, case in ipairs({
			{ nil, "installation is not standalone" }, { { kind = "package" }, "installation is not standalone" },
			{ "kind", "install_root", nil }, { "kind", "parent", nil }, { "kind", "wrapper", nil },
			{ "kind", "parent", "/" }, { "kind", "parent", "/fixture" }, { "kind", "install_root", "/.." },
		}) do
			local context, detail = case[1], case[2]
			if context == "kind" then
				context, detail = World.context(), unsafe
				context[case[2]] = case[3]
			end
			local w = World.new()
			local options = { context = context or false }
			helpers.assert_eq({ w.install(options) }, { false, detail }, tostring(case[2]) .. " " .. tostring(case[3]))
			helpers.assert_eq(w.calls, {}, "nothing is read or written")
		end
		local rooted = World.new()
		local context = World.context()
		context.install_root, context.parent = "/ergopti", "/"
		helpers.assert_eq({ rooted.install({ context = context }) }, { false, unsafe })
		helpers.assert_eq(rooted.calls, {})
	end)

	helpers.it("(install-inputs) needs an archive and the selected version", function()
		for _, bad in ipairs({ "", 7 }) do
			local w = said(World.new(), { archive_path = bad }, false, "archive path is absent")
			helpers.assert_eq(w.calls, {})
			local other = said(World.new(), { expected_version = bad }, false, "selected release version is absent")
			helpers.assert_eq(other.calls, {})
		end
	end)

	helpers.it("(install-default-ops) an install without options is refused, not crashed", function()
		local installer = helpers.load_module("updater.engine.installer")
		helpers.assert_eq({ installer.install() }, { false, "installation is not standalone" })
	end)

end)

helpers.describe("standalone install staging", function()
	helpers.it("(install-archive) a refused listing or no staging writes nothing", function()
		local w = kept({ hooks = { validate_archive = function() return false, "bad listing" end } }, "bad listing")
		helpers.assert_eq(w.counts.make_work_dir, nil)
		kept({ hooks = { make_work_dir = function() return nil end } }, "could not allocate same-filesystem staging")
		kept({ hooks = { extract = fails } }, "archive extraction failed")
	end)

	helpers.it("(install-staging) never deletes a folder that is not its own staging", function()
		for _, stray in ipairs({ "/elsewhere/.ergopti-update.abc123", World.PARENT .. "/documents" }) do
			local w = World.new({ hooks = { make_work_dir = function() return stray end, extract = fails } })
			said(w, nil, false, "archive extraction failed; staging cleanup failed at " .. stray)
			helpers.assert_eq(w.counts.remove_tree, nil, stray)
		end
		local w = World.new({ hooks = { extract = fails, remove_tree = fails } })
		said(w, nil, false, "archive extraction failed; staging cleanup failed at " .. WORK)
	end)

	helpers.it("(install-candidate) refuses a staged tree missing a file or carrying another version", function()
		for _, path in ipairs({ "linux/ergopti_hotstrings.lua", "linux/updater/engine/version.lua",
			"bin/ergopti-hotstrings", "install.sh" }) do
			kept({ files = function(files) files[WORK .. "/" .. path] = nil end },
				"staged archive is missing " .. WORK .. "/" .. path)
		end
		kept({ files = function(files) files[WORK .. "/_shared/build_stamp.txt"] = nil end },
			"staged archive is missing the shared Lua tree")
		kept({ hooks = { is_dir = fails } }, "staged archive is missing the shared Lua tree")
		local mismatch = "staged driver version does not match the selected release"
		kept({ hooks = { read = function() return nil end } }, mismatch)
		kept({ hooks = { read = function() return "version=4.0.1\n" end } }, mismatch)
	end)

	helpers.it("(install-assembly) stops at any part it cannot assemble or own", function()
		local assembly = "could not assemble the complete candidate root"
		kept({ hooks = { mkdir = fails } }, assembly)
		for part = 1, 3 do
			local w = kept({ hooks = { move = function(w, real, ...)
				if w.counts.move == part then return false end
				return real(...)
			end } }, assembly)
			helpers.assert_eq(w.counts.move, part, "no later move is tried")
		end
		kept({ hooks = { record_ownership = fails } }, "could not record the new installation's file ownership")
		local unverified = "could not verify the new installation's file ownership"
		kept({ hooks = { backup_is_owned = function() return false, "id:new" end } }, unverified)
		kept({ hooks = { backup_is_owned = function() return true end } }, unverified)
	end)
end)

helpers.describe("standalone install over an older backup", function()
	helpers.it("(install-backup) keeps a backup it cannot prove or move", function()
		untouched({ hooks = { backup_is_owned = proof(2, false, "id:older") } }, RETIRE)
		untouched({ hooks = { backup_is_owned = proof(2, true) } }, RETIRE)
		untouched({ hooks = { move = move_fails(4) } }, RETIRE)
	end)

	helpers.it("(install-backup) puts back a tree that changed while it was moved aside", function()
		for _, answer in ipairs({ { false, "id:older" }, { true, "id:other" } }) do
			local w = untouched({ hooks = { backup_is_owned = proof(3, answer[1], answer[2]) } }, RETIRE)
			helpers.assert_eq(w.counts.remove_tree, 1, "only the staging is removed")
		end
	end)

	helpers.it("(install-backup) keeps the staging that holds a tree it could not put back", function()
		local w = World.new({ backup = true, hooks = { backup_is_owned = proof(3, false), move = move_fails(5) } })
		said(w, nil, false, "previous backup ownership changed; unverified tree retained at " .. WORK .. "/retired-backup")
		helpers.assert_true(w.old_is_live())
		helpers.assert_eq(w.dirs[WORK .. "/retired-backup"], "older")
		helpers.assert_eq(w.counts.remove_tree, nil)
	end)

	helpers.it("(install-backup) does not swap when the old backup cannot be removed", function()
		local w = World.new({ backup = true, hooks = { remove_tree = function(w, real, path)
			if path ~= WORK then return false end
			return real(path)
		end } })
		said(w, nil, false, RETIRE)
		helpers.assert_true(w.old_is_live())
	end)

end)

helpers.describe("standalone install swap", function()
	helpers.it("(install-swap) stays on the old version when it cannot be moved aside", function()
		kept({ hooks = { move = move_fails(4) } }, "current installation could not be moved to backup")
	end)

	helpers.it("(install-rollback) restores the old version when the new one cannot be put live", function()
		kept({ hooks = { move = move_fails(5) } }, "candidate activation failed; previous installation restored")
		local w = World.new({ hooks = { move = move_fails(5, 6) } })
		said(w, nil, false, "candidate activation and rollback both failed; backup remains at " .. BACKUP)
		helpers.assert_eq(w.dirs[BACKUP], "old")
	end)
end)

helpers.describe("standalone install rollback", function()
	helpers.it("(install-rollback) restores the old version when the new one does not start", function()
		local w = kept({ hooks = { smoke = no_smoke } }, SMOKE)
		helpers.assert_eq(w.counts.compile_bytecode, nil)
		helpers.assert_eq(w.counts.remove_file, nil, "the archive stays for a retry")
	end)

	helpers.it("(install-rollback) refuses to move a live tree that is no longer the one installed", function()
		for _, answer in ipairs({ { false, "id:new" }, { true, "id:other" } }) do
			for _, smoke in ipairs({ no_smoke, function() return true end }) do
				local w = World.new({ hooks = { smoke = smoke, backup_is_owned = proofs({ [2] = answer }) } })
				said(w, nil, false, MOVED)
				helpers.assert_eq({ w.dirs[ROOT], w.dirs[BACKUP] }, { "new", "old" })
			end
		end
	end)

	helpers.it("(install-rollback) puts back a tree that changed while it was displaced", function()
		for _, answer in ipairs({ { false, "id:new" }, { true, "id:other" } }) do
			local w = World.new({ hooks = { smoke = no_smoke, backup_is_owned = proofs({ [3] = answer }) } })
			said(w, nil, false, MOVED)
			helpers.assert_eq({ w.dirs[ROOT], w.dirs[BACKUP] }, { "new", "old" })
		end
		local w = World.new({ hooks = { smoke = no_smoke, backup_is_owned = proofs({ [3] = { false } }),
			move = move_fails(7) } })
		said(w, nil, false, "updated installation ownership changed; unverified root retained at " .. WORK
			.. "/failed; backup remains at " .. BACKUP)
		helpers.assert_eq({ w.dirs[WORK .. "/failed"], w.dirs[BACKUP] }, { "new", "old" })
		helpers.assert_eq(w.counts.remove_tree, nil, "the unverified tree is never erased")
	end)

end)

helpers.describe("standalone install leftovers", function()
	helpers.it("(install-rollback) keeps everything when the old version cannot come back", function()
		for _, failing in ipairs({ 6, 7 }) do
			local w = World.new({ hooks = { smoke = no_smoke, move = move_fails(failing) } })
			said(w, nil, false, "updated wrapper smoke and rollback failed; backup remains at " .. BACKUP
				.. "; staging retained at " .. WORK)
			helpers.assert_eq(w.dirs[BACKUP], "old")
			helpers.assert_eq(w.counts.remove_tree, nil)
		end
	end)

	helpers.it("(install-leftovers) an installed update says what was not cleaned or compiled", function()
		local incomplete = "update installed but temporary cleanup was incomplete"
		for _, step in ipairs({ "remove_tree", "remove_file" }) do
			local w = said(World.new({ hooks = { [step] = fails } }), nil, true, incomplete)
			helpers.assert_eq(w.dirs[ROOT], "new")
		end
		said(World.new({ hooks = { compile_bytecode = fails } }), nil, true,
			"update installed but its bytecode package was not compiled")
	end)
end)
