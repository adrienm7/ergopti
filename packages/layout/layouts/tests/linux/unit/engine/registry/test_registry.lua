--- tests/unit/layouts/engine/registry/test_registry.lua

--- ==============================================================================
--- MODULE: Layout Manager (Linux client)
--- DESCRIPTION:
--- Linux installs a registry layout by converting its verified .keylayout on
--- the device and installing the result in the user XKB tree
--- (layout-registry-convert). These tests replay the layout manager's
--- operations through injected collaborators with the real registry files: an
--- in-memory file system, a registry served from a table, and Python children
--- that only record their argument vectors and answer scripted results. They
--- pin installation, update, uninstallation, activation, the refusal of a file
--- that does not match its index, the offline installation of the Ergopti
--- shipped with the package, and the translated explanation of a missing
--- python3. The digest collaborator answers from a table of known contents.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local REGISTRY_DIR = helpers.driver_root() .. "/" .. require("core.text.engine.repo_root").id_from_tree("layouts.registry") .. "/"
local CHANNEL = require("updater.engine.manager").installed_channel()
local INDEX_URL = "https://raw.githubusercontent.com/adrienm7/ergopti/" .. CHANNEL .. "/" .. require("core.text._generated.repo_paths").ids["layouts.registry"] .. "/index.json"
local ERGOL_URL = "https://raw.githubusercontent.com/adrienm7/ergopti/" .. CHANNEL .. "/" .. require("core.text._generated.repo_paths").ids["layouts.registry"] .. "/ergol/ergol.keylayout"
local PYTHON_MESSAGE = "translated: layouts.linux_needs_python"
-- The interpreter the managed Python dependency answers with.
local MANAGED_PYTHON = "/data/ergopti/runtime/python/cpython-3.11.18+20261215-x86_64-gnu/python/bin/python3"
local LOCAL_DIR = "/cfg/layouts/"
local SHIPPED_DIR = "/pkg/linux/" .. require("core.text._generated.repo_paths").ids["layouts.registry"] .. "/"
local CONVERTER_DATA = "/pkg/linux/xkb_generation/data"
local XKB_GENERATION = require("core.text._generated.repo_paths").ids["ergopti.linux.xkb_generation"]
local XKB_INSTALLATION = require("core.text._generated.repo_paths").ids["ergopti.linux.xkb_installation"]
local DATA_SOURCE = helpers.driver_root() .. "/" .. require("core.text.engine.repo_root").from_tree(XKB_GENERATION) .. "/data/"
local KEYCODES_PATH = "/pkg/common/layouts/data/mac_keycodes.json"
local INSTALLER = "/pkg/linux/xkb_installation/user_layout_installer.py"

--- Reads a file of the repository registry byte for byte.
--- @param rel string
--- @return string
local function registry_file(rel)
	local handle = assert(io.open(REGISTRY_DIR .. rel, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

local INDEX_TEXT = registry_file("index.json")
local INDEX = Json.decode(INDEX_TEXT)

--- The index entry of one layout.
--- @param id string
--- @return table
local function entry_of(id)
	for _, entry in ipairs(INDEX.layouts) do
		if entry.id == id then return entry end
	end
	error("no entry " .. id)
end

local OK_RUN = { exit_code = 0, stdout = "", stderr = "" }
local INSTALLED_RUN = { exit_code = 0, stdout = '{"ok": true, "verified": true, "detail": "installed"}\n', stderr = "" }

--- Builds the layout manager with in-memory collaborators.
--- @param options table { served, files, runs }
--- @return table module, table deps, table state
local function manager(options)
	options = options or {}
	local LayoutRegistry = helpers.load_module("layouts.engine.registry.registry")
	LayoutRegistry._reset()
	local settings = assert(LayoutRegistry.settings())
	local digests = {}
	for _, entry in ipairs(INDEX.layouts) do
		digests[registry_file(entry.file)] = entry.sha256
		for _, file in ipairs(entry.extension.files) do digests[registry_file(file.file)] = file.sha256 end
	end
	local state = { requests = {}, files = {}, runs = {}, deleted = {} }
	-- The conversion data the package ships: the real files, read once per manager.
	for _, name in ipairs({ "key_sym.json", "xkb_symbols.txt", "xkb_types.txt" }) do
		local handle = assert(io.open(DATA_SOURCE .. name, "rb"))
		state.files[CONVERTER_DATA .. "/" .. name] = handle:read("*a")
		handle:close()
	end
	do
		local handle = assert(io.open(require("core.fs.engine.paths").shared("layouts/data/mac_keycodes.json"), "rb"))
		state.files[KEYCODES_PATH] = handle:read("*a")
		handle:close()
	end
	for path, text in pairs(options.files or {}) do state.files[path] = text end
	local runs = options.runs or {}
	local served = options.served or {}
	if type(served) == "table" and served[INDEX_URL] then
		for _, entry in ipairs(INDEX.layouts) do
			for _, file in ipairs(entry.extension.files) do
				local url = INDEX_URL:gsub("index%.json$", "") .. file.file
				if served[url] == nil then served[url] = registry_file(file.file) end
			end
		end
	end
	local deps = {
		settings = settings,
		transport = {
			get = function(url, headers, _timeout_ms, callback)
				state.requests[#state.requests + 1] = { url = url, headers = headers }
				if served == "offline" then callback(0, "", "could not resolve host", nil) return end
				if served[url] then callback(200, served[url], nil, { etag = '"e1"' }) else callback(404, "", "HTTP 404", {}) end
			end,
			sha256 = function(text, callback) callback(digests[text] or string.rep("0", 64), nil) end,
		},
		decode_json = Json.decode,
		encode_json = Json.encode,
		read = function(path) return state.files[path] end,
		write = function(path, content) state.files[path] = content; return true end,
		delete = function(path) state.files[path] = nil; state.deleted[#state.deleted + 1] = path; return true end,
		exists = function(path) return state.files[path] ~= nil end,
		ensure_dir = function() return true end,
		-- The app's own Python, as layouts/engine/managed_python.lua answers once installed.
		python = function(callback)
			state.python_asked = (state.python_asked or 0) + 1
			if options.python_refusal then callback(false, options.python_refusal, "fixture refusal") return end
			callback(true, MANAGED_PYTHON)
		end,
		run = function(program, args, run_options, callback)
			state.runs[#state.runs + 1] = { program = program, args = args, timeout_ms = run_options.timeout_ms }
			callback(assert(table.remove(runs, 1), "unexpected process run"))
			return true
		end,
		local_dir = LOCAL_DIR,
		bundled_dir = options.no_shipped and nil or SHIPPED_DIR,
		converter_data = CONVERTER_DATA,
		installer = INSTALLER,
		keycodes = KEYCODES_PATH,
		translate = function(key) return "translated: " .. key end,
	}
	return LayoutRegistry, deps, state
end

--- Runs one operation and returns its single terminal result.
--- @param call function call(on_done)
--- @return table { ok, detail, extra, user_message }
local function run(call)
	local result = { calls = 0 }
	call(function(ok, detail, extra, user_message)
		result.calls = result.calls + 1
		result.ok, result.detail, result.extra, result.user_message = ok, detail, extra, user_message
	end)
	helpers.assert_eq(result.calls, 1, "on_done must be called exactly once")
	return result
end

--- The value following a flag in an argument vector.
--- @param args table
--- @param flag string
--- @return string|nil
local function arg_value(args, flag)
	for index, value in ipairs(args) do
		if value == flag then return args[index + 1] end
	end
	return nil
end

--- The shipped registry: its index and every layout, under SHIPPED_DIR.
--- @return table
local function shipped_files()
	local files = { [SHIPPED_DIR .. "index.json"] = INDEX_TEXT }
	for _, entry in ipairs(INDEX.layouts) do
		files[SHIPPED_DIR .. entry.file] = registry_file(entry.file)
		for _, file in ipairs(entry.extension.files) do files[SHIPPED_DIR .. file.file] = registry_file(file.file) end
	end
	return files
end

helpers.describe("layout manager (Linux): installing", function()
	helpers.it("makes committed layout packs visible before user overrides", function()
		local Paths = require("core.fs.engine.paths")
		local saved_registry = package.loaded["layouts.engine.registry.registry"]
		local saved_config = package.loaded["settings.engine.paths"]
		package.loaded["layouts.engine.registry.registry"] = {
			extension_roots = function() return { "/committed/layout/generation" } end,
			shipped_extension_root = function() return { pack = "/driver/layouts/registry/ergopti" } end,
		}
		package.loaded["settings.engine.paths"] = {
			home = function() return "/private/user" end,
			get_config_dir = function() return "/private/xdg/ergopti" end,
		}
		local ok, roots = pcall(Paths.extension_roots)
		package.loaded["layouts.engine.registry.registry"] = saved_registry
		package.loaded["settings.engine.paths"] = saved_config
		helpers.assert_true(ok, tostring(roots))
		helpers.assert_eq(roots[#roots - 2], "/committed/layout/generation")
		helpers.assert_eq(roots[#roots - 1], { pack = "/driver/layouts/registry/ergopti" },
			"the shipped Ergopti extension follows the installed generations (ergopti-hotstrings-ext)")
		helpers.assert_eq(roots[#roots], "/private/xdg/ergopti/extensions",
			"the user root follows the effective configuration folder, as on macOS and Windows")
	end)

	helpers.it("still starts with the other packs when the installed record is damaged (config-outdated-installed)", function()
		local Paths = require("core.fs.engine.paths")
		local saved_registry = package.loaded["layouts.engine.registry.registry"]
		local saved_config = package.loaded["settings.engine.paths"]
		local saved_logger = package.loaded["core.logger.engine.shim"]
		local errors = {}
		local recorder = helpers.make_logger_stub()
		recorder.error = function(_, fmt, ...) errors[#errors + 1] = string.format(fmt, ...) end
		package.loaded["layouts.engine.registry.registry"] = {
			extension_roots = function() error("the installed-layouts record is not valid JSON", 0) end,
			shipped_extension_root = function() return { pack = "/driver/layouts/registry/ergopti" } end,
		}
		package.loaded["settings.engine.paths"] = {
			home = function() return "/private/user" end,
			get_config_dir = function() return "/private/xdg/ergopti" end,
		}
		package.loaded["core.logger.engine.shim"] = recorder
		local Fresh = helpers.load_module("core.fs.engine.paths")
		local ok, roots = pcall(function()
			Fresh.extension_roots()
			return Fresh.extension_roots()
		end)
		package.loaded["layouts.engine.registry.registry"] = saved_registry
		package.loaded["settings.engine.paths"] = saved_config
		package.loaded["core.logger.engine.shim"] = saved_logger
		package.loaded["core.fs.engine.paths"] = Paths
		helpers.assert_true(ok, "a damaged record never stops the daemon: " .. tostring(roots))
		helpers.assert_eq(roots[#roots - 1], { pack = "/driver/layouts/registry/ergopti" })
		helpers.assert_eq(roots[#roots], "/private/xdg/ergopti/extensions")
		helpers.assert_eq(#errors, 1, "the skipped record is reported once, never a silent success")
		helpers.assert_true(errors[1]:find("not valid JSON", 1, true) ~= nil, errors[1])
	end)

	helpers.it("rereads a modified checkout catalogue without HTTP or stale cache (layout-catalogue-local)", function()
		local registry, deps, state = manager({ files = shipped_files() })
		deps.local_source = true
		deps.registry_changes = function(_, callback) callback(" M index.json\n", nil) end
		local outcomes = {}
		local function refreshed(outcome) outcomes[#outcomes + 1] = outcome end
		registry.refresh(refreshed, deps)
		helpers.assert_eq(outcomes[1].source, "bundled")
		helpers.assert_eq(outcomes[1].error, nil)
		state.files[SHIPPED_DIR .. "index.json"] = '{"layouts":[]}'
		registry.refresh(refreshed, deps)
		helpers.assert_eq(#outcomes[2].index.layouts, 0, "refresh must reread the edited local index")
		state.files[SHIPPED_DIR .. "index.json"] = "invalid"
		registry.refresh(refreshed, deps)
		helpers.assert_eq(#outcomes, 3)
		helpers.assert_eq(outcomes[3].source, "none")
		helpers.assert_eq(outcomes[3].error.code, "invalid_index")
		helpers.assert_eq(#state.requests, 0, "a local index must not request the unpublished remote registry")
		helpers.assert_eq(state.files[LOCAL_DIR .. "index.json"], nil)
	end)

	helpers.it("names the shared defaults file it cannot decode (layout-registry-convert)", function()
		-- The shared core/text/engine/json.lua answers nil to invalid JSON instead of raising, so a
		-- reader that only checks the pcall status loses the reason.
		local FileSystem = require("core.fs.adapters.file_system")
		local LayoutRegistry = helpers.load_module("layouts.engine.registry.registry")
		local original_read = FileSystem.read
		local served = 0
		FileSystem.read = function(path)
			if type(path) == "string" and path:find("layouts/data/defaults.json", 1, true) then
				served = served + 1
				return "{ not json"
			end
			return original_read(path)
		end
		local called, settings, err = pcall(LayoutRegistry.settings)
		FileSystem.read = original_read
		helpers.assert_true(called, "settings() must report, not raise: " .. tostring(settings))
		helpers.assert_eq(served, 1, "the malformed defaults file must be the one read")
		helpers.assert_nil(settings)
		helpers.assert_contains(tostring(err), "layouts/data/defaults.json is not valid JSON")
	end)

	helpers.it("reports, not raises, when the optional updater cannot load (layout-registry-convert)", function()
		-- Main loads the updater optionally; the daemon key scenarios run without
		-- it, and the registry's raise once ended the daemon at the first layout.
		local LayoutRegistry = helpers.load_module("layouts.engine.registry.registry")
		local name = "updater.engine.manager"
		local saved_loaded, saved_preload = package.loaded[name], package.preload[name]
		package.loaded[name] = nil
		package.preload[name] = function() error("controlled unavailable updater") end
		local called, settings, err = pcall(LayoutRegistry.settings)
		package.loaded[name], package.preload[name] = saved_loaded, saved_preload
		helpers.assert_true(called, "settings() must report, not raise: " .. tostring(settings))
		helpers.assert_nil(settings)
		helpers.assert_contains(tostring(err), "controlled unavailable updater")
	end)

	helpers.it("converts, installs and records a downloaded layout (layout-registry-convert)", function()
		local layout = registry_file("ergol/ergol.keylayout")
		local LayoutRegistry, deps, state = manager({
			served = { [INDEX_URL] = INDEX_TEXT, [ERGOL_URL] = layout },
			runs = { OK_RUN, INSTALLED_RUN },
		})
		local result = run(function(done) LayoutRegistry.install("ergol", done, deps) end)
		helpers.assert_true(result.ok, "the installation must succeed: " .. tostring(result.extra))
		helpers.assert_eq(result.detail.source, "network")
		helpers.assert_true(result.detail.verified)
		helpers.assert_eq(#state.requests, 2 + #entry_of("ergol").extension.files, "the index, layout and complete extension")
		helpers.assert_eq(state.files[LOCAL_DIR .. "index.json"], INDEX_TEXT, "the refreshed index is cached")
		helpers.assert_eq(state.files[LOCAL_DIR .. "index.etag"], '"e1"')
		helpers.assert_true(state.files[LOCAL_DIR .. "ergol.keylayout"] == layout, "the verified bytes are converted")
		helpers.assert_eq(#state.runs, 2, "the conversion runs in Lua: only the installer's probe and the installer are children")
		helpers.assert_nil(state.files[LOCAL_DIR .. "ergol.canonical.json"], "no intermediate file is handed to a child")
		for _, name in ipairs({ "ergol.xkb", "ergol.XCompose", "xkb_types.txt" }) do
			helpers.assert_type(state.files[LOCAL_DIR .. "ergol/" .. name], "string", name .. " is written for the installer")
		end
		helpers.assert_contains(state.files[LOCAL_DIR .. "ergol/ergol.xkb"], 'xkb_symbols "ergol"')
		helpers.assert_contains(state.files[LOCAL_DIR .. "ergol/ergol.xkb"], 'name[Group1] = "' .. entry_of("ergol").name .. '";')
		helpers.assert_contains(state.files[LOCAL_DIR .. "ergol/ergol.XCompose"], 'include "%L"')
		local install = state.runs[2]
		helpers.assert_eq(install.args[1], INSTALLER)
		helpers.assert_eq(install.args[2], "install")
		helpers.assert_eq(arg_value(install.args, "--layout-id"), "ergol")
		helpers.assert_eq(arg_value(install.args, "--display-name"), entry_of("ergol").name)
		helpers.assert_eq(arg_value(install.args, "--source-dir"), LOCAL_DIR .. "ergol")
		helpers.assert_eq(arg_value(install.args, "--language"), "fr")
		for _, child in ipairs(state.runs) do
			for index, value in ipairs(child.args) do
				helpers.assert_type(value, "string", "argument " .. index .. " must be a string")
			end
		end
		local record = Json.decode(state.files[LOCAL_DIR .. "installed.json"])
		helpers.assert_eq(record.layouts.ergol.sha256, entry_of("ergol").sha256)
		helpers.assert_eq(LayoutRegistry.snapshot(deps).installed.ergol.version, entry_of("ergol").version)
	end)

	helpers.it("installs the Ergopti shipped with the package while offline (layout-registry-convert)", function()
		local LayoutRegistry, deps, state = manager({
			served = "offline",
			files = shipped_files(),
			runs = { OK_RUN, INSTALLED_RUN },
		})
		local directories = {}
		deps.ensure_dir = function(path) directories[path] = true return true end
		deps.write = function(path, content)
			if not directories[path:match("^(.*)/[^/]+$")] then return false, "parent missing" end
			state.files[path] = content
			return true
		end
		local result = run(function(done) LayoutRegistry.install("ergopti", done, deps) end)
		helpers.assert_true(result.ok, "the shipped Ergopti must install offline: " .. tostring(result.extra))
		helpers.assert_eq(result.detail.source, "bundled")
		helpers.assert_eq(#state.requests, 1, "only the index refresh is attempted")
		helpers.assert_contains(state.files[LOCAL_DIR .. "ergopti/ergopti.XCompose"], "<guillemotleft>",
			"the XKB hints come from the entry the shipped index describes")
		local snapshot = LayoutRegistry.snapshot(deps)
		helpers.assert_eq(snapshot.source, "bundled")
		helpers.assert_eq(snapshot.error.code, "offline")
	end)

	helpers.it("updates an installed layout to the version the index describes (layout-registry-convert)", function()
		local old = Json.decode(Json.encode(entry_of("ergol")))
		old.version, old.sha256 = "1.0.0", string.rep("1", 64)
		local LayoutRegistry, deps, state = manager({
			served = { [INDEX_URL] = INDEX_TEXT, [ERGOL_URL] = registry_file("ergol/ergol.keylayout") },
			files = {
				[LOCAL_DIR .. "installed.json"] = Json.encode({ schema_version = 1, layouts = { ergol = old } }),
				[LOCAL_DIR .. "ergol.keylayout"] = "old bytes",
			},
			runs = { OK_RUN, INSTALLED_RUN },
		})
		local result = run(function(done) LayoutRegistry.install("ergol", done, deps) end)
		helpers.assert_true(result.ok, tostring(result.extra))
		local record = Json.decode(state.files[LOCAL_DIR .. "installed.json"])
		helpers.assert_eq(record.layouts.ergol.version, entry_of("ergol").version)
	end)

	helpers.it("writes and runs nothing for a layout that does not match its index (layout-registry-convert)", function()
		local tampered = registry_file("ergol/ergol.keylayout"):gsub('output="q"', 'output="z"', 1)
		local LayoutRegistry, deps, state = manager({
			served = { [INDEX_URL] = INDEX_TEXT, [ERGOL_URL] = tampered },
		})
		local result = run(function(done) LayoutRegistry.install("ergol", done, deps) end)
		helpers.assert_true(result.ok == false)
		helpers.assert_eq(result.detail, LayoutRegistry.FAILURE_DOWNLOAD)
		helpers.assert_contains(result.extra, "checksum")
		helpers.assert_nil(state.files[LOCAL_DIR .. "ergol.keylayout"])
		helpers.assert_eq(#state.runs, 0)
	end)

	helpers.it("reports an offline download it cannot serve from the package (layout-registry-convert)", function()
		local LayoutRegistry, deps, state = manager({ served = "offline", no_shipped = true })
		local result = run(function(done) LayoutRegistry.install("ergol", done, deps) end)
		helpers.assert_eq(result.detail, LayoutRegistry.FAILURE_DOWNLOAD)
		helpers.assert_contains(result.extra, "could not resolve host")
		helpers.assert_eq(#state.runs, 0)
	end)

	helpers.it("explains a missing or too old python3 in the user's language (layout-registry-convert)", function()
		for _, probe in ipairs({
			{ exit_code = -1, stdout = "", stderr = "", error = "cannot start python3: ENOENT", not_found = true },
			{ exit_code = 3, stdout = "", stderr = "", error = "python3 exited with code 3" },
		}) do
			local LayoutRegistry, deps, state = manager({ served = "offline", files = shipped_files(), runs = { probe } })
			local result = run(function(done) LayoutRegistry.install("ergol", done, deps) end)
			helpers.assert_true(result.ok == false)
			helpers.assert_eq(result.detail, LayoutRegistry.FAILURE_PYTHON)
			helpers.assert_eq(result.user_message, PYTHON_MESSAGE)
			helpers.assert_eq(#state.runs, 1, "nothing runs without an interpreter")
			helpers.assert_nil(state.files[LOCAL_DIR .. "installed.json"])
		end
	end)

	helpers.it("runs the installer on the app's own Python, never the host's python3 (layout-registry-managed-python)", function()
		local LayoutRegistry, deps, state = manager({ served = "offline", files = shipped_files(),
			runs = { OK_RUN, INSTALLED_RUN } })
		run(function(done) LayoutRegistry.install("ergol", done, deps) end)
		helpers.assert_true(#state.runs >= 1, "the interpreter probe runs")
		for _, child in ipairs(state.runs) do
			helpers.assert_eq(child.program, MANAGED_PYTHON, "every Python child runs the managed interpreter")
		end
	end)

	helpers.it("reserves distinct private Python stages and refuses a competing destination", function()
		local uv = require("luv")
		local parent = assert(uv.fs_mkdtemp("/tmp/ergopti-python-stage-XXXXXX"))
		local Registry = require("layouts.engine.registry.registry")
		local previous = package.loaded["layouts.engine.managed_python"]
		package.loaded["layouts.engine.managed_python"] = { ensure = function(deps, done)
			local root = parent .. "/python"
			local first, first_current = deps.create_stage(root)
			local second, second_current = deps.create_stage(root)
			helpers.assert_type(first, "string"); helpers.assert_type(second, "string")
			helpers.assert_true(first ~= second)
			helpers.assert_true(first_current()); helpers.assert_true(second_current())
			assert(uv.fs_rename(first, first .. ".other"))
			assert(uv.fs_mkdir(first, 448))
			helpers.assert_eq(first_current(), false, "a replacement directory cannot inherit cleanup authority")
			assert(uv.fs_mkdir(root, 448))
			local marker = assert(io.open(root .. "/owned", "wb")); assert(marker:write("foreign")); assert(marker:close())
			helpers.assert_eq(deps.rename(second, root), false, "a concurrent installation cannot be replaced")
			local retained = assert(io.open(root .. "/owned", "rb")); helpers.assert_eq(retained:read("*a"), "foreign"); retained:close()
			helpers.assert_true(second_current())
			done(true)
		end }
		local ok, err = pcall(function() Registry._managed_python_for_probe()(function() end) end)
		package.loaded["layouts.engine.managed_python"] = previous
		os.execute(helpers.program("rm") .. " -rf '" .. parent .. "'")
		if not ok then error(err, 0) end
	end)

	helpers.it("settles a refused Python download even if the cleanup runner has stopped", function()
		local Registry = require("layouts.engine.registry.registry")
		local Managed = require("layouts.engine.managed_python")
		local Http, Process = require("core.network.adapters.http_client"), require("core.process.adapters.runner")
		local Shell, Files = require("core.process.adapters.shell_runner"), require("core.fs.adapters.file_system")
		local Paths = require("settings.engine.paths")
		local saved = { download = Http.download, run = Process.run, settled = Process.is_settled,
			shell = Shell.run, exists = Files.exists, data = Paths.data }
		local root = assert(require("luv").fs_mkdtemp("/tmp/ergopti-python-registry-XXXXXX"))
		local executed = os.execute(helpers.program("mkdir") .. " -p '" .. root .. "/runtime/python'"); assert(executed == true or executed == 0)
		local calls = 0
		local operation = { started = false }
		function operation:is_settled() return true end
		function operation:settled_result() return { ok = false, status = 0, error = "HTTP client stopped" } end
		function operation:on_settled(fn) fn(); return true end
		Http.download = function() return false, operation end
		Process.run = function(_, _, _, callback)
			calls = calls + 1
			return false
		end
		Process.is_settled = function() return true end
		Shell.run, Files.exists, Paths.data = function() return true end, function() return false end, function() return root end
		Managed._reset_for_test()
		local ok, err = pcall(function()
			local result
			Registry._managed_python_for_probe(function() return true end)(function(accepted, code) result = { accepted, code } end)
			helpers.assert_eq(result, { false, Managed.FAILURE_DOWNLOAD })
			helpers.assert_eq(calls, 1)
		end)
		Managed._reset_for_test()
		Http.download, Process.run, Process.is_settled = saved.download, saved.run, saved.settled
		Shell.run, Files.exists, Paths.data = saved.shell, saved.exists, saved.data
		os.execute(helpers.program("rm") .. " -rf '" .. root .. "'")
		if not ok then error(err, 0) end
	end)

	helpers.it("does not accept cleanup success delivered before a refused process start", function()
		local names = { "layouts.engine.registry.registry", "layouts.engine.managed_python", "core.process.adapters.runner" }
		local saved = {}
		for _, name in ipairs(names) do saved[name] = package.loaded[name] end
		package.loaded["core.process.adapters.runner"] = {
			run = function(_, _, _, callback) callback({ exit_code = 0 }); return false end,
			is_settled = function() return true end,
		}
		package.loaded["layouts.engine.managed_python"] = { ensure = function(deps, done)
			deps.remove_tree("/tmp/owned-python-stage", done)
		end }
		package.loaded["layouts.engine.registry.registry"] = nil
		local ok, err = pcall(function()
			local answer
			require("layouts.engine.registry.registry")._managed_python_for_probe()(function(value) answer = value end)
			helpers.assert_eq(answer, false)
		end)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		if not ok then error(err, 0) end
	end)

	helpers.it("reports a resource-free refusal of Python staging cleanup", function()
		local names = { "layouts.engine.registry.registry", "layouts.engine.managed_python", "core.process.adapters.runner" }
		local saved = {}
		for _, name in ipairs(names) do saved[name] = package.loaded[name] end
		local native_settled = true
		package.loaded["core.process.adapters.runner"] = { run = function() return false end, is_settled = function() return native_settled end }
		package.loaded["layouts.engine.managed_python"] = { ensure = function(deps, done)
			deps.remove_tree("/tmp/owned-python-stage", done)
		end }
		package.loaded["layouts.engine.registry.registry"] = nil
		local ok, err = pcall(function()
			local answer
			require("layouts.engine.registry.registry")._managed_python_for_probe()(function(value) answer = value end)
			helpers.assert_eq(answer, false, "a stopped process runner must not leave the cleanup caller waiting")
			native_settled = false
			answer = nil
			require("layouts.engine.registry.registry")._managed_python_for_probe()(function(value) answer = value end)
			helpers.assert_nil(answer, "unknown native debt cannot be reported as retired")
		end)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		if not ok then error(err, 0) end
	end)

	helpers.it("asks once before downloading the app's own Python, naming its size (layout-registry-managed-python)", function()
		local saved = { registry = package.loaded["layouts.engine.registry.registry"],
			managed = package.loaded["layouts.engine.managed_python"], dialogs = package.loaded["menu.ui.builder.dialogs"],
			i18n = package.loaded["core.i18n.engine.i18n"] }
		local asked, answer = {}, nil
		package.loaded["core.i18n.engine.i18n"] = { get = function(key)
			return key == "layouts.managed_python_offer" and "Download {1} MB <now>?" or key
		end }
		package.loaded["menu.ui.builder.dialogs"] = {
			plain_markup = function(text) return (text:gsub("<", "&lt;"):gsub(">", "&gt;")) end,
			ask_yes_no = function(title, text, ok_label, cancel_label)
				asked[#asked + 1] = { title = title, text = text, ok = ok_label, cancel = cancel_label }
				return answer
			end,
		}
		package.loaded["layouts.engine.managed_python"] = { ensure = function(deps, done)
			done(deps.confirm(31 * 1048576 - 1), "fixture")
		end }
		package.loaded["layouts.engine.registry.registry"] = nil
		local ok, err = pcall(function()
			local python = require("layouts.engine.registry.registry")._managed_python_for_probe()
			local outcomes = {}
			-- nil is the question that could not be shown (no display): a decline.
			for _, reply in ipairs({ { true }, { false }, {} }) do
				answer = reply[1]
				python(function(accepted) outcomes[#outcomes + 1] = accepted end)
			end
			helpers.assert_eq(outcomes, { true, false, false }, "only Download accepts; Cancel and no answer decline")
		end)
		package.loaded["layouts.engine.registry.registry"] = saved.registry
		package.loaded["layouts.engine.managed_python"] = saved.managed
		package.loaded["menu.ui.builder.dialogs"] = saved.dialogs
		package.loaded["core.i18n.engine.i18n"] = saved.i18n
		helpers.assert_true(ok, tostring(err))
		helpers.assert_eq(asked[1], { title = "layouts.managed_python_title", text = "Download 31 MB &lt;now&gt;?",
			ok = "menu.llm.btn_download", cancel = "common.cancel" })
	end)

	helpers.it("reports a declined or failed managed Python and runs nothing (layout-registry-managed-python)", function()
		local LayoutRegistry, deps, state = manager({ served = "offline", files = shipped_files(),
			python_refusal = "python_declined" })
		local result = run(function(done) LayoutRegistry.install("ergol", done, deps) end)
		helpers.assert_true(result.ok == false)
		helpers.assert_eq(result.detail, LayoutRegistry.FAILURE_PYTHON)
		helpers.assert_eq(result.user_message, PYTHON_MESSAGE)
		helpers.assert_contains(result.extra, "python_declined")
		helpers.assert_eq(#state.runs, 0, "no child runs without the app's Python")
		helpers.assert_eq(state.python_asked, 1)
	end)

	helpers.it("tells the user why a pure Xorg session cannot install a layout (layout-registry-convert)", function()
		local LayoutRegistry, deps, state = manager({
			served = "offline",
			files = shipped_files(),
			runs = { OK_RUN, { exit_code = 3, error = "exit 3", stderr = "",
				stdout = '{"ok": false, "verified": null, "detail": "this is an Xorg session", "code": "xorg_session"}\n' } },
		})
		local result = run(function(done) LayoutRegistry.install("ergol", done, deps) end)
		helpers.assert_eq(result.detail, LayoutRegistry.FAILURE_XORG_SESSION)
		helpers.assert_eq(result.user_message, "translated: layouts.linux_xorg_session")
		helpers.assert_nil(state.files[LOCAL_DIR .. "installed.json"], "a refused installation is not recorded")
	end)

	helpers.it("writes and runs nothing while the installed record is unreadable (layout-install-record-first)", function()
		-- A layout installed before the record fails is in the user XKB tree
		-- with no record: the layout manager then neither lists nor removes it.
		local files = shipped_files()
		files[LOCAL_DIR .. "installed.json"] = "{ damaged"
		local LayoutRegistry, deps, state = manager({ served = "offline", files = files })
		local result = run(function(done) LayoutRegistry.install("ergol", done, deps) end)
		helpers.assert_true(result.ok == false)
		helpers.assert_eq(result.detail, LayoutRegistry.FAILURE_RECORD)
		helpers.assert_eq(#state.runs, 0, "nothing is converted or installed")
		helpers.assert_nil(state.files[LOCAL_DIR .. "ergol.keylayout"], "no local copy is written")
		helpers.assert_eq(state.files[LOCAL_DIR .. "installed.json"], "{ damaged", "the damaged record is left as it is")
		helpers.assert_nil(LayoutRegistry.snapshot(deps).busy, "the operation slot is released")
	end)

	helpers.it("reports the installer's own refusal and records nothing (layout-registry-convert)", function()
		local LayoutRegistry, deps, state = manager({
			served = "offline",
			files = shipped_files(),
			runs = { OK_RUN, { exit_code = 3, error = "exit 3", stderr = "",
				stdout = '{"ok": false, "verified": null, "detail": "rules/evdev is your own file", "code": "conflict"}\n' } },
		})
		local result = run(function(done) LayoutRegistry.install("ergol", done, deps) end)
		helpers.assert_eq(result.detail, LayoutRegistry.FAILURE_FOREIGN_FILE, "a file the user owns is a conflict")
		helpers.assert_contains(result.extra, "rules/evdev is your own file")
		helpers.assert_nil(state.files[LOCAL_DIR .. "installed.json"])
	end)
end)

helpers.describe("layout manager (Linux): uninstalling and activating", function()
	--- A manager with Ergo-L installed.
	local function with_ergol(runs)
		return manager({
			files = {
				[LOCAL_DIR .. "installed.json"] = Json.encode({ schema_version = 1, layouts = { ergol = entry_of("ergol") } }),
				[LOCAL_DIR .. "ergol.keylayout"] = registry_file("ergol/ergol.keylayout"),
				[LOCAL_DIR .. "ergol/ergol.xkb"] = "symbols",
			},
			runs = runs,
		})
	end

	helpers.it("removes the layout from the user tree, then its files and record (layout-registry-convert)", function()
		local LayoutRegistry, deps, state = with_ergol({ OK_RUN, INSTALLED_RUN })
		local result = run(function(done) LayoutRegistry.uninstall("ergol", done, deps) end)
		helpers.assert_true(result.ok, tostring(result.extra))
		helpers.assert_eq(state.runs[2].args[2], "uninstall")
		helpers.assert_eq(arg_value(state.runs[2].args, "--layout-id"), "ergol")
		helpers.assert_nil(state.files[LOCAL_DIR .. "ergol.keylayout"])
		helpers.assert_nil(state.files[LOCAL_DIR .. "ergol/ergol.xkb"])
		helpers.assert_nil(Json.decode(state.files[LOCAL_DIR .. "installed.json"]).layouts.ergol)
	end)

	helpers.it("refuses to uninstall what it did not install (layout-registry-convert)", function()
		local LayoutRegistry, deps, state = with_ergol({})
		local result = run(function(done) LayoutRegistry.uninstall("ergopti", done, deps) end)
		helpers.assert_eq(result.detail, LayoutRegistry.FAILURE_NOT_INSTALLED)
		helpers.assert_eq(#state.runs, 0)
	end)

	helpers.it("shows the shipped catalogue as such before the first refresh (layout-manager-shipped-first)", function()
		local LayoutRegistry, deps = manager({ files = shipped_files() })
		local snapshot = LayoutRegistry.snapshot(deps)
		helpers.assert_true(type(snapshot.index) == "table", "the index shipped with the package is listed before any refresh")
		helpers.assert_eq(snapshot.source, "bundled", "the page must not call the shipped catalogue no catalogue")
	end)

	helpers.it("activates an installed layout through the installer (layout-registry-convert)", function()
		local LayoutRegistry, deps, state = with_ergol({ OK_RUN, INSTALLED_RUN })
		deps.session_type = function() return "wayland" end
		deps.desktop_is = function(token) return token == "gnome" end
		local result = run(function(done) LayoutRegistry.select("ergol", done, deps) end)
		helpers.assert_true(result.ok, tostring(result.extra))
		helpers.assert_eq(state.runs[2].args[2], "activate")
		helpers.assert_eq(LayoutRegistry.snapshot(deps).active, "ergol")
	end)

	-- Xorg reads no user XKB tree: the installer refused every install and
	-- activate there, so the layout manager and Studio could install nothing on
	-- X11 though apply-x11 loads a user layout live (x11-layout-install).
	helpers.it("selects a layout on X11 by loading it into the server and keeping it there (x11-layout-install)", function()
		local LayoutRegistry, deps, state = with_ergol({ OK_RUN, INSTALLED_RUN })
		deps.session_type = function() return "x11" end
		local kept = {}
		deps.keep_x11_layout = function(id) kept[#kept + 1] = id end
		local result = run(function(done) LayoutRegistry.select("ergol", done, deps) end)
		helpers.assert_true(result.ok, tostring(result.extra))
		helpers.assert_eq(state.runs[2].args[2], "apply-x11", "no X11 desktop setting can select a user-tree layout")
		helpers.assert_eq(arg_value(state.runs[2].args, "--layout-id"), "ergol")
		helpers.assert_eq(kept, { "ergol" }, "the desktop putting its own layouts back does not undo the choice")
		helpers.assert_eq(LayoutRegistry.snapshot(deps).active, "ergol")
	end)

	-- apply-x11 lasts for the X session: the daemon's start loads the recorded
	-- selection again (x11-layout-restore).
	helpers.it("loads the layout selected on X11 again at the next daemon start (x11-layout-restore)", function()
		local LayoutRegistry, deps, state = with_ergol({ OK_RUN, INSTALLED_RUN })
		deps.session_type = function() return "x11" end
		deps.keep_x11_layout = function() end
		helpers.assert_true(run(function(done) LayoutRegistry.select("ergol", done, deps) end).ok)
		helpers.assert_eq(state.files[LOCAL_DIR .. deps.settings.session_selection_file], "ergol\n",
			"the X11 selection is recorded for the next session")
		-- A new session: the module starts again, nothing in memory, the file kept.
		LayoutRegistry._reset()
		local runs = { OK_RUN, INSTALLED_RUN }
		deps.run = function(program, args, _, callback)
			state.runs[#state.runs + 1] = { program = program, args = args }
			callback(assert(table.remove(runs, 1), "unexpected process run"))
			return true
		end
		local kept = {}
		deps.keep_x11_layout = function(id) kept[#kept + 1] = id end
		local before = #state.runs
		local result = run(function(done) helpers.assert_true(LayoutRegistry.restore_session_selection(done, deps)) end)
		helpers.assert_true(result.ok, tostring(result.extra))
		helpers.assert_eq(state.runs[before + 2].args[2], "apply-x11")
		helpers.assert_eq(arg_value(state.runs[before + 2].args, "--layout-id"), "ergol")
		helpers.assert_eq(kept, { "ergol" }, "the restored layout is kept against the desktop too")
	end)

	-- Hyprland's runtime kb_layout lasts until it reads its configuration again:
	-- the selection is recorded and selected again at the next start, as on X11
	-- (hyprland-live-select). GNOME and KDE keep it in their own setting.
	helpers.it("selects a layout on Hyprland and selects it again at the next daemon start (hyprland-live-select)", function()
		local LayoutRegistry, deps, state = with_ergol({ OK_RUN, INSTALLED_RUN })
		deps.session_type = function() return "wayland" end
		deps.desktop_is = function(token) return token == "hyprland" end
		local kept = {}
		deps.keep_x11_layout = function(id) kept[#kept + 1] = id end
		helpers.assert_true(run(function(done) LayoutRegistry.select("ergol", done, deps) end).ok)
		helpers.assert_eq(state.runs[2].args[2], "activate", "Hyprland's own setting selects the layout")
		helpers.assert_eq(state.files[LOCAL_DIR .. deps.settings.session_selection_file], "ergol\n",
			"the Hyprland selection is recorded for the next session")
		helpers.assert_eq(kept, {}, "no X server to keep the layout in")
		LayoutRegistry._reset()
		local runs = { OK_RUN, INSTALLED_RUN }
		deps.run = function(program, args, _, callback)
			state.runs[#state.runs + 1] = { program = program, args = args }
			callback(assert(table.remove(runs, 1), "unexpected process run"))
			return true
		end
		local before = #state.runs
		local result = run(function(done) helpers.assert_true(LayoutRegistry.restore_session_selection(done, deps)) end)
		helpers.assert_true(result.ok, tostring(result.extra))
		helpers.assert_eq(state.runs[before + 2].args[2], "activate")
		helpers.assert_eq(arg_value(state.runs[before + 2].args, "--layout-id"), "ergol")
		-- GNOME keeps its own setting: nothing is recorded there.
		local Gnome, gnome_deps, gnome_state = with_ergol({ OK_RUN, INSTALLED_RUN })
		gnome_deps.session_type = function() return "wayland" end
		gnome_deps.desktop_is = function(token) return token == "gnome" end
		helpers.assert_true(run(function(done) Gnome.select("ergol", done, gnome_deps) end).ok)
		helpers.assert_nil(gnome_state.files[LOCAL_DIR .. gnome_deps.settings.session_selection_file])
	end)

	-- A Hyprland configuration reload puts hyprland.conf's kb_layout back: the
	-- recorded layout is selected again on each reload (hyprland-reload-reselect).
	helpers.it("selects the recorded layout again after a Hyprland configuration reload (hyprland-reload-reselect)", function()
		local LayoutRegistry, deps, state = with_ergol({ OK_RUN, INSTALLED_RUN })
		deps.session_type = function() return "wayland" end
		deps.desktop_is = function(token) return token == "hyprland" end
		local handlers = {}
		deps.reload_watch = { start = function(handler) handlers[#handlers + 1] = handler; return true end }
		helpers.assert_true(LayoutRegistry.watch_session_reloads(deps), "the watch starts on Hyprland")
		helpers.assert_eq(#handlers, 1)
		state.files[LOCAL_DIR .. deps.settings.session_selection_file] = "ergol\n"
		local before = #state.runs
		handlers[1]()
		helpers.assert_eq(state.runs[before + 2].args[2], "activate", "the reload selects the layout again")
		helpers.assert_eq(arg_value(state.runs[before + 2].args, "--layout-id"), "ergol")
		for _, desktop in ipairs({ "gnome", "kde", "sway" }) do
			local Other, other_deps = with_ergol({})
			other_deps.session_type = function() return "wayland" end
			other_deps.desktop_is = function(token) return token == desktop end
			local started = false
			other_deps.reload_watch = { start = function() started = true; return true end }
			helpers.assert_eq(Other.watch_session_reloads(other_deps), false, desktop)
			helpers.assert_eq(started, false, desktop .. " has no Hyprland socket to watch")
		end
	end)

	-- Sway, niri, river... select a layout only in their own configuration file:
	-- the installer says so and the page names it, not a generic failure
	-- (wlroots-session-reason).
	helpers.it("names a compositor that selects its layout only in its own file (wlroots-session-reason)", function()
		local refused = { exit_code = 3, stderr = "", stdout = '{"ok": false, "verified": null, '
			.. '"detail": "this compositor selects its layout only in its own configuration file", "code": "session_unsupported"}\n' }
		local LayoutRegistry, deps = with_ergol({ OK_RUN, refused })
		deps.session_type = function() return "wayland" end
		deps.desktop_is = function(token) return token == "sway" end
		local result = run(function(done) LayoutRegistry.select("ergol", done, deps) end)
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(result.detail, LayoutRegistry.FAILURE_SESSION)
		local other = { exit_code = 3, stderr = "", stdout = '{"ok": false, "verified": null, "detail": "refused"}\n' }
		local Gnome, gnome_deps = with_ergol({ OK_RUN, other })
		gnome_deps.session_type = function() return "wayland" end
		gnome_deps.desktop_is = function(token) return token == "gnome" end
		helpers.assert_eq(run(function(done) Gnome.select("ergol", done, gnome_deps) end).detail,
			LayoutRegistry.FAILURE_SELECT, "a desktop with a setting that refused keeps the generic failure")
	end)

	helpers.it("restores nothing off X11, without a record or for a layout no longer installed (x11-layout-restore)", function()
		local LayoutRegistry, deps, state = with_ergol({})
		local path = LOCAL_DIR .. deps.settings.session_selection_file
		deps.session_type = function() return "wayland" end
		deps.desktop_is = function(token) return token == "gnome" end
		state.files[path] = "ergol\n"
		helpers.assert_eq(LayoutRegistry.restore_session_selection(nil, deps), false, "Wayland desktops keep their own setting")
		deps.session_type = function() return "x11" end
		state.files[path] = nil
		helpers.assert_eq(LayoutRegistry.restore_session_selection(nil, deps), false, "no record, nothing to load")
		state.files[path] = "bepo\n"
		helpers.assert_eq(LayoutRegistry.restore_session_selection(nil, deps), false, "a layout no longer installed is not loaded")
		helpers.assert_nil(state.files[path], "and its record is forgotten")
		helpers.assert_eq(#state.runs, 0, "no installer child ran")
	end)

	helpers.it("forgets the X11 selection when its layout is uninstalled (x11-layout-restore)", function()
		local LayoutRegistry, deps, state = with_ergol({ OK_RUN, INSTALLED_RUN })
		state.files[LOCAL_DIR .. deps.settings.session_selection_file] = "ergol\n"
		helpers.assert_true(run(function(done) LayoutRegistry.uninstall("ergol", done, deps) end).ok)
		helpers.assert_nil(state.files[LOCAL_DIR .. deps.settings.session_selection_file])
	end)

	helpers.it("installs a registry layout and a composed one on X11 with the Xorg permission only there (x11-layout-install)", function()
		for _, case in ipairs({ { "x11", true }, { "wayland", false } }) do
			local layout = registry_file("ergol/ergol.keylayout")
			local LayoutRegistry, deps, state = manager({
				served = { [INDEX_URL] = INDEX_TEXT, [ERGOL_URL] = layout },
				runs = { OK_RUN, INSTALLED_RUN },
			})
			deps.session_type = function() return case[1] end
			deps.desktop_is = function(token) return token == "gnome" end
			local result = run(function(done) LayoutRegistry.install("ergol", done, deps) end)
			helpers.assert_true(result.ok, tostring(result.extra))
			local args = state.runs[2].args
			helpers.assert_eq(args[2], "install")
			helpers.assert_eq(args[#args] == "--allow-xorg", case[2], case[1] .. ": registry install")
			local Local, local_deps, local_state = manager({ runs = { OK_RUN, INSTALLED_RUN } })
			local_deps.session_type = deps.session_type
			local_deps.desktop_is = deps.desktop_is
			local composed = run(function(done) Local.install_local(entry_of("ergol"), layout, done, local_deps) end)
			helpers.assert_true(composed.ok, tostring(composed.extra))
			local local_args = local_state.runs[2].args
			helpers.assert_eq(local_args[2], "install")
			helpers.assert_eq(local_args[#local_args] == "--allow-xorg", case[2], case[1] .. ": composed install")
		end
	end)

	helpers.it("keeps the other layouts when one installed entry is outdated (config-outdated-installed)", function()
		local stale = { id = "ergopti_v1", version = "1.0" }
		local LayoutRegistry, deps, state = manager({
			files = {
				[LOCAL_DIR .. "installed.json"] = Json.encode({ schema_version = 1,
					layouts = { ergol = entry_of("ergol"), ergopti_v1 = stale } }),
				[LOCAL_DIR .. "ergol.keylayout"] = registry_file("ergol/ergol.keylayout"),
			},
			runs = { OK_RUN, INSTALLED_RUN },
		})
		local warnings = {}
		local recorder = helpers.make_logger_stub()
		recorder.warn = function(_, fmt, ...) warnings[#warnings + 1] = string.format(fmt, ...) end
		local previous_logger = package.loaded["core.logger.engine.shim"]
		package.loaded["core.logger.engine.shim"] = recorder
		require("settings.engine.migration.outdated").reset_for_tests()
		local ok, err = pcall(function()
			local roots = LayoutRegistry.extension_roots(deps)
			helpers.assert_eq(#roots, 1, "the valid layout's extension still loads at startup")
			helpers.assert_true(LayoutRegistry.snapshot(deps).installed.ergol ~= nil, "the valid layout stays installed")
			helpers.assert_eq(#warnings, 1, table.concat(warnings, "\n"))
			helpers.assert_true(warnings[1]:find("'layouts.ergopti_v1' in '" .. LOCAL_DIR .. "installed.json'", 1, true)
				~= nil, warnings[1])
			local result = run(function(done) LayoutRegistry.uninstall("ergol", done, deps) end)
			helpers.assert_true(result.ok, tostring(result.extra))
			helpers.assert_eq(Json.decode(state.files[LOCAL_DIR .. "installed.json"]).layouts.ergopti_v1, stale,
				"a write keeps the entry the user was told to fix")
		end)
		package.loaded["core.logger.engine.shim"] = previous_logger
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("layout manager (Linux): number-row options, live", function()
	local APPLIED_RUN = { exit_code = 0, stdout = '{"ok": true, "verified": true, "detail": "loaded into the running X server"}\n', stderr = "" }
	local NOT_LOADED_RUN = { exit_code = 1, stdout = '{"ok": false, "verified": false, "detail": "not loaded: not_loaded", "code": "not_loaded"}\n', stderr = "" }

	--- An installed Ergo-L and a session of the given type and desktop.
	local function with_ergol(session, runs, desktop)
		local LayoutRegistry, deps, state = manager({
			files = {
				[LOCAL_DIR .. "installed.json"] = Json.encode({ schema_version = 1, layouts = { ergol = entry_of("ergol") } }),
				[LOCAL_DIR .. "ergol.keylayout"] = registry_file("ergol/ergol.keylayout"),
			},
			runs = runs,
		})
		deps.session_type = function() return session end
		deps.desktop_is = function(token) return (desktop or ""):find(token, 1, true) ~= nil end
		return LayoutRegistry, deps, state
	end

	--- The keysyms of one key in a symbols file, in level order.
	local function levels_of(symbols, key)
		local list = symbols:match("key <" .. key .. "> { type%[group1%] = \"[^\"]*\", %[([^%]]*)%]")
		local out = {}
		for item in (list or ""):gmatch("[^,%s]+") do out[#out + 1] = item end
		return out
	end

	local ROWS = { order = "symbols", edges = true }

	helpers.it("converts with the options, installs for Xorg and loads the layout into the running server (layout-rows-live)", function()
		local LayoutRegistry, deps, state = with_ergol("x11", { OK_RUN, INSTALLED_RUN, OK_RUN, APPLIED_RUN })
		local result = run(function(done) LayoutRegistry.apply_rows(nil, ROWS, done, deps) end)
		helpers.assert_true(result.ok, tostring(result.detail) .. " " .. tostring(result.extra))
		helpers.assert_eq(result.detail.id, "ergol")
		helpers.assert_eq(result.detail.rows.order, "symbols")
		helpers.assert_true(result.detail.rows.edges.applies)
		helpers.assert_eq(state.runs[2].args[2], "install")
		helpers.assert_eq(state.runs[2].args[#state.runs[2].args], "--allow-xorg", "Xorg is only allowed because the layout is loaded here")
		helpers.assert_eq(state.runs[4].args[2], "apply-x11")
		helpers.assert_eq(arg_value(state.runs[4].args, "--layout-id"), "ergol")
		-- Ergo-L types its digits unshifted; with the options the symbol is the unshifted level.
		local plain = levels_of(state.files[LOCAL_DIR .. "ergol/ergol.xkb"], "AE01")
		helpers.assert_eq(plain[1], "EuroSign", "symbols first: Ergo-L's Shift symbol of the 1 key is now unshifted")
		helpers.assert_eq(plain[3], "1", "symbols first: the digit is on Shift")
		helpers.assert_eq(LayoutRegistry.snapshot(deps).active, "ergol")
	end)

	helpers.it("keeps a layout loaded on X11 against the desktop, only once it is loaded (layout-rows-live)", function()
		-- GNOME and Plasma under X11 put their own layouts back on a new keyboard (W4).
		local LayoutRegistry, deps = with_ergol("x11", { OK_RUN, INSTALLED_RUN, OK_RUN, APPLIED_RUN })
		local kept = {}
		deps.keep_x11_layout = function(id) kept[#kept + 1] = id end
		helpers.assert_true(run(function(done) LayoutRegistry.apply_rows(nil, ROWS, done, deps) end).ok)
		helpers.assert_eq(kept, { "ergol" })
		local Refused, refused_deps = with_ergol("x11", { OK_RUN, INSTALLED_RUN, OK_RUN, OK_RUN })
		local refused_kept = {}
		refused_deps.keep_x11_layout = function(id) refused_kept[#refused_kept + 1] = id end
		local failed = run(function(done) Refused.apply_rows(nil, ROWS, done, refused_deps) end)
		helpers.assert_eq(failed.ok, false)
		helpers.assert_eq(refused_kept, {}, "a layout the server does not hold is not kept")
	end)

	helpers.it("refuses a session that cannot load a user layout live before anything is written (layout-rows-live)", function()
		for _, case in ipairs({ { "wayland", "sway" }, { "wayland", "niri" }, { "wayland", "" }, { "tty", "gnome" },
			{ "", "kde" }, { "x11-less", "hyprland" } }) do
			local session = case[1]
			local LayoutRegistry, deps, state = with_ergol(session, {}, case[2])
			local before = {}
			for path, text in pairs(state.files) do before[path] = text end
			local result = run(function(done) LayoutRegistry.apply_rows("ergol", ROWS, done, deps) end)
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(result.detail, LayoutRegistry.FAILURE_SESSION, session)
			helpers.assert_eq(#state.runs, 0, "no child runs")
			helpers.assert_eq(state.files, before, "nothing is written")
		end
	end)

	helpers.it("selects the new build through the GNOME, KDE or Hyprland setting on Wayland (layout-rows-live)", function()
		for _, desktop in ipairs({ "ubuntu:gnome", "kde", "hyprland" }) do
			local WAYLAND_RUN = { exit_code = 0, stdout = '{"ok": true, "verified": true, "slot": "ergol_live", "detail": "loaded"}\n', stderr = "" }
			local LayoutRegistry, deps, state = with_ergol("wayland", { OK_RUN, WAYLAND_RUN }, desktop)
			local result = run(function(done) LayoutRegistry.apply_rows(nil, ROWS, done, deps) end)
			helpers.assert_true(result.ok, tostring(result.detail) .. " " .. tostring(result.extra))
			helpers.assert_eq(result.detail.slot, "ergol_live")
			helpers.assert_eq(result.detail.rows.order, "symbols")
			helpers.assert_eq(#state.runs, 2, "one installer call converts nothing: the conversion is Lua")
			helpers.assert_eq(state.runs[2].args[2], "apply-wayland")
			helpers.assert_eq(arg_value(state.runs[2].args, "--layout-id"), "ergol")
			helpers.assert_eq(arg_value(state.runs[2].args, "--source-dir"), LOCAL_DIR .. "ergol")
			helpers.assert_eq(arg_value(state.runs[2].args, "--gnome-settle-ms"), nil,
				"GNOME switches through the Ergopti extension, with no settle time (gnome-runtime-switch)")
			helpers.assert_eq(levels_of(state.files[LOCAL_DIR .. "ergol/ergol.xkb"], "AE01")[1], "EuroSign")
			helpers.assert_eq(LayoutRegistry.snapshot(deps).active, "ergol")
			-- Only Hyprland forgets the runtime selection at the next session (hyprland-live-select).
			helpers.assert_eq(state.files[LOCAL_DIR .. deps.settings.session_selection_file],
				desktop == "hyprland" and "ergol\n" or nil, desktop)
		end
	end)

	helpers.it("reports the Wayland installer's closed code and keeps the session's own refusal (layout-rows-live)", function()
		for _, case in ipairs({ { "stale_keymap", "live_apply_failed" }, { "select_refused", "live_apply_failed" },
			{ "session_unsupported", "session_unsupported" } }) do
			local refused = { exit_code = 1, stderr = "",
				stdout = '{"ok": false, "verified": false, "detail": "not loaded", "code": "' .. case[1] .. '"}\n' }
			local LayoutRegistry, deps = with_ergol("wayland", { OK_RUN, refused }, "gnome")
			local failed, code
			LayoutRegistry.apply_rows("ergol", ROWS, function(ok, detail, _, _, live)
				failed, code = { ok = ok, detail = detail }, live
			end, deps)
			helpers.assert_eq(failed.ok, false)
			helpers.assert_eq(failed.detail, case[2], case[1])
			helpers.assert_eq(code, case[1])
		end
	end)

	helpers.it("names a missing source layout and an uninstalled one (layout-rows-live)", function()
		local LayoutRegistry, deps = manager({ files = { [LOCAL_DIR .. "installed.json"] = Json.encode({ schema_version = 1, layouts = {} }) } })
		deps.session_type = function() return "x11" end
		local none = run(function(done) LayoutRegistry.apply_rows(nil, ROWS, done, deps) end)
		helpers.assert_eq(none.detail, LayoutRegistry.FAILURE_NO_SOURCE)
		local missing = run(function(done) LayoutRegistry.apply_rows("ergol", ROWS, done, deps) end)
		helpers.assert_eq(missing.detail, LayoutRegistry.FAILURE_NOT_INSTALLED)
	end)

	helpers.it("reports the closed code of a load the server did not keep, and frees the slot (layout-rows-live)", function()
		local LayoutRegistry, deps = with_ergol("x11", { OK_RUN, INSTALLED_RUN, OK_RUN, NOT_LOADED_RUN,
			OK_RUN, INSTALLED_RUN, OK_RUN, APPLIED_RUN })
		local failed, code
		LayoutRegistry.apply_rows("ergol", ROWS, function(ok, detail, _, _, live)
			failed, code = { ok = ok, detail = detail }, live
		end, deps)
		helpers.assert_eq(failed.ok, false)
		helpers.assert_eq(failed.detail, LayoutRegistry.FAILURE_LIVE)
		helpers.assert_eq(code, "not_loaded")
		local again = run(function(done) LayoutRegistry.apply_rows("ergol", ROWS, done, deps) end)
		helpers.assert_true(again.ok, "the operation slot is free after a failure")
	end)

	helpers.it("keeps an inert choice and says why (layout-rows-live)", function()
		local LayoutRegistry, deps, state = with_ergol("x11", { OK_RUN, INSTALLED_RUN, OK_RUN, APPLIED_RUN })
		local result = run(function(done) LayoutRegistry.apply_rows("ergol", { order = "digits", edges = false }, done, deps) end)
		helpers.assert_true(result.ok)
		helpers.assert_eq(result.detail.rows.order, "native")
		helpers.assert_eq(result.detail.rows.reason, "already_digits_first")
		helpers.assert_eq(levels_of(state.files[LOCAL_DIR .. "ergol/ergol.xkb"], "AE01")[1], "1")
	end)
end)

helpers.describe("layout manager (Linux): what the package ships", function()
	helpers.it("finds the conversion data, the installer and the registry where package and checkout put them (layout-registry-convert)", function()
		local LayoutRegistry = helpers.load_module("layouts.engine.registry.registry")
		local settings = assert(LayoutRegistry.settings())
		local present = {
			["/pkg/linux/xkb_generation/data/key_sym.json"] = true,
			["/pkg/linux/xkb_installation/user_layout_installer.py"] = true,
			["/pkg/linux/" .. require("core.text._generated.repo_paths").ids["layouts.registry"] .. "/index.json"] = true,
		}
		local function exists(path) return present[path] == true end
		helpers.assert_eq(LayoutRegistry.converter_data_path("/pkg/linux", exists), CONVERTER_DATA)
		helpers.assert_eq(LayoutRegistry.installer_path("/pkg/linux", exists), INSTALLER)
		helpers.assert_eq(LayoutRegistry.bundled_dir("/pkg/linux", settings, exists), SHIPPED_DIR)
		local checkout = {
			["/repo/" .. require("core.text._generated.repo_paths").ids["ergoptia.linux"] .. "/" .. require("core.text.engine.repo_root").from_tree(XKB_INSTALLATION) .. "/user_layout_installer.py"] = true,
			["/repo/" .. require("core.text._generated.repo_paths").ids["ergoptia.linux"] .. "/" .. require("core.text.engine.repo_root").id_from_tree("layouts.registry", "index.json")] = true,
		}
		local function in_checkout(path) return checkout[path] == true end
		checkout["/repo/" .. require("core.text._generated.repo_paths").ids["ergoptia.linux"] .. "/" .. require("core.text.engine.repo_root").from_tree(XKB_GENERATION) .. "/data/key_sym.json"] = true
		helpers.assert_contains(LayoutRegistry.converter_data_path("/repo/" .. require("core.text._generated.repo_paths").ids["ergoptia.linux"], in_checkout),
			XKB_GENERATION .. "/data")
		helpers.assert_contains(LayoutRegistry.installer_path("/repo/" .. require("core.text._generated.repo_paths").ids["ergoptia.linux"], in_checkout),
			XKB_INSTALLATION .. "/user_layout_installer.py")
		helpers.assert_contains(LayoutRegistry.bundled_dir("/repo/" .. require("core.text._generated.repo_paths").ids["ergoptia.linux"], settings, in_checkout),
			"/" .. require("core.text._generated.repo_paths").ids["layouts.registry"] .. "/")
		helpers.assert_nil(LayoutRegistry.installer_path("/nowhere", function() return false end))
		helpers.assert_nil(LayoutRegistry.converter_data_path("/nowhere", function() return false end))
	end)

	helpers.it("finds the helpers a checkout install.sh puts below ~/.local/lib/ergopti/linux (layout-registry-convert)", function()
		-- The field report of 2026-11-25: install.sh from a checkout copied only the
		-- driver tree, so neither candidate existed and every layout failed.
		local LayoutRegistry = helpers.load_module("layouts.engine.registry.registry")
		local root = "/home/u/.local/lib/ergopti/linux"
		local present = {
			[root .. "/xkb_generation/data/key_sym.json"] = true,
			[root .. "/xkb_installation/user_layout_installer.py"] = true,
		}
		local function exists(path) return present[path] == true end
		helpers.assert_eq(LayoutRegistry.converter_data_path(root, exists), root .. "/xkb_generation/data")
		helpers.assert_eq(LayoutRegistry.installer_path(root, exists), root .. "/xkb_installation/user_layout_installer.py")
	end)

	helpers.it("says the installation lacks its layout tools instead of a conversion failure (layout-registry-convert)", function()
		for _, missing in ipairs({ "converter_data", "installer" }) do
			local LayoutRegistry, deps = manager({
				served = "offline",
				files = shipped_files(),
				runs = { OK_RUN, INSTALLED_RUN },
			})
			deps[missing] = nil
			local result = run(function(done) LayoutRegistry.install("ergopti", done, deps) end)
			helpers.assert_true(not result.ok, missing)
			helpers.assert_eq(result.detail, LayoutRegistry.FAILURE_HELPERS_MISSING,
				missing .. ": a missing helper is its own failure, which the page explains as a reinstall")
			helpers.assert_contains(result.extra, "not shipped with this driver")
		end
	end)
end)

require("tests.lua.layouts.offline_install_contract")(helpers, {
	manager = manager,
	run = run,
	index_url = INDEX_URL,
	index_text = INDEX_TEXT,
	layout_url = ERGOL_URL,
	layout_text = registry_file("ergol/ergol.keylayout"),
	logger = "core.logger.engine.shim",
})

require("tests.lua.layouts.installed_manager_contract")(helpers, Json, {
	manager = manager,
	run = run,
	entry = entry_of("ergol"),
	files = shipped_files,
	local_dir = LOCAL_DIR,
	probe_receipt = OK_RUN,
	install_receipt = INSTALLED_RUN,
})

require("tests.lua.layouts.installed_update_manager_contract")(helpers, Json, {
	manager = manager,
	run = run,
	entry = entry_of("ergol"),
	files = shipped_files,
	local_dir = LOCAL_DIR,
	probe_receipt = OK_RUN,
	install_receipt = INSTALLED_RUN,
})

require("tests.lua.layouts.installed_extension_manager_contract")(helpers, Json, {
	manager = manager,
	run = run,
	entry = entry_of("ergol"),
	files = shipped_files,
	local_dir = LOCAL_DIR,
	probe_receipt = OK_RUN,
	install_receipt = INSTALLED_RUN,
})

--- Isolates terminal registry shutdown from every other module's runner lifetime.
--- @param options table Existing registry filesystem/transport fixture options.
--- @param body function Receives the real registry and controlled physical helper ACK.
local function with_shutdown_owner(options, body)
	local modules = { "layouts.engine.registry.registry", "core.process.adapters.runner", "core.network.adapters.http_client", "core.fs.adapters.file_digest" }
	local previous = {}
	for _, name in ipairs(modules) do previous[name] = package.loaded[name] end
	local physical = { settled = true, stops = 0, http_cancels = 0, digest_cancels = 0 }
	package.loaded["core.process.adapters.runner"] = {
		shutdown = function() physical.stops = physical.stops + 1; return physical.settled end,
		is_settled = function() return physical.settled end,
	}
	package.loaded["core.network.adapters.http_client"] = { cancel = function(owner)
		helpers.assert_eq(owner, "layout_registry")
		physical.http_cancels = physical.http_cancels + 1
		if physical.on_cancel then physical.on_cancel() end
		return true -- Logical cancellation deliberately does not acknowledge helpers.
	end }
	package.loaded["core.fs.adapters.file_digest"] = { cancel = function(owner)
		helpers.assert_eq(owner, "layout_registry"); physical.digest_cancels = physical.digest_cancels + 1; return true
	end }
	local ok, err = xpcall(function()
		local registry, deps, state = manager(options)
		body(registry, deps, state, physical)
	end, debug.traceback)
	for _, name in ipairs(modules) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

helpers.describe("registry workflows lose publication authority at terminal shutdown", function()
	for _, phase in ipairs({ "probe", "installer" }) do
		helpers.it("(layout-helper-shutdown) fences a select callback during " .. phase, function()
			with_shutdown_owner({ files = { [LOCAL_DIR .. "installed.json"] = Json.encode({ schema_version = 1,
				layouts = { ergol = entry_of("ergol") } }) } }, function(registry, deps, state, physical)
				local pending, stages, callbacks = nil, 0, 0
				deps.run = function(_, args, _, done)
					stages = stages + 1
					if args[1] == "-c" and phase == "installer" then done(OK_RUN) else pending = done end
					return true
				end
				helpers.assert_true(registry.select("ergol", function() callbacks = callbacks + 1 end, deps))
				local busy = registry.snapshot(deps).busy
				helpers.assert_type(busy, "table")
				physical.settled = false
				physical.on_cancel = function() pending(phase == "probe" and OK_RUN or INSTALLED_RUN) end
				helpers.assert_eq(registry.shutdown(), false)
				pending(phase == "probe" and OK_RUN or INSTALLED_RUN)
				helpers.assert_eq(stages, phase == "probe" and 1 or 2, "canceled probe cannot start an installer")
				helpers.assert_eq(callbacks, 0)
				helpers.assert_eq(registry.snapshot(deps).active, "")
				helpers.assert_eq(registry.snapshot(deps).busy, busy, "logical cancellation cannot clear physical debt")
				local reset_ok = pcall(registry._reset)
				helpers.assert_eq(reset_ok, false, "test reset cannot erase terminal ownership")
				physical.settled = true
				helpers.assert_true(registry.shutdown())
				helpers.assert_nil(registry.snapshot(deps).busy)
				helpers.assert_eq(callbacks, 0)
				helpers.assert_eq(physical.http_cancels, 1); helpers.assert_eq(physical.digest_cancels, 1)
			end)
		end)
	end

	helpers.it("(layout-helper-shutdown) retired uninstall cannot delete files or publish a new record", function()
		local record = Json.encode({ schema_version = 1, layouts = { ergol = entry_of("ergol") } })
		with_shutdown_owner({ files = { [LOCAL_DIR .. "installed.json"] = record,
			[LOCAL_DIR .. "ergol.keylayout"] = "original layout" } }, function(registry, deps, state, physical)
			local pending, callbacks = nil, 0
			deps.run = function(_, args, _, done) if args[1] == "-c" then done(OK_RUN) else pending = done end; return true end
			helpers.assert_true(registry.uninstall("ergol", function() callbacks = callbacks + 1 end, deps))
			physical.settled = false
			helpers.assert_eq(registry.shutdown(), false)
			pending(INSTALLED_RUN)
			helpers.assert_eq(state.files[LOCAL_DIR .. "installed.json"], record)
			helpers.assert_eq(state.files[LOCAL_DIR .. "ergol.keylayout"], "original layout")
			helpers.assert_eq(#state.deleted, 0); helpers.assert_eq(callbacks, 0)
			physical.settled = true; helpers.assert_true(registry.shutdown())
		end)
	end)

	helpers.it("(layout-helper-shutdown) canceled catalogue reply cannot cache or restart installation", function()
		with_shutdown_owner({}, function(registry, deps, state, physical)
			local pending, requests, callbacks, writes = nil, 0, 0, 0
			deps.transport.get = function(_, _, _, done) requests = requests + 1; pending = done end
			deps.write = function() writes = writes + 1; return true end
			helpers.assert_true(registry.install("ergol", function() callbacks = callbacks + 1 end, deps))
			helpers.assert_eq(requests, 1)
			physical.on_cancel = function() pending(200, INDEX_TEXT, nil, { etag = '"late"' }) end
			helpers.assert_true(registry.shutdown())
			pending(200, INDEX_TEXT, nil, { etag = '"late"' })
			helpers.assert_eq(writes, 0); helpers.assert_eq(requests, 1)
			helpers.assert_eq(#state.runs, 0); helpers.assert_eq(callbacks, 0)
			for _, method in ipairs({ "install", "select", "uninstall" }) do
				helpers.assert_eq(registry[method]("ergol", function() callbacks = callbacks + 1 end, deps), false)
			end
			helpers.assert_eq(registry.refresh(function() callbacks = callbacks + 1 end, deps), false)
			helpers.assert_eq(callbacks, 0, "closed admission cannot publish a late business callback")
		end)
	end)

	helpers.it("(layout-helper-shutdown) canceled digest cannot advance acquisition or start conversion", function()
		with_shutdown_owner({ served = { [INDEX_URL] = INDEX_TEXT, [ERGOL_URL] = registry_file("ergol/ergol.keylayout") } }, function(registry, deps, state)
			local pending, callbacks, writes = nil, 0, 0
			local write = deps.write
			deps.write = function(...) writes = writes + 1; return write(...) end
			deps.transport.sha256 = function(_, done) pending = done end
			helpers.assert_true(registry.install("ergol", function() callbacks = callbacks + 1 end, deps))
			helpers.assert_type(pending, "function")
			local before = writes
			helpers.assert_true(registry.shutdown())
			pending(entry_of("ergol").sha256, nil)
			helpers.assert_eq(writes, before)
			helpers.assert_eq(#state.runs, 0); helpers.assert_eq(callbacks, 0)
		end)
	end)

	helpers.it("(layout-helper-shutdown) source read reentry cannot acquire an operation after shutdown", function()
		with_shutdown_owner({ files = { [LOCAL_DIR .. "installed.json"] = Json.encode({ schema_version = 1,
			layouts = { ergol = entry_of("ergol") } }) } }, function(registry, deps, state)
			local read, stopped, callbacks = deps.read, false, 0
			deps.read = function(path)
				if not stopped then stopped = true; helpers.assert_true(registry.shutdown()) end
				return read(path)
			end
			helpers.assert_eq(registry.select("ergol", function() callbacks = callbacks + 1 end, deps), false)
			helpers.assert_eq(#state.runs, 0); helpers.assert_eq(callbacks, 0)
			helpers.assert_nil(registry.snapshot(deps).busy)
		end)
	end)
end)

require("tests.lua.layouts.composer_contract")(helpers, Json, {
	name = "Linux",
	platform = "linux",
	shortcuts = "single",
	manager = manager,
	files = shipped_files,
	config_dir = "/cfg/",
	local_dir = LOCAL_DIR,
	installed_copy = LOCAL_DIR .. "composed.keylayout",
	registry_text = registry_file,
	-- The Python children are controlled: every one succeeds and is recorded.
	prepare = function(deps, state)
		deps.run = function(program, args, run_options, callback)
			state.runs[#state.runs + 1] = { program = program, args = args, timeout_ms = run_options.timeout_ms }
			callback(INSTALLED_RUN)
			return true
		end
	end,
	selections = function(state)
		local count = 0
		for _, item in ipairs(state.runs) do
			for _, value in ipairs(item.args) do
				if value == "activate" then count = count + 1 end
			end
		end
		return count
	end,
})

require("tests.lua.layouts.composer_check_contract")(helpers, Json, {
	name = "Linux",
	manager = manager,
	files = shipped_files,
	config_dir = "/cfg/",
	local_dir = LOCAL_DIR,
	installed_copy = LOCAL_DIR .. "composed.keylayout",
	-- The Python children are controlled: every one succeeds and is recorded.
	prepare = function(deps, state)
		deps.run = function(program, args, run_options, callback)
			state.runs[#state.runs + 1] = { program = program, args = args, timeout_ms = run_options.timeout_ms }
			callback(INSTALLED_RUN)
			return true
		end
	end,
	env = function(overrides)
		return helpers.load_module("layouts.engine.composer.check").env(overrides)
	end,
	selections = function(state)
		local count = 0
		for _, item in ipairs(state.runs) do
			for _, value in ipairs(item.args) do
				if value == "activate" then count = count + 1 end
			end
		end
		return count
	end,
	ready_step = "composer_ready=pass:verified",
	-- The installer runs on the app's own Python: without it the check skips.
	prerequisite_code = "python_missing",
	-- The installer is not run again for a composition that already exists.
	existing_ready_step = "composer_ready=info:not_reprobed",
	-- The installer installs the layout but could not verify it.
	readiness_failure = function(fresh)
		local registry, deps, state = fresh()
		deps.run = function(program, args, run_options, callback)
			state.runs[#state.runs + 1] = { program = program, args = args, timeout_ms = run_options.timeout_ms }
			callback({ exit_code = 0, stdout = '{"ok": true, "verified": false, "detail": "installed"}\n', stderr = "" })
			return true
		end
		return registry, deps, state
	end,
	readiness_failure_step = "composer_ready=fail:unverified",
})

helpers.describe("native installed-layout record publication", function()
	local cases = { "healthy", "stage_fifo", "stage_symlink", "stage_hardlink", "stage_regular", "stage_directory" }
	for _, boundary in ipairs({ "write", "close", "read", "read_close", "rename" }) do
		for _, refusal in ipairs({ "nil", "false", "throw" }) do cases[#cases + 1] = boundary .. "_" .. refusal end
	end
	for _, kind in ipairs(cases) do
		helpers.it("(layout-record-publication) preserves the production registry on " .. kind, function()
			local Shell = require("core.process.adapters.shell_runner")
			local folder = os.tmpname()
			assert(os.remove(folder)); assert(Shell.run(helpers.program("mkdir") .. " -m 700 -- " .. Shell.quote(folder)))
			local okay, detail = xpcall(function()
				local environment, directories = { "env" }, {}
				for _, pair in ipairs({ { "XDG_CONFIG_HOME", "config" }, { "XDG_DATA_HOME", "data" },
					{ "XDG_CACHE_HOME", "cache" }, { "XDG_STATE_HOME", "state" }, { "XDG_RUNTIME_DIR", "runtime" } }) do
					directories[#directories + 1] = Shell.quote(folder .. "/" .. pair[2])
					environment[#environment + 1] = pair[1] .. "=" .. Shell.quote(folder .. "/" .. pair[2])
				end
				assert(Shell.run(helpers.program("mkdir") .. " -m 700 -- " .. table.concat(directories, " ")))
				local fixture = helpers.driver_root() .. "/tests/fixtures/core/native_layout_registry_record.lua"
				helpers.assert_true(Shell.run(table.concat(environment, " ") .. " timeout --kill-after=2 10 "
					.. Shell.quote(assert(arg[-1])) .. " " .. Shell.quote(fixture) .. " " .. Shell.quote(folder) .. " " .. Shell.quote(kind)),
					"the actual public uninstall must retain other installed layouts across native failures")
				local file = assert(io.open(folder .. "/complete", "rb"))
				helpers.assert_eq(file:read("*a"), "complete"); assert(file:close())
			end, debug.traceback)
			assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(folder)))
			if not okay then error(detail, 0) end
		end)
	end
end)

helpers.describe("Ergopti Studio personal layouts (Linux registry)", function()
	helpers.it("keeps Ergopti Studio's personal layouts in the editor folder (studio-layout-store)", function()
		local LayoutRegistry, deps, state = manager()
		deps.config_dir = "/cfg/"
		deps.read_bounded = function(path) return state.files[path], state.files[path] and "ok" or "absent" end
		local text = '{"id":"user_mine","rows":{"KeyQ":["q",null,null,null]}}'
		local saved
		helpers.assert_true(LayoutRegistry.studio_save({ id = "user_mine", text = text },
			function(...) saved = { ... } end, deps))
		helpers.assert_true(saved[1], tostring(saved[2]) .. " " .. tostring(saved[3]))
		helpers.assert_true(state.files["/cfg/layout_sources/studio_layouts.json"] ~= nil)
		local listed
		helpers.assert_true(LayoutRegistry.studio_list(function(...) listed = { ... } end, deps))
		helpers.assert_eq(listed, { true, { text } })
		local removed
		helpers.assert_true(LayoutRegistry.studio_remove({ id = "user_mine" }, function(...) removed = { ... } end, deps))
		helpers.assert_true(removed[1])
	end)

	helpers.it("keeps one fingering profile as given and restores the defaults (studio-fingering-profile)", function()
		local LayoutRegistry, deps, state = manager()
		deps.config_dir = "/cfg/"
		deps.read_bounded = function(path) return state.files[path], state.files[path] and "ok" or "absent" end
		local loaded
		helpers.assert_true(LayoutRegistry.studio_profile_load(function(...) loaded = { ... } end, deps))
		helpers.assert_eq(loaded, { true }, "no saved profile is the defaults")
		local text = '{"id":"mine","fingers":{"Digit6":"right_index"},"home":{}}'
		local saved
		helpers.assert_true(LayoutRegistry.studio_profile_save({ text = text }, function(...) saved = { ... } end, deps))
		helpers.assert_true(saved[1], tostring(saved[3]))
		LayoutRegistry.studio_profile_load(function(...) loaded = { ... } end, deps)
		helpers.assert_eq(loaded, { true, text })
		for _, refused in ipairs({ {}, { text = "" }, { text = "[1]" }, { text = "{broken" } }) do
			LayoutRegistry.studio_profile_save(refused, function(...) saved = { ... } end, deps)
			helpers.assert_eq(saved[2], "studio_invalid_layout")
		end
		LayoutRegistry.studio_profile_load(function(...) loaded = { ... } end, deps)
		helpers.assert_eq(loaded, { true, text }, "a refused profile changes nothing")
		LayoutRegistry.studio_profile_save({ reset = true }, function(...) saved = { ... } end, deps)
		helpers.assert_true(saved[1])
		LayoutRegistry.studio_profile_load(function(...) loaded = { ... } end, deps)
		helpers.assert_eq(loaded, { true }, "reset restores the defaults")
		state.files["/cfg/layout_sources/studio_profile.json"] = "{broken"
		LayoutRegistry.studio_profile_load(function(...) loaded = { ... } end, deps)
		helpers.assert_eq(loaded[1], false)
		helpers.assert_eq(loaded[2], "studio_unreadable")
	end)

	helpers.it("keeps the editor's tabs and unsaved edits as given, refusing what is not one (studio-editor-workspace)", function()
		local LayoutRegistry, deps, state = manager()
		deps.config_dir = "/cfg/"
		deps.read_bounded = function(path, max_bytes)
			local text = state.files[path]
			if not text then return nil, "absent" end
			if #text > max_bytes then return nil, "too_large" end
			return text, "ok"
		end
		local loaded
		helpers.assert_true(LayoutRegistry.studio_workspace_load(function(...) loaded = { ... } end, deps))
		helpers.assert_eq(loaded, { true }, "no saved workspace is an empty one")
		local text = '{"schema":1,"active":0,"tabs":[{"text":"[layout]\\nid = \\"mine\\"\\n","dirty":true}]}'
		local saved
		helpers.assert_true(LayoutRegistry.studio_workspace_save({ text = text }, function(...) saved = { ... } end, deps))
		helpers.assert_true(saved[1], tostring(saved[3]))
		helpers.assert_true(state.files["/cfg/layout_sources/studio_workspace.json"] ~= nil, "kept in the source folder")
		LayoutRegistry.studio_workspace_load(function(...) loaded = { ... } end, deps)
		helpers.assert_eq(loaded, { true, text })
		for _, refused in ipairs({ {}, { text = "" }, { text = "[1]" }, { text = "{broken" } }) do
			LayoutRegistry.studio_workspace_save(refused, function(...) saved = { ... } end, deps)
			helpers.assert_eq(saved[2], "studio_invalid_layout")
		end
		LayoutRegistry.studio_workspace_load(function(...) loaded = { ... } end, deps)
		helpers.assert_eq(loaded, { true, text }, "a refused workspace changes nothing")
		state.files["/cfg/layout_sources/studio_workspace.json"] = "{broken"
		LayoutRegistry.studio_workspace_load(function(...) loaded = { ... } end, deps)
		helpers.assert_eq(loaded[2], "studio_unreadable")
		helpers.assert_eq(state.files["/cfg/layout_sources/studio_workspace.json"], "{broken",
			"a damaged workspace is never replaced by a load")
	end)

	helpers.it("reads back a document full of quotes up to its bound (studio-document-bound)", function()
		local LayoutRegistry, deps, state = manager()
		deps.config_dir = "/cfg/"
		deps.read_bounded = function(path, max_bytes)
			local text = state.files[path]
			if not text then return nil, "absent" end
			if #text > max_bytes then return nil, "too_large" end
			return text, "ok"
		end
		-- The file JSON-encodes the page's text, so each quote takes two bytes there.
		local text = '{"a":"' .. string.rep('\\"', 100000) .. '"}'
		local saved, loaded
		LayoutRegistry.studio_profile_save({ text = text }, function(...) saved = { ... } end, deps)
		helpers.assert_true(saved[1], tostring(saved[3]))
		LayoutRegistry.studio_profile_load(function(...) loaded = { ... } end, deps)
		helpers.assert_eq(loaded[1], true, tostring(loaded[3]))
		helpers.assert_eq(loaded[2], text)
	end)

	helpers.it("runs the layout editor's export step with the shipped bounds (lua-export-host)", function()
		local LayoutRegistry, deps = manager()
		local answer
		helpers.assert_true(LayoutRegistry.source_export_step({ step = "read", input = '{"xml":"<keyboard/>"}' },
			function(...) answer = { ... } end, deps))
		helpers.assert_true(answer[1], tostring(answer[3]))
		helpers.assert_eq(require("core.text.engine.json").decode(answer[2]).ok, false)
		LayoutRegistry.source_export_step({ step = "write", input = "{}" }, function(...) answer = { ... } end, deps)
		helpers.assert_eq(answer[1], false)
		helpers.assert_eq(answer[2], "target_export_refused")
	end)

	helpers.it("reads only a generated corpus file for the Studio page (studio-corpus-tables)", function()
		local LayoutRegistry, deps, state = manager()
		deps.config_dir, deps.shared_dir = "/cfg/", "/shared/"
		deps.read_bounded = function(path) return state.files[path], state.files[path] and "ok" or "absent" end
		local script = 'var LAYOUT_ANALYSIS_CORPORA = {}; LAYOUT_ANALYSIS_CORPORA["fr_swann"] = {};\n'
		state.files["/shared/ui/layout_analysis/_generated/corpus_fr_swann.js"] = script
		local read
		helpers.assert_true(LayoutRegistry.studio_corpus({ id = "fr_swann" }, function(...) read = { ... } end, deps))
		helpers.assert_eq(read, { true, script, "studio_corpus_unavailable" })
		-- An id can name no other file, and a corpus that is not shipped is refused.
		for _, id in ipairs({ "../../layouts/data/defaults", "fr/swann", "FR", "", "absent_corpus" }) do
			helpers.assert_true(LayoutRegistry.studio_corpus({ id = id }, function(...) read = { ... } end, deps))
			helpers.assert_eq(read[1], false, id)
			helpers.assert_eq(read[2], "studio_corpus_unavailable", id)
		end
	end)
end)
