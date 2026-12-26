--- tests/unit/hotstrings/engine/catalogue/loader/test_loader_scan_refusals.lua

--- ==============================================================================
--- MODULE: Loader Scan Refusals — Unit Tests (Linux)
--- DESCRIPTION:
--- What the three folder walks and the manifest read answer for a path they
--- cannot use, an entry they cannot list and a partial enumeration.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")

local WALKER = "core.fs.engine.native_directory"

--- Runs `body` with a fresh loader, over `walker` when one is given.
--- @param walker table|nil Stands for the native directory walker.
--- @param body function body(loader)
local function with_loader(walker, body)
	local previous = package.loaded["hotstrings.engine.loader"]
	local ok, problem = pcall(Seams.with_modules, walker and { [WALKER] = walker } or {}, function()
		package.loaded["hotstrings.engine.loader"] = nil
		body(require("hotstrings.engine.loader"))
	end)
	package.loaded["hotstrings.engine.loader"] = previous
	if not ok then error(problem, 0) end
end

--- A walker that reports the root as a folder, then one refusal.
local function refusing(path, message, code)
	return { walk = function(root, _, visit, on_error)
		visit(root, "directory", 0)
		on_error(path or root, message, code)
	end }
end

helpers.describe("loader scans: paths that name nothing", function()
	helpers.it("loader scans, answers nothing without walking for a missing or empty folder", function()
		local walked = 0
		with_loader({ walk = function() walked = walked + 1 end, kind = function() walked = walked + 1 end },
			function(Loader)
				for _, dir in ipairs({ false, "" }) do
					helpers.assert_eq(Loader.find_toml_files(dir or nil), {})
					helpers.assert_eq(Loader.list_subdirs(dir or nil), {})
					helpers.assert_eq(Loader.unavailable_directories(dir or nil, 1), {})
				end
				helpers.assert_eq(Loader.unavailable_directories("folder", nil), {})
				helpers.assert_eq(walked, 0)
			end)
	end)

	helpers.it("loader scans, walks a folder of any name", function()
		local walked = {}
		with_loader({ walk = function(root) walked[#walked + 1] = root end, kind = function() return "directory" end },
			function(Loader)
				Loader.find_toml_files("mutated")
				Loader.list_subdirs("mutated")
				Loader.unavailable_directories("mutated", 1)
				helpers.assert_eq(walked, { "mutated", "mutated", "mutated" })
			end)
	end)

	helpers.it("loader scans, traces the scan and counts the packs", function()
		with_loader(refusing(nil, "gone", "ENOENT"), function(Loader)
			local lines = Seams.logs(function() Loader.find_toml_files("folder") end)
			helpers.assert_eq(lines, { "trace|Scanning 'folder' for hotstring packs…",
				"done|Found 0 pack(s) under 'folder'." })
		end)
	end)
end)

helpers.describe("loader scans: a partial enumeration", function()
	helpers.it("loader scans, takes an absent root as empty unless it is required", function()
		with_loader(refusing(nil, "gone", "ENOENT"), function(Loader)
			local _, complete = Loader.find_toml_files("folder")
			helpers.assert_eq(complete, true)
			local _, required = Loader.find_toml_files("folder", nil, false, false)
			helpers.assert_eq(required, false)
			local ok, problem = pcall(Loader.find_toml_files, "folder", nil, true, false)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(problem, "hotstring source enumeration refused: ENOENT")
		end)
	end)

	local REFUSALS = {
		{ name = "a vanished child", path = "folder/child", message = "gone", code = "ENOENT", say = "ENOENT" },
		{ name = "a forbidden root", message = "denied", code = "EACCES", say = "EACCES" },
		{ name = "a refusal without a code", message = "broken", say = "broken" },
	}
	for _, case in ipairs(REFUSALS) do
		helpers.it("loader scans, never calls " .. case.name .. " complete", function()
			with_loader(refusing(case.path, case.message, case.code), function(Loader)
				local _, complete = Loader.find_toml_files("folder")
				helpers.assert_eq(complete, false)
				local ok, problem = pcall(Loader.find_toml_files, "folder", nil, true)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(problem, "hotstring source enumeration refused: " .. case.say)
			end)
		end)
	end

	helpers.it("loader scans, logs every refusal but an absence", function()
		for code, expected in pairs({ ENOENT = 0, EACCES = 1 }) do
			with_loader(refusing(nil, "no", code), function(Loader)
				local lines = Seams.logs(function() Loader.find_toml_files("folder") end)
				helpers.assert_eq(#Seams.level(lines, "warn"), expected, code)
			end)
		end
	end)

	helpers.it("loader scans, refuses a root that is a file", function()
		local path = os.tmpname()
		with_loader(nil, function(Loader)
			local _, complete = Loader.find_toml_files(path)
			helpers.assert_eq(complete, false)
			local ok, problem = pcall(Loader.find_toml_files, path, nil, true)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(problem, "hotstring source enumeration refused: root is not a directory")
		end)
		os.remove(path)
	end)
end)

--- Runs `body` over a private folder holding one subfolder.
local function with_folder(body)
	local Shell = require("core.process.adapters.shell_runner")
	local root = os.tmpname()
	os.remove(root)
	assert(Shell.run("mkdir -p " .. Shell.quote(root .. "/sub/inner")))
	local ok, problem = pcall(body, root)
	assert(Shell.run("rm -rf -- " .. Shell.quote(root)))
	if not ok then error(problem, 0) end
end

helpers.describe("loader scans: folders", function()
	helpers.it("loader scans, never reports the root itself as skipped", function()
		with_folder(function(root)
			with_loader(nil, function(Loader)
				helpers.assert_eq(Loader.unavailable_directories(root, 0), {})
			end)
		end)
	end)

	helpers.it("loader scans, reports the boundary folders of a root written with a slash", function()
		with_folder(function(root)
			with_loader(nil, function(Loader)
				helpers.assert_eq(Loader.unavailable_directories(root .. "/", 1),
					{ { path = root .. "/sub", label = "sub", reason = "scan-depth" } })
			end)
		end)
	end)

	helpers.it("loader scans, lists subfolders without opening them", function()
		with_folder(function(root)
			local Directory = require(WALKER)
			local entries, opened = Directory.entries, {}
			Directory.entries = function(path) opened[#opened + 1] = path; return entries(path) end
			local ok, problem = pcall(with_loader, nil, function(Loader)
				helpers.assert_eq(Loader.list_subdirs(root), { root .. "/sub" })
			end)
			Directory.entries = entries
			if not ok then error(problem, 0) end
			helpers.assert_eq(opened, { root })
		end)
	end)
end)

helpers.describe("loader scans: the manifest read", function()
	--- Runs read_file over a scripted classified read.
	local function read(path, content, status, detail)
		local Writer = require("core.text.engine.toml_codec.writer")
		local original, result = Writer.read_classified, nil
		Writer.read_classified = function() return content, status, detail end
		local ok, problem = pcall(with_loader, nil, function(Loader) result = { pcall(Loader.read_file, path) } end)
		Writer.read_classified = original
		if not ok then error(problem, 0) end
		return unpack(result)
	end

	helpers.it("loader scans, returns a manifest's text, or nothing when there is none", function()
		helpers.assert_eq({ read("mutated", "text", "ok") }, { true, "text" })
		helpers.assert_eq({ read("manifest", "stale", "absent") }, { true })
		helpers.assert_eq({ read("", "text", "ok") }, { true })
		helpers.assert_eq({ read(5, "text", "ok") }, { true })
		helpers.assert_eq({ read(nil, "text", "ok") }, { true })
	end)

	helpers.it("loader scans, raises with the reason a manifest cannot be read", function()
		helpers.assert_eq({ read("manifest", nil, "error", "denied") },
			{ false, "extension manifest is unreadable: denied" })
		helpers.assert_eq({ read("manifest", nil, "error") }, { false, "extension manifest is unreadable: error" })
	end)
end)

return helpers
