--- tests/unit/settings/migration/test_legacy_folder_clones_mutation.lua

--- ==============================================================================
--- MODULE: Legacy App Cloner Moves
--- DESCRIPTION:
--- A clone is a profile folder, a launcher and a desktop entry that name each
--- other. Moves clones over an in-memory home whose effects can refuse, and
--- compares the exact effects, the texts left and the report: either all three
--- follow, or the clone stays whole where its shortcut points.
--- ==============================================================================

local helpers = require("tests.helpers")
local MemoryTree = require("tests.lua.settings.legacy_folder_migration_contract")
local Migration = require("settings.engine.migration.legacy_folder_migration")
local AppDirs = require("core.fs._generated.app_dirs")

local NEWEST, OLDER = AppDirs.migration.former_linux[1], AppDirs.migration.former_linux[2]
local NAME, BACKUP = AppDirs.linux.folder_name, AppDirs.migration.backup_folder
local CATALOGUE = { profile_folder = "clones", window_class_prefix = "app-clone-" }

--- The paths of one clone of a former folder.
local function clone_paths(data, legacy, id)
	return {
		root = data .. "/" .. legacy, clones = data .. "/" .. legacy .. "/clones",
		from = data .. "/" .. legacy .. "/clones/" .. id, to = data .. "/" .. NAME .. "/clones/" .. id,
		backup = data .. "/" .. NAME .. "/" .. BACKUP .. "/" .. legacy .. "/clones/" .. id,
		desktop = data .. "/applications/app-clone-" .. id .. ".desktop",
	}
end

local function launcher_text(folder) return "#!/bin/sh\nexec 'app' '--dir=" .. folder .. "/profile' \"$@\"\n" end
local function desktop_text(folder) return 'Exec="/bin/sh" "' .. folder .. '/launch.sh" %U\n' end

--- A home of folders and texts, with the effects asked for in order. `refused`
--- names the effects that fail, as they are recorded.
local function fixture(folders, texts)
	local tree = {}
	for _, path in ipairs(folders) do tree[#tree + 1] = path end
	for path in pairs(texts) do tree[#tree + 1] = path end
	local ports, snapshot = MemoryTree.memory_ports(tree)
	local f = { ports = ports, snapshot = snapshot, texts = texts, effects = {}, refused = {} }
	local native = { rename = ports.rename, make_dir = ports.make_dir, remove_empty_dir = ports.remove_empty_dir }
	local function attempt(effect)
		f.effects[#f.effects + 1] = effect
		return not f.refused[effect]
	end
	ports.read = function(path) return texts[path] end
	ports.write = function(path, text)
		if not attempt("write " .. path) then return false end
		assert(ports.exists(path), "only an existing file is rewritten: " .. path)
		texts[path] = text
		return true
	end
	ports.make_dir = function(path) return attempt("make_dir " .. path) and native.make_dir(path) end
	ports.remove_empty_dir = function(path) return attempt("remove " .. path) and native.remove_empty_dir(path) end
	ports.rename = function(from, to)
		if not attempt("rename " .. from .. " " .. to) then return false, "EBUSY" end
		if not ports.exists((to:match("^(.*)/"))) then return false, "ENOENT" end
		local moved, why = native.rename(from, to)
		if not moved then return false, why end
		local relocated = {}
		for path, text in pairs(texts) do
			if path:sub(1, #from + 1) == from .. "/" then relocated[path] = text end
		end
		for path, text in pairs(relocated) do texts[path] = nil; texts[to .. path:sub(#from + 1)] = text end
		return true
	end
	return f
end

--- One clone of the newest former folder, whole unless a text is given.
local function one_clone(data, id, texts)
	local p = clone_paths(data, NEWEST, id)
	texts = texts or { [p.from .. "/launch.sh"] = launcher_text(p.from), [p.desktop] = desktop_text(p.from) }
	return fixture({ p.root .. "/", p.clones .. "/", p.from .. "/", p.from .. "/profile/" }, texts), p
end

--- Moves the clones and returns the complete report.
local function move(f, data, catalogue)
	local report = { moved = {}, backed_up = {}, kept = {}, removed = {} }
	Migration.move_clones(data or "/d", report, f.ports, catalogue or CATALOGUE)
	return report
end

local function report_of(rows)
	return { moved = rows.moved or {}, backed_up = rows.backed_up or {}, kept = rows.kept or {},
		removed = rows.removed or {}, clones_kept = rows.clones_kept or {} }
end





-- =======================================
-- =======================================
-- ======= 1/ A clone that follows =======
-- =======================================
-- =======================================

local function retarget_cases()
	helpers.it("retargets the launcher, moves the folder, then retargets the shortcut", function()
		local f, p = one_clone("/d", "chat")
		helpers.assert_eq(move(f), report_of({ moved = { { from = p.from, to = p.to } }, removed = { p.clones, p.root } }))
		helpers.assert_eq(f.effects, { "write " .. p.from .. "/launch.sh", "make_dir /d/" .. NAME .. "/clones",
			"rename " .. p.from .. " " .. p.to, "write " .. p.desktop, "remove " .. p.clones, "remove " .. p.root })
		helpers.assert_eq(f.texts, { [p.to .. "/launch.sh"] = launcher_text(p.to), [p.desktop] = desktop_text(p.to) })
	end)

	helpers.it("follows a home whose name holds pattern characters", function()
		local data = "/home/a.b-c+1%2/[x]"
		local f, p = one_clone(data, "chat")
		local decoy = "/home/aXb-c+1%2/[x]/" .. NEWEST .. "/clones/chat"
		f.texts[p.from .. "/launch.sh"] = launcher_text(p.from) .. "# " .. decoy .. "\n" .. launcher_text(p.from)
		helpers.assert_eq(move(f, data).moved, { { from = p.from, to = p.to } })
		helpers.assert_eq(f.texts[p.to .. "/launch.sh"], launcher_text(p.to) .. "# " .. decoy .. "\n" .. launcher_text(p.to))
		helpers.assert_eq(f.texts[p.desktop], desktop_text(p.to))
	end)

	helpers.it("takes no other folder for the old one", function()
		-- A dot of the home folder is a dot, never any character.
		local f, p = one_clone("/home/a.b", "chat")
		local decoy = "/home/aXb/" .. NEWEST .. "/clones/chat"
		local others = decoy .. "/ '" .. decoy .. "' \"" .. decoy .. "\"\n"
		f.texts[p.from .. "/launch.sh"] = p.from .. "\n" .. others
		helpers.assert_eq(move(f, "/home/a.b").moved, { { from = p.from, to = p.to } })
		helpers.assert_eq(f.texts[p.to .. "/launch.sh"], p.to .. "\n" .. others, "named from its first byte")

		-- What is left names the clone x2, another folder than the clone x.
		p = clone_paths("/x", NEWEST, "x")
		local text = p.from .. p.from:sub(3) .. "2/profile"
		f = one_clone("/x", "x", { [p.from .. "/launch.sh"] = text })
		helpers.assert_eq(move(f, "/x").moved, { { from = p.from, to = p.to } })
		helpers.assert_eq(f.texts, { [p.to .. "/launch.sh"] = p.to .. p.from:sub(3) .. "2/profile" })
	end)

	helpers.it("moves a clone missing its launcher, its shortcut or both", function()
		local p = clone_paths("/d", NEWEST, "chat")
		local rename = "rename " .. p.from .. " " .. p.to
		local parent, tail = "make_dir /d/" .. NAME .. "/clones", { "remove " .. p.clones, "remove " .. p.root }
		local f = one_clone("/d", "chat", {})
		helpers.assert_eq(move(f), report_of({ moved = { { from = p.from, to = p.to } }, removed = { p.clones, p.root } }))
		helpers.assert_eq(f.effects, { parent, rename, tail[1], tail[2] })

		f = one_clone("/d", "chat", { [p.from .. "/launch.sh"] = launcher_text(p.from) })
		helpers.assert_eq(move(f).moved, { { from = p.from, to = p.to } })
		helpers.assert_eq(f.effects, { "write " .. p.from .. "/launch.sh", parent, rename, tail[1], tail[2] })
		helpers.assert_eq(f.texts, { [p.to .. "/launch.sh"] = launcher_text(p.to) })

		f = one_clone("/d", "chat", { [p.desktop] = desktop_text(p.from) })
		helpers.assert_eq(move(f).moved, { { from = p.from, to = p.to } })
		helpers.assert_eq(f.effects, { parent, rename, "write " .. p.desktop, tail[1], tail[2] })
		helpers.assert_eq(f.texts, { [p.desktop] = desktop_text(p.to) })
	end)
end

local function catalogue_cases()
	helpers.it("moves every clone of every former folder, newest folder first, in name order", function()
		local new_a, new_b, old_c = clone_paths("/d", NEWEST, "a"), clone_paths("/d", NEWEST, "b"), clone_paths("/d", OLDER, "c")
		local f = fixture({ new_b.clones .. "/", new_b.from .. "/", new_a.from .. "/", old_c.from .. "/x", new_a.root .. "/data" }, {})
		local list = f.ports.list
		f.ports.list = function(dir)
			local names = list(dir)
			if names and #names == 2 then return { names[2], names[1] } end
			return names
		end
		helpers.assert_eq(move(f), report_of({
			moved = { { from = new_a.from, to = new_a.to }, { from = new_b.from, to = new_b.to }, { from = old_c.from, to = old_c.to } },
			removed = { new_a.clones } }), "a former folder still holding data stays")
	end)

	helpers.it("uses the shared App Cloner catalogue by default", function()
		local folder = require("apps.cloner_core").load_families().profile_folder
		local from = "/d/" .. NEWEST .. "/" .. folder .. "/x"
		local f = fixture({ from .. "/" }, {})
		local report = { moved = {}, backed_up = {}, kept = {}, removed = {}, clones_kept = { { from = "/e", shortcut = "/s" } } }
		Migration.move_clones("/d", report, f.ports)
		helpers.assert_eq(report.moved, { { from = from, to = "/d/" .. NAME .. "/" .. folder .. "/x" } })
		helpers.assert_eq(report.clones_kept, { { from = "/e", shortcut = "/s" } }, "earlier rows stay")
		helpers.assert_eq(Migration.cloner_profile_folder(), folder)
		helpers.assert_eq(Migration.cloner_profile_folder(CATALOGUE), "clones")
		for _, catalogue in ipairs({ {}, { profile_folder = "" }, { profile_folder = 5 } }) do
			local ok, err = pcall(Migration.cloner_profile_folder, catalogue)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "the App Cloner catalogue names no profile folder")
		end
	end)

	helpers.it("does nothing without a former clone folder", function()
		local f = fixture({ "/d/" .. NEWEST .. "/", "/d/" .. NAME .. "/clones/x" }, {})
		helpers.assert_eq(move(f), report_of({}))
		helpers.assert_eq(f.effects, {})
	end)
end

helpers.describe("legacy clones: a clone that follows", function()
	retarget_cases()
	catalogue_cases()
end)





-- =====================================
-- =====================================
-- ======= 2/ A clone that stays =======
-- =====================================
-- =====================================

--- Refuses one effect on a whole clone and checks that all of it stays.
local function stays(refused, effects, rows)
	local f, p = one_clone("/d", "chat")
	local before = { [p.from .. "/launch.sh"] = launcher_text(p.from), [p.desktop] = desktop_text(p.from) }
	local tree = f.snapshot()
	f.refused[refused(p)] = true
	helpers.assert_eq(move(f), report_of(rows(p)))
	helpers.assert_eq(f.effects, effects(p))
	helpers.assert_eq(f.texts, before, "the texts are the ones the shortcut had")
	for _, path in ipairs(tree) do helpers.assert_true(f.ports.exists((path:gsub("/$", ""))), path .. " is still there") end
	helpers.assert_eq(f.ports.exists(p.to), false)
end

local function refused_effect_cases()
	helpers.it("changes nothing when the launcher cannot be rewritten", function()
		stays(function(p) return "write " .. p.from .. "/launch.sh" end,
			function(p) return { "write " .. p.from .. "/launch.sh" } end,
			function(p) return { clones_kept = { { from = p.from, shortcut = p.from .. "/launch.sh" } } } end)
	end)

	helpers.it("restores the launcher when the new parent cannot be created", function()
		stays(function() return "make_dir /d/" .. NAME .. "/clones" end,
			function(p) return { "write " .. p.from .. "/launch.sh", "make_dir /d/" .. NAME .. "/clones",
				"write " .. p.from .. "/launch.sh" } end,
			function(p) return { kept = { { from = p.from, to = p.to, reason = "parent_unavailable" } } } end)
	end)

	helpers.it("restores the launcher when the folder cannot move", function()
		stays(function(p) return "rename " .. p.from .. " " .. p.to end,
			function(p) return { "write " .. p.from .. "/launch.sh", "make_dir /d/" .. NAME .. "/clones",
				"rename " .. p.from .. " " .. p.to, "write " .. p.from .. "/launch.sh" } end,
			function(p) return { kept = { { from = p.from, to = p.to, reason = "rename_failed", detail = "EBUSY" } } } end)
	end)

	helpers.it("brings the folder and its launcher back when the shortcut cannot follow", function()
		stays(function(p) return "write " .. p.desktop end,
			function(p) return { "write " .. p.from .. "/launch.sh", "make_dir /d/" .. NAME .. "/clones",
				"rename " .. p.from .. " " .. p.to, "write " .. p.desktop, "rename " .. p.to .. " " .. p.from,
				"write " .. p.from .. "/launch.sh" } end,
			function(p) return { clones_kept = { { from = p.from, shortcut = p.desktop } } } end)
	end)

	helpers.it("writes no launcher for a clone that has none, whatever is refused", function()
		local p = clone_paths("/d", NEWEST, "chat")
		local parent, rename = "make_dir /d/" .. NAME .. "/clones", "rename " .. p.from .. " " .. p.to
		local cases = {
			{ parent, { parent } }, { rename, { parent, rename } },
			{ "write " .. p.desktop, { parent, rename, "write " .. p.desktop, "rename " .. p.to .. " " .. p.from } },
		}
		for _, case in ipairs(cases) do
			local f = one_clone("/d", "chat", { [p.desktop] = desktop_text(p.from) })
			f.refused[case[1]] = true
			helpers.assert_eq(move(f).moved, {}, case[1])
			helpers.assert_eq(f.effects, case[2])
			helpers.assert_eq(f.texts, { [p.desktop] = desktop_text(p.from) })
			helpers.assert_eq(f.ports.exists(p.from .. "/profile"), true)
		end
	end)
end

local function unfollowable_cases()
	helpers.it("names the text it cannot follow, before touching anything", function()
		-- A quote in the home folder is spelled '\'' inside the launcher's shell
		-- words: the plain folder never appears in it.
		local data = "/home/o'neil"
		local p = clone_paths(data, NEWEST, "chat")
		local escaped = launcher_text((p.from:gsub("'", "'\\''")))
		local lost = { from = p.from, shortcut = p.desktop }
		local cases = {
			{ escaped, desktop_text(p.from), { from = p.from, shortcut = p.from .. "/launch.sh" } },
			{ launcher_text(p.from), "Exec=elsewhere\n", lost },
			{ escaped, "Exec=elsewhere\n", lost },
			{ escaped, nil, { from = p.from, shortcut = p.from .. "/launch.sh" } },
		}
		for index, case in ipairs(cases) do
			local f = one_clone(data, "chat", { [p.from .. "/launch.sh"] = case[1], [p.desktop] = case[2] })
			helpers.assert_eq(move(f, data), report_of({ clones_kept = { case[3] } }), "case " .. index)
			helpers.assert_eq(f.effects, {}, "case " .. index)
			helpers.assert_eq(f.texts, { [p.from .. "/launch.sh"] = case[1], [p.desktop] = case[2] })
		end
	end)

	helpers.it("refuses a text that would still name the old folder", function()
		-- Below /x, the clone x of /x can hold a path that ends one old folder
		-- and starts another: replacing the first reveals the second.
		local p = clone_paths("/x", NEWEST, "x")
		local doubled = p.from .. p.from:sub(3)
		for _, text in ipairs({ doubled .. "/profile", "'" .. doubled .. "'", '"' .. doubled .. '"' }) do
			local f = one_clone("/x", "x", { [p.from .. "/launch.sh"] = text })
			helpers.assert_eq(move(f, "/x"),
				report_of({ clones_kept = { { from = p.from, shortcut = p.from .. "/launch.sh" } } }), text)
			helpers.assert_eq(f.effects, {}, text)
		end
	end)

	helpers.it("reports a clone folder it cannot list and removes nothing", function()
		local f, p = one_clone("/d", "chat")
		f.ports.list = function() return nil, "EACCES: permission denied" end
		helpers.assert_eq(move(f), report_of({ kept = { { from = p.clones, to = "/d/" .. NAME, reason = "list_failed",
			detail = "EACCES: permission denied" } } }))
		helpers.assert_eq(f.effects, {})
	end)

	helpers.it("reports as removed only the folders that went", function()
		local f, p = one_clone("/d", "chat")
		f.refused["remove " .. p.root] = true
		helpers.assert_eq(move(f).removed, { p.clones })
		f, p = one_clone("/d", "chat")
		f.refused["remove " .. p.clones] = true
		helpers.assert_eq(move(f).removed, {})
	end)
end

helpers.describe("legacy clones: a clone that stays", function()
	refused_effect_cases()
	unfollowable_cases()
end)





-- ================================
-- ================================
-- ======= 3/ A taken place =======
-- ================================
-- ================================

helpers.describe("legacy clones: a taken place", function()
	--- An older clone whose place a newer one holds, with its shortcut.
	local function clash(extra)
		local p = clone_paths("/d", NEWEST, "chat")
		local folders = { p.root .. "/", p.clones .. "/", p.from .. "/", p.to .. "/newer" }
		for _, path in ipairs(extra or {}) do folders[#folders + 1] = path end
		return fixture(folders, { [p.from .. "/launch.sh"] = launcher_text(p.from), [p.desktop] = desktop_text(p.to) }), p
	end
	local parent = "make_dir /d/" .. NAME .. "/" .. BACKUP .. "/" .. NEWEST .. "/clones"

	helpers.it("sends the older clone to the backup and leaves the newer shortcut alone", function()
		local f, p = clash()
		helpers.assert_eq(move(f), report_of({ backed_up = { { from = p.from, to = p.backup, taken = p.to } },
			removed = { p.clones, p.root } }))
		helpers.assert_eq(f.effects, { parent, "rename " .. p.from .. " " .. p.backup, "remove " .. p.clones, "remove " .. p.root })
		helpers.assert_eq(f.texts, { [p.backup .. "/launch.sh"] = launcher_text(p.from), [p.desktop] = desktop_text(p.to) })
		helpers.assert_eq(f.ports.list(p.to), { "newer" })
	end)

	helpers.it("never replaces a clone already in the backup", function()
		local slot = clone_paths("/d", NEWEST, "chat").backup .. "/first"
		local f, p = clash({ slot })
		helpers.assert_eq(move(f), report_of({ kept = { { from = p.from, to = p.backup, reason = "backup_exists" } } }))
		helpers.assert_eq(f.effects, {})
		helpers.assert_eq(f.ports.list(p.backup), { "first" })
		helpers.assert_eq(f.texts[p.from .. "/launch.sh"], launcher_text(p.from))
	end)

	helpers.it("keeps the older clone when the backup folder cannot be created", function()
		local f, p = clash()
		f.refused[parent] = true
		local report = move(f)
		helpers.assert_eq({ report.kept[1].from, report.kept[1].to, #report.kept }, { p.from, p.backup, 1 })
		helpers.assert_eq({ report.backed_up, report.moved, report.removed }, { {}, {}, {} })
		helpers.assert_eq(f.effects, { parent }, "no rename is tried")
	end)

	helpers.it("keeps the older clone when its rename is refused, with the system's reason", function()
		local f, p = clash()
		f.refused["rename " .. p.from .. " " .. p.backup] = true
		helpers.assert_eq(move(f),
			report_of({ kept = { { from = p.from, to = p.backup, reason = "rename_failed", detail = "EBUSY" } } }))
		helpers.assert_eq(f.texts[p.from .. "/launch.sh"], launcher_text(p.from))
	end)
end)
