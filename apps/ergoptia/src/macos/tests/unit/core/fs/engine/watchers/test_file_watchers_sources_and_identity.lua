--- tests/unit/core/fs/engine/watchers/test_file_watchers_sources_and_identity.lua

--- ==============================================================================
--- MODULE: File Watcher Sources and Path Identity
--- DESCRIPTION:
--- Which changed paths each watcher treats as a source edit, which ones it leaves
--- out (files the driver writes, runtime folders, temporary files), and how a
--- path is identified when it is a link, was removed, or cannot be resolved.
---
--- WHY: a path wrongly excluded silences auto-reload for one file with no error
--- anywhere; a path wrongly admitted reloads the driver on its own writes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.file_watcher_self_write_fixture")

local HOT, PERSONAL, BASE = "/cfg/hot", "/cfg/mine", "/app/base/"





-- ===============================
-- ===============================
-- ======= 1/ Source World =======
-- ===============================
-- ===============================

--- Starts the real watchers over a modelled disk.
--- @param context table Start context; the three roots have defaults.
--- @param disk table|nil { missing = set, links = map, refuse = set, status = map }.
--- @param body function Receives the world.
local function with_world(context, disk, body)
	disk = disk or {}
	local missing, links = disk.missing or {}, disk.links or {}
	local refuse, status = disk.refuse or {}, disk.status or {}
	local world = { watch = {}, paths = {}, resolved = {}, stats = {}, warns = {}, errors = {}, arms = 0 }
	local logger = helpers.make_logger_stub()
	logger.warn = function(_, format, ...) world.warns[#world.warns + 1] = string.format(format, ...) end
	logger.error = function(_, format, ...) world.errors[#world.errors + 1] = string.format(format, ...) end
	Fixture.with_watchers(function(fixture)
		hs.pathwatcher.new = function(path, callback)
			world.paths[#world.paths + 1], world.watch[path] = path, callback
			return { start = function(self) return self end, stop = function() end }
		end
		hs.timer.doAfter = function(_, callback)
			world.arms, world.fire = world.arms + 1, callback
			return { stop = function() end }
		end
		hs.fs.pathToAbsolute = function(path)
			world.resolved[#world.resolved + 1] = path
			if refuse[path] then error(refuse[path]) end
			if missing[path] then return nil end
			if links[path] ~= nil then return links[path] end
			return path
		end
		require("core.fs.adapters.file_system").path_status = function(path)
			world.stats[#world.stats + 1] = path
			if status[path] then return status[path], "detail" end
			return "absent"
		end
		require("core.ui.engine.notifications").notify = function(title, message, level)
			world.notice = { title, message, level }
			return true
		end
		local start_context = { hotstrings_dir = HOT, base_dir = BASE, personal_hotstrings_dir = PERSONAL }
		for key, value in pairs(context) do start_context[key] = value end
		_G.script_watchers = nil
		helpers.assert_eq(require("core.fs.engine.file_watchers").start(start_context), true)
		-- Past the boot window, so every admitted change arms the debounce.
		fixture.set_clock(500)
		world.start_resolved, world.resolved, world.stats, world.warns = world.resolved, {}, {}, {}
		--- Reports whether a batch delivered to one watcher asks for a reload.
		function world.admits(root, batch)
			local before = world.arms
			world.watch[root](type(batch) == "table" and batch or { batch })
			return world.arms - before == 1
		end
		--- Settles the pending burst and returns the notification it shows.
		function world.reload_notice()
			fixture.set_clock(1000)
			world.fire()
			return world.notice
		end
		body(world)
	end, { logger = logger })
end





-- =====================================
-- =====================================
-- ======= 2/ What Is a Source =========
-- =====================================
-- =====================================

helpers.describe("file watcher source filters", function()
	local HOTSTRING_CASES = {
		{ "/francais.toml", true }, { "/deep/er/a.toml", true }, { "/fr_index.json", true }, { "/x.local_ahk_path", true },
		{ "/a.toml.bak", false }, { "/atoml", false }, { "/index.json", false }, { "/fr_index.json.tmp", false },
		{ "/fr_indexxjson", false }, { "/x.local_ahk_path2", false }, { "/xlocal_ahk_path", false },
		{ "/script.lua", false }, { "/.DS_Store", false },
	}
	for _, root in ipairs({ HOT, PERSONAL }) do
		helpers.it("admits only hotstring files under " .. root, function()
			with_world({}, nil, function(world)
				for _, case in ipairs(HOTSTRING_CASES) do
					helpers.assert_eq(world.admits(root, root .. case[1]), case[2], case[1])
				end
				helpers.assert_eq(world.admits(root, {}), false, "an empty batch")
				helpers.assert_eq(world.admits(root, { root .. "/.DS_Store", root .. "/a.toml" }), true, "a mixed batch")
				helpers.assert_eq(world.reload_notice(), { "init.reload_title", "init.reload_hotstrings", "info" })
			end)
		end)
	end

	helpers.it("leaves temporary files out of the personal tree only", function()
		with_world({}, nil, function(world)
			helpers.assert_eq(world.admits(PERSONAL, "/tmp/a.toml"), false)
			helpers.assert_eq(world.admits(PERSONAL, "/private/tmp/a.toml"), true)
			helpers.assert_eq(world.admits(HOT, "/tmp/a.toml"), true)
		end)
	end)

	for _, root in ipairs({ BASE, "/clone/_shared" }) do
		helpers.it("admits only Lua sources under " .. root, function()
			with_world({ shared_source_dir = "/clone/_shared" }, nil, function(world)
				for _, case in ipairs({
					{ "/x/a.lua", true }, { "/x/tmp/a.lua", true }, { "/x/a.luac", false }, { "/x/alua", false },
					{ "/x/a.toml", false }, { "/x/a.html", false }, { "/tmp/a.lua", false },
					{ "/x/hs_hf_token_1.lua", false }, { "/x/hs_hf_login_1.lua", false },
				}) do
					helpers.assert_eq(world.admits(root, case[1]), case[2], case[1])
				end
				helpers.assert_eq(world.admits(root, { "/tmp/a.lua", "/x/b.lua" }), true)
				helpers.assert_eq(world.reload_notice(), { "init.reload_title", "init.reload_script", "info" })
			end)
		end)
	end

	helpers.it("leaves runtime folders out of every watcher, not their neighbours", function()
		with_world({
			ignored_dirs = { "/app/base/cache/", "/cfg/run" }, personal_info_path = "/info/me.toml",
		}, { links = { ["/info/me.toml"] = "/cfg/run/me.toml" } }, function(world)
			for _, root in ipairs({ HOT, PERSONAL }) do
				helpers.assert_eq(world.admits(root, "/cfg/run/a.toml"), false)
				helpers.assert_eq(world.admits(root, "/cfg/run/deep/a.toml"), false)
				helpers.assert_eq(world.admits(root, "/cfg/run2/a.toml"), true)
			end
			helpers.assert_eq(world.admits(BASE, "/app/base/cache/a.lua"), false)
			helpers.assert_eq(world.admits(BASE, "/app/base/cached.lua"), true)
			helpers.assert_eq(world.admits("/info/me.toml", "/info/me.toml"), false)
		end)
	end)

	helpers.it("leaves self-written files out of both hotstring watchers", function()
		with_world({ self_written_files = { "/cfg/hot/config.toml", "/cfg/link.toml" } },
			{ links = { ["/cfg/link.toml"] = "/cfg/real.toml" } }, function(world)
				for _, root in ipairs({ HOT, PERSONAL }) do
					helpers.assert_eq(world.admits(root, "/cfg/hot/config.toml"), false)
					helpers.assert_eq(world.admits(root, "/cfg/real.toml"), false)
					helpers.assert_eq(world.admits(root, "/cfg/hot/other.toml"), true)
				end
			end)
	end)

	helpers.it("resolves nothing when no path is excluded", function()
		with_world({}, nil, function(world)
			helpers.assert_eq(world.admits(HOT, "/cfg/hot/a.toml"), true)
			helpers.assert_eq(world.admits(BASE, "/app/base/a.lua"), true)
			helpers.assert_eq(world.resolved, {}, "a file burst costs no native lookup")
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Path Identity =========
-- ==================================
-- ==================================

helpers.describe("file watcher path identity", function()
	helpers.it("ignores exclusions that are not paths", function()
		with_world({ self_written_files = { "", 7, "/cfg/own.toml///" }, ignored_dirs = { "", true, "/cfg/run//" } },
			nil, function(world)
				helpers.assert_eq(world.start_resolved, { "/cfg/own.toml", "/cfg/run" })
				helpers.assert_eq(world.admits(HOT, "/cfg/own.toml"), false)
				helpers.assert_eq(world.admits(HOT, "/cfg/run/a.toml"), false)
				helpers.assert_eq(world.admits(HOT, "/cfg/a.toml"), true)
			end)
	end)

	helpers.it("covers the whole disk when the disk root is excluded", function()
		with_world({ ignored_dirs = { "/" } }, nil, function(world)
			helpers.assert_eq(world.admits(HOT, "/cfg/hot/a.toml"), false)
			helpers.assert_eq(world.admits(BASE, "/app/base/a.lua"), false)
		end)
	end)

	helpers.it("resolves each path of a batch once", function()
		with_world({ self_written_files = { "/cfg/own.toml" }, ignored_dirs = { "/cfg/run" } }, nil, function(world)
			world.admits(HOT, { "/cfg/a.toml", "/cfg/b.toml", "/cfg/a.toml" })
			helpers.assert_eq(world.resolved, { "/cfg/a.toml", "/cfg/b.toml" })
		end)
	end)

	helpers.it("proves only the first missing component of a removed tree", function()
		local gone = { ["/cfg/gone"] = true, ["/cfg/gone/a"] = true, ["/cfg/x.toml"] = true, ["/cfg/y.toml"] = true,
			["/cfg/gone/a/x.toml"] = true, ["/cfg/gone/a/y.toml"] = true }
		with_world({ ignored_dirs = { "/real/gone" } }, { missing = gone, links = { ["/cfg"] = "/real" } }, function(world)
			helpers.assert_eq(world.admits(HOT, { "/cfg/gone/a/x.toml", "/cfg/gone/a/y.toml" }), false,
				"the removed files keep the identity of their linked parent")
			helpers.assert_eq(world.resolved, { "/cfg/gone/a/x.toml", "/cfg/gone/a", "/cfg/gone", "/cfg", "/cfg/gone/a/y.toml" })
			helpers.assert_eq(world.stats, { "/cfg/gone" })
			world.stats = {}
			helpers.assert_eq(world.admits(HOT, { "/cfg/x.toml", "/cfg/y.toml" }), true)
			helpers.assert_eq(world.stats, { "/cfg/x.toml", "/cfg/y.toml" }, "each child of a live folder is proved")
			helpers.assert_eq(world.warns, {})
		end)
	end)

	helpers.it("recognises a self-written file created after startup", function()
		local missing = { ["/own.toml"] = true, ["/cfg/late.toml"] = true }
		with_world({ self_written_files = { "/own.toml", "/cfg/late.toml" } }, { missing = missing }, function(world)
			missing["/own.toml"], missing["/cfg/late.toml"] = nil, nil
			helpers.assert_eq(world.admits(HOT, "/own.toml"), false, "a file at the root of the disk")
			helpers.assert_eq(world.admits(HOT, "/cfg/late.toml"), false)
		end)
	end)

	helpers.it("strips the separators a native resolution ends with", function()
		with_world({ self_written_files = { "/cfg/own.toml" }, ignored_dirs = { "/cfg/run" } },
			{ links = { ["/cfg/run"] = "/real/run//", ["/cfg/b.toml"] = "/cfg/own.toml/" } }, function(world)
				helpers.assert_eq(world.admits(HOT, "/real/run/a.toml"), false)
				helpers.assert_eq(world.admits(HOT, "/cfg/b.toml"), false)
			end)
	end)
end)

helpers.describe("file watcher unproved identity", function()
	for _, case in ipairs({
		{ "the native lookup raises", { refuse = { ["/cfg/own.toml"] = "denied" } } },
		{ "the native lookup answers an empty path", { links = { ["/cfg/own.toml"] = "" } } },
		{ "the native lookup answers a non-string", { links = { ["/cfg/own.toml"] = false } } },
		{ "the path exists but does not resolve",
			{ missing = { ["/cfg/own.toml"] = true }, status = { ["/cfg/own.toml"] = "present" } } },
		{ "its status cannot be read",
			{ missing = { ["/cfg/own.toml"] = true }, status = { ["/cfg/own.toml"] = "error" } } },
		{ "its parent is unproved", { missing = { ["/cfg/own.toml"] = true }, refuse = { ["/cfg"] = "denied" } } },
		{ "not even the disk root resolves",
			{ missing = { ["/cfg/own.toml"] = true, ["/cfg"] = true, ["/"] = true } } },
	}) do
		helpers.it("reloads rather than excluding a path when " .. case[1], function()
			with_world({ self_written_files = { "/cfg/own.toml", "/keep.toml" }, ignored_dirs = { "/run" } },
				case[2], function(world)
					helpers.assert_eq(world.admits(HOT, "/cfg/own.toml"), true)
					helpers.assert_eq(#world.warns, 1, "one refused identity is reported once per batch")
				end)
			with_world({ ignored_dirs = { "/run" } }, case[2], function(world)
				helpers.assert_eq(world.admits(HOT, "/cfg/own.toml"), true, "the runtime check alone")
			end)
		end)
	end

	helpers.it("reports a relative path it cannot identify", function()
		with_world({ self_written_files = { "/keep.toml" }, ignored_dirs = { "/run" } },
			{ missing = { ["loose.toml"] = true } }, function(world)
				helpers.assert_eq(world.admits(HOT, "loose.toml"), true)
				helpers.assert_eq(#world.warns, 1)
				helpers.assert_eq(world.stats, {})
			end)
		with_world({ ignored_dirs = { "/run" } }, { missing = { ["loose.toml"] = true } }, function(world)
			helpers.assert_eq(world.admits(HOT, "loose.toml"), true)
		end)
	end)
end)





-- ========================================
-- ========================================
-- ======= 4/ Personal Information ========
-- ========================================
-- ========================================

helpers.describe("file watcher personal information coverage", function()
	local INFO = "/cfg/info.toml"
	for _, case in ipairs({
		{ "outside both trees", {}, nil, true },
		{ "under the hotstrings tree", { hotstrings_dir = "/cfg" }, nil, false },
		{ "under the personal tree", { personal_hotstrings_dir = "/cfg//" }, nil, false },
		{ "beside a folder whose name it extends", { hotstrings_dir = "/cf" }, nil, true },
		{ "equal to the watched path", { hotstrings_dir = INFO }, nil, false },
		{ "under a watched disk root", { hotstrings_dir = "/" }, nil, false },
		{ "linked into the hotstrings tree", {}, { links = { [INFO] = "/cfg/hot/info.toml" } }, false },
		{ "with an unproved root", { hotstrings_dir = "/cfg" }, { refuse = { ["/cfg"] = "denied" } }, true },
		{ "with an unproved identity", { hotstrings_dir = "/cfg" }, { refuse = { [INFO] = "denied" } }, true },
		{ "without a personal tree", { personal_hotstrings_dir = false }, nil, true },
	}) do
		helpers.it("watches the file itself: " .. case[1] .. " = " .. tostring(case[4]), function()
			local context = { personal_info_path = INFO }
			for key, value in pairs(case[2]) do context[key] = value end
			with_world(context, case[3], function(world)
				local exact = 0
				for _, path in ipairs(world.paths) do if path == INFO then exact = exact + 1 end end
				local covered_by_root = context.hotstrings_dir == INFO and 1 or 0
				helpers.assert_eq(exact - covered_by_root, case[4] and 1 or 0)
			end)
		end)
	end

	helpers.it("reloads on that file under any of its names, and on nothing else", function()
		with_world({ personal_info_path = INFO }, { links = { ["/alias.toml"] = INFO } }, function(world)
			helpers.assert_eq(world.admits(INFO, "/cfg/other.toml"), false)
			helpers.assert_eq(world.admits(INFO, "/alias.toml"), true)
			helpers.assert_eq(world.admits(INFO, { "/cfg/other.toml", INFO }), true)
			helpers.assert_eq(world.reload_notice(), { "init.reload_title", "init.reload_hotstrings", "info" })
		end)
	end)

	helpers.it("admits every event when the file could not be identified", function()
		with_world({ personal_info_path = INFO }, { refuse = { [INFO] = "denied" } }, function(world)
			helpers.assert_eq(world.admits(INFO, "/cfg/other.toml"), true)
		end)
	end)
end)

return true
