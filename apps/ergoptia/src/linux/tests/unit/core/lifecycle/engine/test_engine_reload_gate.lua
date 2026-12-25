--- tests/unit/core/lifecycle/engine/test_engine_reload_gate.lua

--- ==============================================================================
--- MODULE: Reload Safety Gate Exact Contract
--- DESCRIPTION:
--- Pins the settle windows, every Git marker, the git-directory resolution over
--- normal and linked checkouts, the hold transitions and their log lines.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The raised message without its position prefix.
local function message_of(err) return (tostring(err):gsub("^.-:%d+: ", "")) end
local Gate = require("core.lifecycle.engine.reload.gate")

--- A filesystem holding the given regular files, path -> content.
local function fs_of(files)
	local seen = { exists = {}, read = {} }
	return {
		exists = function(path) seen.exists[#seen.exists + 1] = path; return files[path] ~= nil end,
		read = function(path) seen.read[#seen.read + 1] = path; return files[path] end,
	}, seen
end

local function logger()
	local calls = {}
	local log = {}
	for _, level in ipairs({ "start", "success", "warn", "debug", "info", "error" }) do
		log[level] = function(tag, format, ...)
			calls[#calls + 1] = { level, tag, string.format(format, ...) }
		end
	end
	return log, calls
end

helpers.describe("reload gate settle windows (engine-reload-gate)", function()
	helpers.it("pins the tunables", function()
		helpers.assert_eq(Gate.EDIT_SETTLE_SEC, 0.5)
		helpers.assert_eq(Gate.BULK_SETTLE_SEC, 3.0)
		helpers.assert_eq(Gate.BULK_THRESHOLD, 3)
		helpers.assert_eq(Gate.SETTLE_EPSILON_SEC, 0.1)
		helpers.assert_eq(Gate.GIT_HOLD_REPORT_SEC, 60)
	end)

	helpers.it("needs the long window only above three distinct files", function()
		for _, count in ipairs({ 0, 1, 3 }) do helpers.assert_eq(Gate.required_settle_sec(count), 0.5) end
		for _, count in ipairs({ 4, 100, "9" }) do helpers.assert_eq(Gate.required_settle_sec(count), 3.0) end
		helpers.assert_eq(Gate.required_settle_sec(nil), 0.5)
		helpers.assert_eq(Gate.required_settle_sec("many"), 0.5)
	end)

	helpers.it("settles at the window minus the jitter tolerance", function()
		helpers.assert_eq(Gate.is_settled(0.5 - 0.1, 1), true)
		helpers.assert_eq(Gate.is_settled(0.39, 1), false)
		helpers.assert_eq(Gate.is_settled(0.45, 1), true)
		helpers.assert_eq(Gate.is_settled(3.0 - 0.1, 4), true)
		helpers.assert_eq(Gate.is_settled(2.89, 4), false)
		helpers.assert_eq(Gate.is_settled("1", 1), true)
		helpers.assert_eq(Gate.is_settled(nil, 1), false)
		helpers.assert_eq(Gate.is_settled("soon", 1), false)
	end)
end)

helpers.describe("reload gate git detection (engine-reload-gate)", function()
	helpers.it("holds on each marker and rebase probe of the repository", function()
		for _, marker in ipairs({ "index.lock", "MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD",
				"rebase-merge/head-name", "rebase-apply/head-name" }) do
			local fs = fs_of({ ["/repo/.git/HEAD"] = "ref", ["/repo/.git/" .. marker] = "" })
			helpers.assert_eq(Gate.git_operation_in_progress(fs, "/repo/a/b"), true, marker)
		end
		local idle = fs_of({ ["/repo/.git/HEAD"] = "ref" })
		helpers.assert_eq(Gate.git_operation_in_progress(idle, "/repo"), false)
	end)

	helpers.it("answers false and nil outside a repository or without a filesystem", function()
		local none = fs_of({ ["/repo/.git/index.lock"] = "" })
		helpers.assert_eq(Gate.git_operation_in_progress(none, "/repo/a"), false, "no HEAD, no repository")
		helpers.assert_nil(Gate.git_dir(none, "/repo/a"))
		for _, broken in ipairs({ false, "fs", {}, { exists = 1 } }) do
			local value = broken or nil
			helpers.assert_eq(Gate.git_operation_in_progress(value, "/repo"), false)
			helpers.assert_nil(Gate.git_dir(value, "/repo"))
		end
		local fs, seen = fs_of({})
		for _, start in ipairs({ "", 5, false }) do
			helpers.assert_nil(Gate.git_dir(fs, start))
			helpers.assert_eq(Gate.git_operation_in_progress(fs, start), false)
		end
		helpers.assert_nil(Gate.git_dir(fs, nil))
		helpers.assert_eq(#seen.exists + #seen.read, 0, "an unusable start is never probed")
	end)

	helpers.it("resolves the nearest checkout walking upward", function()
		local fs = fs_of({ ["/a/.git/HEAD"] = "outer", ["/a/b/.git/HEAD"] = "inner" })
		helpers.assert_eq(Gate.git_dir(fs, "/a/b/c/d"), "/a/b/.git")
		helpers.assert_eq(Gate.git_dir(fs, "/a/x///"), "/a/.git")
		local _, seen = fs, nil
		local probe
		probe, seen = fs_of({})
		helpers.assert_nil(Gate.git_dir(probe, "/a/b/"))
		helpers.assert_eq(seen.exists, { "/a/b/.git/HEAD", "/a/.git/HEAD" }, "the walk ends below the root")
	end)

	helpers.it("probes nothing for the filesystem root and always answers one value", function()
		local fs, seen = fs_of({ ["/.git/HEAD"] = "ref" })
		helpers.assert_nil(Gate.git_dir(fs, "/"))
		helpers.assert_eq(#seen.exists, 0)
		helpers.assert_eq(select("#", Gate.git_dir(fs, "/a/b")), 1)
	end)

	helpers.it("works with a filesystem that cannot read", function()
		local files = { ["/r/.git/HEAD"] = true }
		local fs = { exists = function(path) return files[path] == true end }
		helpers.assert_eq(Gate.git_dir(fs, "/r/sub"), "/r/.git")
	end)

	helpers.it("follows a linked worktree pointer, relative or absolute", function()
		local absolute = fs_of({ ["/w/.git"] = "gitdir: /repo/.git/worktrees/w/  \n",
			["/repo/.git/worktrees/w/index.lock"] = "" })
		helpers.assert_eq(Gate.git_dir(absolute, "/w/sub"), "/repo/.git/worktrees/w")
		helpers.assert_eq(Gate.git_operation_in_progress(absolute, "/w/sub"), true)
		local relative = fs_of({ ["/w/.git"] = "gitdir:../repo/.git/modules/w\n" })
		helpers.assert_eq(Gate.git_dir(relative, "/w"), "/w/../repo/.git/modules/w")
	end)

	helpers.it("ignores a .git that is no pointer and keeps walking", function()
		for _, content in ipairs({ "gitdir:   \n", "not a pointer", "x gitdir: /elsewhere", 7 }) do
			local fs = fs_of({ ["/r/s/.git"] = content, ["/r/.git/HEAD"] = "ref" })
			helpers.assert_eq(Gate.git_dir(fs, "/r/s"), "/r/.git", tostring(content))
		end
	end)

	helpers.it("walks at most forty directories", function()
		local function nested(levels) return "/repo" .. string.rep("/d", levels) end
		local fs = fs_of({ ["/repo/.git/HEAD"] = "ref" })
		helpers.assert_eq(Gate.git_dir(fs, nested(39)), "/repo/.git")
		helpers.assert_nil(Gate.git_dir(fs, nested(40)))
	end)
end)

helpers.describe("reload gate git hold (engine-reload-gate)", function()
	helpers.it("steps through start, held, one report, held and end", function()
		local hold = {}
		helpers.assert_eq({ Gate.step_git_hold(hold, true, 100) }, { "start", 0 })
		helpers.assert_eq({ Gate.step_git_hold(hold, true, 101) }, { "held", 1 })
		helpers.assert_eq({ Gate.step_git_hold(hold, true, 159) }, { "held", 59 })
		helpers.assert_eq({ Gate.step_git_hold(hold, true, 160) }, { "report", 60 })
		helpers.assert_eq({ Gate.step_git_hold(hold, true, 300) }, { "held", 200 })
		helpers.assert_eq({ Gate.step_git_hold(hold, false, 307) }, { "end", 207 })
		helpers.assert_eq(hold, { reported = false })
		helpers.assert_eq({ Gate.step_git_hold(hold, false, 400) }, { "clear", 0 })
		helpers.assert_eq({ Gate.step_git_hold(hold, true, 500) }, { "start", 0 })
		helpers.assert_eq({ Gate.step_git_hold(hold, true, 570) }, { "report", 70 }, "a new episode reports again")
	end)

	helpers.it("requires the hold record and a numeric clock", function()
		local ok, err = pcall(Gate.step_git_hold, nil, true, 1)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(message_of(err), "step_git_hold needs the caller's hold record")
		ok, err = pcall(Gate.step_git_hold, {}, false, "1")
		helpers.assert_eq(ok, false)
		helpers.assert_eq(message_of(err), "step_git_hold needs a numeric clock")
	end)

	helpers.it("logs each transition at its own level", function()
		local log, calls = logger()
		Gate.log_git_hold(log, "watch", "start", 0, "/r")
		Gate.log_git_hold(log, "watch", "report", 61, "/r")
		Gate.log_git_hold(log, "watch", "held", 62, "/r")
		Gate.log_git_hold(log, "watch", "end", 63, "/r")
		helpers.assert_eq(calls, {
			{ "start", "watch", "Holding the reload while a Git operation rewrites '/r'…" },
			{ "warn", "watch", "A Git operation has held the reload for 61 s in '/r'; a stale lock blocks it until removed." },
			{ "debug", "watch", "Reload held (Git operation in progress for 62 s) on '/r'." },
			{ "success", "watch", "The Git operation ended after 63 s in '/r'; the reload waits for the tree to settle." },
		})
		local ok, err = pcall(Gate.log_git_hold, log, "watch", "clear", 0, "/r")
		helpers.assert_eq(ok, false)
		helpers.assert_eq(message_of(err), "log_git_hold: unexpected Git hold event clear")
		helpers.assert_eq(#calls, 4)
	end)
end)
