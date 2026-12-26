--- tests/unit/layouts/engine/registry/test_registry_production.lua

--- ==============================================================================
--- MODULE: Layout Registry: the Driver's Own Collaborators (macOS)
--- DESCRIPTION:
--- What the running driver gives the registry: its settings and folders, the
--- requests of the launcher's worker answered once, the git changes of a clone,
--- the folder listings, the corpus downloads, and each stored operation handed
--- to its store with the caller's payload.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Scope = require("tests.support.layouts.registry_engine_scope")
local Fixture = require("tests.support.layouts.registry_fixture")

local FILES, PATHS = "core.fs.adapters.file_system", "settings.engine.paths"

--- A module with some functions replaced.
local function over(name, changes) return setmetatable(changes, { __index = require(name) }) end

--- Runs a case over the production collaborators.
--- @param world table { get = the worker's answer, digest, git, listing, files = file system changes }
--- @param body function body(deps, registry, world, lines)
local function with_production(world, body)
	local files = world.files or {}
	files.expand_path = function(path) return (path:gsub("^~", "/Users/me")) end
	Scope.run(Fixture.MODULE, {
		[FILES] = over(FILES, files),
		[PATHS] = over(PATHS, { get_config_dir = function() return "/config/" end, cache_dir = function() return "/caches" end,
			ensure_dir = function(dir) return dir == "/caches/ok" end }),
		["core.network.adapters.managed_http_worker"] = { new = function(options)
			world.worker = options
			return { get = function(url, headers, done) world.request = { url, headers }; return world.get(done) end }
		end },
		["core.crypto.crypto"] = { sha256_bytes = function() return world.digest or "" end },
		["core.process.adapters.shell_runner"] = { run = function(program, arguments, done)
			world.command = { program, arguments }
			done(table.unpack(world.git, 1, 3))
		end },
		["core.fs.engine.dir"] = over("core.fs.engine.dir", { try_entries = function(dir)
			world.listed = dir
			return table.unpack(world.listing, 1, 3)
		end }),
	}, function(registry, lines) body(registry._default_deps(assert(registry.settings())), registry, world, lines) end)
end

local function request_cases()
	helpers.it("answers each request once with what the worker read", function()
		with_production({ get = function(done)
			done({ status = 200, body = "text", headers = { ETag = "e" } })
			done({ status = 500 })
			return true
		end }, function(deps, _, world)
			local answers = {}
			deps.transport.get("https://x/index.json", { A = "b" }, 1, function(...) answers[#answers + 1] = table.pack(...) end)
			helpers.assert_eq(answers, { { n = 5, 200, "text", nil, { ETag = "e" }, nil } })
			helpers.assert_eq(world.request, { "https://x/index.json", { A = "b" } })
			helpers.assert_eq(world.worker.timeout_sec, deps.settings.timeout_ms // 1000)
			world.get = function(done) done({ status = 404, failure_receipt = { phase = "x" } }); return true end
			deps.transport.get("https://x", {}, 1, function(...) answers[2] = table.pack(...) end)
			helpers.assert_eq(answers[2], { n = 5, 404, nil, nil, {}, nil }, "an HTTP answer is no network failure")
			world.get = function(done) world.finish = done; return true end
			deps.transport.get("https://x", {}, 1, function(...) answers[3] = table.pack(...) end)
			helpers.assert_nil(answers[3], "a request still running has no answer")
		end)
	end)

	helpers.it("names the cause of a request that got no answer", function()
		local receipt = require("core.network.engine.managed_http_protocol").failure_receipt("offline")
		with_production({ get = function(done)
			done({ status = 0, error = "exit 74", failure_receipt = receipt })
			return true
		end }, function(deps, _, world)
			local answer
			deps.transport.get("https://x", {}, 1, function(...) answer = table.pack(...) end)
			helpers.assert_eq({ answer[1], answer[3], answer[5].kind }, { 0, "exit 74", "offline" })
			helpers.assert_eq(world.worker.classify(receipt).kind, "offline")
		end)
	end)

	helpers.it("answers a request the worker refused or could not take", function()
		for _, case in ipairs({ { function() return false end, "not dispatched" }, { function() error("no launcher") end, "no launcher" },
			{ function() return "yes" end, "not dispatched" } }) do
			with_production({ get = case[1] }, function(deps)
				local answers = {}
				deps.transport.get("https://x", {}, 1, function(...) answers[#answers + 1] = table.pack(...) end)
				helpers.assert_eq({ #answers, answers[1][1], answers[1][2], answers[1][4], answers[1][5] }, { 1, 0, nil, {} })
				helpers.assert_contains(answers[1][3], "the registry request was refused: ")
				helpers.assert_contains(answers[1][3], case[2])
			end)
		end
	end)

	helpers.it("answers a digest, or that there is none", function()
		with_production({ digest = "abc" }, function(deps, _, world)
			local answer
			local function done(...) answer = table.pack(...) end
			deps.transport.sha256("text", done)
			helpers.assert_eq(answer, { n = 2, "abc", nil })
			world.digest = ""
			deps.transport.sha256("text", done)
			helpers.assert_nil(answer[1])
			helpers.assert_contains(answer[2], "digest is unavailable")
		end)
	end)

	helpers.it("asks the system's git for the changes of a clone", function()
		for _, case in ipairs({
			{ { true, " M index.json", "" }, { n = 2, " M index.json", nil } }, { { true, nil, nil }, { n = 2, "", nil } },
			{ { false, "", "fatal: no repo\n \n" }, { n = 2, nil, "fatal: no repo" } },
			{ { false, "", " \n" }, { n = 2, nil, "git did not run" } }, { { false, nil, nil }, { n = 2, nil, "git did not run" } },
		}) do
			with_production({ git = case[1] }, function(deps, _, world)
				local answer
				deps.registry_changes("/clone", function(...) answer = table.pack(...) end)
				helpers.assert_eq(answer, case[2])
				helpers.assert_eq(world.command[1], "/usr/bin/git")
				helpers.assert_eq({ world.command[2][2], world.command[2][3] }, { "-C", "/clone" })
			end)
		end
	end)
end

local function folder_cases()
	helpers.it("works in the user's folders and the app's own registry", function()
		with_production({}, function(deps, registry)
			helpers.assert_eq({ deps.local_dir, deps.layouts_dir }, { "/config/layouts/", "/Users/me/Library/Keyboard Layouts/" })
			helpers.assert_true(deps.exists(deps.bundled_dir .. "index.json"), "the shipped index is where the app keeps it")
			helpers.assert_type(deps.local_source, "boolean")
			helpers.assert_eq({ registry.shipped_extension_root(deps).pack }, { deps.bundled_dir .. deps.settings.ergopti_family })
		end)
		with_production({}, function(deps, registry, _, lines)
			deps.exists = function() return false end
			helpers.assert_nil(registry.shipped_extension_root(deps))
			helpers.assert_eq(Scope.count(lines, "warn"), 1)
		end)
	end)

	helpers.it("has no shipped registry when the shared tree cannot be found", function()
		Scope.run(Fixture.MODULE, {}, function(registry)
			local settings = assert(registry.settings())
			local Paths = require("core.fs.engine.paths")
			local root = Paths.shared_root
			Paths.shared_root = function() return nil end
			local ok, deps = pcall(registry._default_deps, settings)
			Paths.shared_root = root
			helpers.assert_true(ok, tostring(deps))
			helpers.assert_nil(deps.bundled_dir)
		end)
	end)

	helpers.it("names the shared defaults its settings could not read", function()
		for _, unreadable in ipairs({ "updater/data/defaults.json", "layouts/data/defaults.json" }) do
			Scope.run(Fixture.MODULE, { [FILES] = over(FILES, { read = function(path)
				if path:find(unreadable, 1, true) then return nil end
				return require("tests.support.source_file").read(path)
			end }) }, function(registry)
				local settings, err = registry.settings()
				helpers.assert_nil(settings)
				helpers.assert_contains(err, unreadable .. " is unreadable")
			end)
		end
	end)

	helpers.it("lists a folder, absent ones and unreadable ones apart", function()
		local present = { ["/there"] = true }
		with_production({ files = { exists = function(path) return present[path] == true end } }, function(deps, _, world)
			helpers.assert_eq(table.pack(deps.list_names("/none")), { n = 2, nil, nil })
			helpers.assert_nil(world.listed)
			world.listing = { { "a.toml" }, true }
			helpers.assert_eq(table.pack(deps.list_names("/there")), { n = 2, { "a.toml" }, nil })
			world.listing = { {}, false, "denied" }
			helpers.assert_eq(table.pack(deps.list_names("/there")), { n = 2, nil, "denied" })
			world.listing = { {}, false }
			helpers.assert_eq(select(2, deps.list_names("/there")), "cannot list /there")
		end)
	end)
end

local function corpus_cases()
	helpers.it("measures and places the corpus texts in the caches folder", function()
		local status
		with_production({ files = { path_status = function() return table.unpack(status, 1, 2) end } }, function(deps)
			local corpus = deps.studio_corpus_text
			helpers.assert_eq(corpus.cache_dir(), "/caches/")
			status = { "present", { mode = "file", size = 12 } }
			helpers.assert_eq(corpus.size("/caches/a"), 12)
			for _, other in ipairs({ { "absent", { mode = "file", size = 12 } }, { "present", nil }, { "present", { mode = "directory", size = 12 } } }) do
				status = other
				helpers.assert_nil(corpus.size("/caches/a"))
			end
			helpers.assert_eq(table.pack(corpus.ensure_dir("/caches/ok")), { n = 2, true, nil })
			local made, why = corpus.ensure_dir("/caches/no")
			helpers.assert_eq(made, false)
			helpers.assert_contains(why, "could not be created")
			local source = os.tmpname()
			helpers.assert_eq((corpus.rename(source, source .. ".moved")), true)
			helpers.assert_eq((os.remove(source .. ".moved")), true)
		end)
	end)

	helpers.it("writes a downloaded text only when it is whole and within its bound", function()
		local written
		with_production({ files = { write = function(path, text)
			written = { path, text }
			if path == "/readonly" then return false, "denied" end
			return true
		end } }, function(deps, _, world)
			for _, case in ipairs({
				{ { status = 200, body = "12345" }, "/a", true, nil, { "/a", "12345" } },
				{ { status = 200, body = "123456" }, "/a", false, "6 bytes", nil },
				{ { status = 200, body = nil }, "/a", false, "HTTP 200 ", nil },
				{ { status = 404, body = "no", error = "gone" }, "/a", false, "HTTP 404 gone", nil },
				{ { status = 200, body = "1" }, "/readonly", false, "cannot write /readonly: denied", { "/readonly", "1" } },
			}) do
				written = nil
				world.get = function(done) done(case[1]); return true end
				local answers = {}
				deps.studio_corpus_text.download("https://x/a", case[2], 5, function(...) answers[#answers + 1] = { ... } end)
				helpers.assert_eq({ #answers, answers[1][1] }, { 1, case[3] })
				if case[4] and case[4]:find("bytes") then helpers.assert_contains(answers[1][2], case[4])
				else helpers.assert_eq(answers[1][2], case[4]) end
				helpers.assert_eq(written, case[5])
			end
			helpers.assert_eq(world.request, { "https://x/a", {} })
		end)
	end)
end

local function store_cases()
	helpers.it("hands the editor's files and the Studio's layouts to their stores", function()
		Fixture.run({}, function(registry, deps, mac)
			deps.downloads_dir = function() return "/Downloads" end
			mac.files["/Downloads"] = ""
			local call = Fixture.call
			helpers.assert_eq({ call(registry.source_save, { filename = "mine.toml", text = "a = 1\n" }, deps)[1],
				registry.source_open(function() end, deps) }, { true, true })
			helpers.assert_eq(call(registry.source_open, deps)[1].text, "a = 1\n")
			helpers.assert_eq(call(registry.source_export, { filename = "mine.klc", data = "YQ==" }, deps)[4], "/Downloads/mine.klc")
			local text = Json.encode({ id = "perso", name = "Perso" })
			for _, answer in ipairs({ call(registry.studio_save, { id = "perso", text = text }, deps), call(registry.studio_list, deps),
				call(registry.studio_remove, { id = "perso" }, deps), call(registry.studio_corpus, { id = "none" }, deps) }) do
				helpers.assert_eq(answer.dispatched, true)
				helpers.assert_type(answer[1], "boolean")
			end
			helpers.assert_eq(call(registry.studio_corpus, { id = "none" }, deps)[1], false)
		end)
	end)

	helpers.it("hands the composer its page, a composition and its removal", function()
		Fixture.run({ shipped = true }, function(registry, deps)
			local page = Fixture.call(registry.composer_open, deps)
			helpers.assert_eq({ page.dispatched, page[1].shortcuts }, { true, "full" })
			for _, name in ipairs({ "composer_save", "composer_emulate" }) do
				local answer = Fixture.call(registry[name], { declaration = "{", keylayout = "" }, deps)
				helpers.assert_eq({ answer[1], type(answer[2]), answer.dispatched }, { false, "string", true }, name)
			end
			helpers.assert_eq(Fixture.call(registry.composer_remove, deps).dispatched, true)
			helpers.assert_eq(table.pack(registry.composer_copy(deps)), { n = 2, nil, nil }, "none is stored")
			local settings = registry.composer_settings()
			helpers.assert_type(settings.id, "string")
		end)
	end)

	helpers.it("keeps its stores in the driver's configuration folder and reads the installed copy", function()
		Fixture.run({ installed = true, scope = { [PATHS] = over(PATHS, { get_config_dir = function() return "/own/" end }) } },
			function(registry, deps, mac)
				deps.config_dir = nil
				helpers.assert_eq(Fixture.call(registry.source_save, { filename = "mine.toml", text = "a = 1\n" }, deps)[1], true)
				helpers.assert_eq(mac.files["/own/layout_sources/mine.toml"], "a = 1\n")
				local settings = registry.composer_settings()
				mac.files["/own/" .. settings.folder .. "/" .. settings.keylayout_file] = "<keyboard/>"
				local read = deps.read
				deps.read = function(path) mac.last_read = path; return read(path) end
				registry.composer_copy(deps)
				helpers.assert_contains(mac.last_read, "/own/" .. settings.folder)
				helpers.assert_eq(registry.read_local_copy("demo", deps), mac.text)
			end)
	end)

	helpers.it("works on the driver's own collaborators when a caller gives none", function()
		with_production({ files = { read = function(path)
			if path:sub(1, 8) == "/config/" then return "{" end
			return require("tests.support.source_file").read(path)
		end, exists = function() return true end } }, function(_, registry)
			local function answer(operation, ...)
				local result
				local arguments = table.pack(...)
				arguments[arguments.n + 1] = function(...) result = { ... } end
				operation(table.unpack(arguments, 1, arguments.n + 1))
				return result[2]
			end
			helpers.assert_eq({ answer(registry.install, "demo"), answer(registry.uninstall, "demo"),
				answer(registry.install_local, { id = "demo" }, "text") }, { "record_failed", "record_failed", "record_failed" })
			helpers.assert_eq({ answer(registry.select, "demo"), answer(registry.add_source, "demo") }, { "not_installed", "not_installed" })
			helpers.assert_eq(registry.picker(), { layouts = {}, active = "" })
			helpers.assert_type(registry.snapshot().record_error, "string")
		end)
	end)
end

helpers.describe("layout registry in the driver: requests and processes", request_cases)
helpers.describe("layout registry in the driver: folders", folder_cases)
helpers.describe("layout registry in the driver: the Studio's corpus texts", corpus_cases)
helpers.describe("layout registry in the driver: its stores", store_cases)
