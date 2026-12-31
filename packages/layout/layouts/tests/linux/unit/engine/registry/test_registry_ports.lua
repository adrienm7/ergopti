--- tests/unit/layouts/engine/registry/test_registry_ports.lua

--- ==============================================================================
--- MODULE: Layout Registry Native Ports (Linux)
--- DESCRIPTION:
--- The daemon's own collaborators, which every other registry test replaces:
--- the bounds and the owner of each request, the ETag that travels through a
--- file, git's three ways to fail, a record written only over the bytes it was
--- read from, and the settings a broken installation cannot give.
--- ==============================================================================

local helpers = require("tests.helpers")
local Stage = require("tests.support.layouts.engine.registry.registry_ports_stage")

local ETAG = Stage.DIR .. ".index.etag.download"
-- The registry folder the package ships below the driver, as the shared defaults name it.
local SHIPPED = "/driver/" .. (Stage.new()).settings().folder .. "/"
local MKDIR = "shell /trusted/mkdir -p '" .. Stage.DIR .. "' 2>/dev/null"

local function requests()
	helpers.it("bounds the index request and reads its ETag from curl's file", function()
		for _, case in ipairs({ { ' "e1"\n', { etag = '"e1"' } }, { " \n", {} }, { false, {} } }) do
			local _, stage = Stage.new()
			local answers, done = Stage.answers()
			stage.deps().transport.get("https://host/index.json", { Accept = "json" }, 3000, done)
			helpers.assert_eq(stage.trace, { MKDIR, "get https://host/index.json" })
			helpers.assert_eq(stage.request.headers, { Accept = "json" })
			helpers.assert_eq(stage.request.options, { timeout_ms = 3000, max_body_bytes = 2097152, owner = "layout_registry",
				https_only = true, follow_redirects = true, failure_log_level = "info", etag_save = ETAG })
			stage.files[ETAG] = case[1]
			stage.request.answer({ ok = true, status = 200, body = "{}" })
			helpers.assert_eq(answers, { { n = 5, 200, "{}", nil, case[2], nil } })
			helpers.assert_eq(stage.trace[3], "delete " .. ETAG, "no ETag outlives its request")
		end
	end)

	helpers.it("asks no ETag for a layout, nor without a folder to keep it", function()
		local _, stage = Stage.new()
		local answers, done = Stage.answers()
		stage.deps().transport.get("https://host/ergol.keylayout", {}, 1, done)
		helpers.assert_nil(stage.request.options.etag_save)
		stage.request.answer({ ok = false, status = 0, error = "timed out", failure_receipt = "receipt" })
		helpers.assert_eq(answers, { { n = 5, 0, nil, "timed out", {}, { receipt = "receipt", owner = "registry" } } })
		helpers.assert_eq(stage.trace, { "get https://host/ergol.keylayout" })
		_, stage = Stage.new({ shell_ok = false })
		stage.deps().transport.get("https://host/index.json", {}, 1, function() end)
		helpers.assert_nil(stage.request.options.etag_save)
		-- A successful answer has no failure to explain.
		_, stage = Stage.new()
		answers, done = Stage.answers()
		stage.deps().transport.get("https://host/a", {}, 1, done)
		stage.request.answer({ ok = true, status = 200, failure_receipt = "receipt" })
		helpers.assert_nil(answers[1][5])
	end)

	helpers.it("digests a text through a file it removes", function()
		local _, stage = Stage.new({ digest = { nil, "no sha256sum" } })
		local answers, done = Stage.answers()
		stage.deps().transport.sha256("text", done)
		local staged = Stage.DIR .. ".digest.tmp"
		helpers.assert_eq(stage.trace, { MKDIR, "write " .. staged, "digest " .. staged, "delete " .. staged })
		helpers.assert_eq(stage.digest_options, { timeout_ms = 30000, owner = "layout_registry" })
		helpers.assert_eq(answers, { { n = 2, nil, "no sha256sum" } })
		for _, refused in ipairs({ { shell_ok = false }, { write_ok = false } }) do
			_, stage = Stage.new(refused)
			answers, done = Stage.answers()
			stage.deps().transport.sha256("text", done)
			helpers.assert_eq(answers, { { n = 2, nil, "cannot stage " .. staged } })
			helpers.assert_nil(stage.digest_options)
		end
	end)

	helpers.it("tells an absent git from a git that failed", function()
		for name, case in pairs({
			changed = { { exit_code = 0, stdout = " M a\n" }, { n = 2, " M a\n", nil } },
			silent = { { exit_code = 0 }, { n = 2, "", nil } },
			absent = { { exit_code = -1, not_found = true, error = "ENOENT" }, { n = 2, nil, "git is not installed" } },
			failed = { { exit_code = 128, error = "exit 128", stderr = " not a repository\n" }, { n = 2, nil, "exit 128: not a repository" } },
			mute = { { exit_code = 1, error = "exit 1" }, { n = 2, nil, "exit 1" } },
			bounded = { { exit_code = 0, error = "output bound", stderr = "" }, { n = 2, nil, "output bound" } },
		}) do
			local _, stage = Stage.new()
			local answers, done = Stage.answers()
			stage.deps().registry_changes("/clone/", done)
			helpers.assert_eq(stage.trace, { "run git --no-optional-locks -C /clone/ status --porcelain --untracked-files=all -- ." })
			helpers.assert_eq(stage.child.options, { timeout_ms = 30000 })
			stage.child.answer(case[1])
			helpers.assert_eq(answers, { case[2] }, name)
		end
	end)
end

local function corpus()
	helpers.it("downloads a corpus text once, bounded, and answers once", function()
		local REPORT = { receipt = "receipt", owner = "corpus text" }
		for name, case in pairs({
			done = { { ok = true }, { n = 3, true } },
			failed = { { ok = false, error = "HTTP 404", failure_receipt = "receipt" }, { n = 3, false, "HTTP 404", REPORT } },
			lost = { "gone", { n = 3, false, "the request failed" } },
		}) do
			local _, stage = Stage.new()
			local answers, done = Stage.answers()
			stage.deps().studio_corpus_text.download("https://host/t", "/cache/t", 77, done)
			helpers.assert_eq(answers, {})
			stage.request.answer(case[1])
			stage.request.answer(case[1])
			helpers.assert_eq(answers, { case[2] }, name)
			helpers.assert_eq(stage.request.options, { timeout_ms = 30000, max_download_bytes = 77, owner = "layout_registry",
				https_only = true, failure_log_level = "info" })
		end
		for _, dispatched in ipairs({ false, "maybe" }) do
			local _, stage = Stage.new({ dispatched = dispatched })
			local answers, done = Stage.answers()
			stage.deps().studio_corpus_text.download("https://host/t", "/cache/t", 77, done)
			helpers.assert_eq(answers, { { n = 3, false, "the download was not dispatched" } })
		end
	end)

	helpers.it("keeps the texts in the cache folder and sizes regular files only", function()
		local _, stage = Stage.new()
		local ports = stage.deps().studio_corpus_text
		helpers.assert_eq(ports.cache_dir(), "/cache/")
		helpers.assert_eq({ ports.ensure_dir("/cache/x") }, { true })
		stage.shell_ok = false
		helpers.assert_eq({ ports.ensure_dir("/cache/x") }, { false, "mkdir failed" })
		helpers.assert_eq(stage.trace[1], "shell /trusted/mkdir -p '/cache/x' 2>/dev/null")
		for _, case in ipairs({ { { type = "file", size = 12 }, 12 }, { { type = "directory", size = 12 }, nil }, { nil, nil } }) do
			stage.with({ luv = { fs_stat = function() return case[1] end } }, function()
				helpers.assert_eq(ports.size("/cache/t"), case[2])
			end)
		end
	end)
end

local function files()
	helpers.it("replaces the record only over the bytes it holds", function()
		local RECORD = Stage.DIR .. "installed.json"
		local _, stage = Stage.new()
		local deps = stage.deps()
		helpers.assert_eq({ deps.write(RECORD, "new") }, { "replaced" })
		helpers.assert_eq(stage.replaced, { content = "new", expected = { status = "ok", content = "old" } })
		stage.inspected, stage.trace = { nil, "absent" }, {}
		helpers.assert_eq({ deps.write(RECORD, "new") }, { "replaced" })
		helpers.assert_eq({ stage.replaced.expected, stage.trace }, { { status = "absent" }, { "inspect " .. RECORD, "replace " .. RECORD } })
		stage.trace = {}
		for _, case in ipairs({ { "EACCES", "EACCES" }, { nil, "error" } }) do
			stage.inspected = { nil, "error", case[1] }
			helpers.assert_eq({ deps.write(RECORD, "new") }, { false, case[2] })
		end
		helpers.assert_eq(stage.trace, { "inspect " .. RECORD, "inspect " .. RECORD }, "an unread record is never replaced")
		helpers.assert_eq({ deps.write(Stage.DIR .. "a", "x") }, { true, "ENOSPC" }, "any other file is written plainly")
	end)

	helpers.it("runs every operation on the daemon's own collaborators when it is given none", function()
		local R, stage = Stage.new()
		stage.with(nil, function()
			helpers.assert_eq({ R.snapshot().installed, R.snapshot().capabilities.install_system.scope }, { {}, "listed" })
			helpers.assert_eq(#stage.logged.warn, 1, "a driver that ships no catalogue says so once")
			helpers.assert_contains(stage.logged.warn[1], "registry")
			local ABSENT = "the layout 'ergol' "
			for name, case in pairs({
				install = { { "../x" }, "unknown_layout", "'../x' is not a registry layout id" },
				install_system = { { "ergol" }, "unsupported_platform", "'ergol' cannot be installed for all users here" },
				uninstall = { { "ergol" }, "not_installed", ABSENT .. "was not installed here" },
				select = { { "ergol" }, "not_installed", ABSENT .. "is not installed" },
				install_local = { { {}, "text" }, "unknown_layout", "'nil' is not a layout id" },
			}) do
				local answers, done = Stage.answers()
				local arguments = case[1]
				arguments[#arguments + 1] = done
				helpers.assert_eq(R[name](arguments[1], arguments[2], arguments[3]), false, name)
				helpers.assert_eq({ #answers, answers[1][1], answers[1][2], answers[1][3] }, { 1, false, case[2], case[3] }, name)
			end
		end)
	end)

	helpers.it("lists the files of a folder, and tells an absent folder from an unreadable one", function()
		local _, stage = Stage.new()
		local deps = stage.deps()
		local entries = { { name = "a.toml", kind = "file" }, { name = "sub", kind = "directory" }, { name = "b.toml", kind = "file" } }
		for _, case in ipairs({ { { entries }, { { "a.toml", "b.toml" }, n = 2 } }, { { nil, "gone", "ENOENT" }, { n = 2 } },
			{ { nil, "denied", "EACCES" }, { n = 2, [2] = "denied" } }, { { nil, nil, "EACCES" }, { n = 2, [2] = "EACCES" } } }) do
			local answers, keep = Stage.answers()
			stage.with({ ["core.fs.engine.native_directory"] = { entries = function() return case[1][1], case[1][2], case[1][3] end } },
				function() keep(deps.list_names("/x")) end)
			helpers.assert_eq(answers[1], case[2])
		end
	end)
end

local function shipped_files()
	helpers.it("finds what the package ships below the driver, and hands on the rest", function()
		local _, stage = Stage.new({ source_run = "source run", files = { [SHIPPED .. "index.json"] = "{}",
			["/driver/xkb_generation/data/key_sym.json"] = "{}", ["/driver/xkb_installation/user_layout_installer.py"] = "",
			["/driver/xkb_system/xkb_installation/install.sh"] = "" } })
		local kept = nil
		stage.with({ ["layouts.engine.emulation.x11_layout_reapply"] = { arm = function(id) kept = id end } }, function()
			stage.deps().keep_x11_layout("ergol")
		end)
		helpers.assert_eq(kept, "ergol")
		local deps = stage.deps()
		helpers.assert_eq({ deps.local_dir, deps.local_source, deps.bundled_dir, deps.converter_data, deps.installer, deps.system_installer },
			{ Stage.DIR, "source run", SHIPPED, "/driver/xkb_generation/data",
				"/driver/xkb_installation/user_layout_installer.py", "/driver/xkb_system/xkb_installation/install.sh" })
		helpers.assert_contains(deps.keycodes, "/layouts/data/mac_keycodes.json")
		stage.trace = {}
		helpers.assert_eq({ deps.has_program("pkexec"), stage.trace }, { true, { "has pkexec true" } }, "an alias is no program")
		helpers.assert_eq({ deps.install_kind, stage.resolved }, { "package", "/driver/updater/engine/manager.lua" })
	end)

	helpers.it("ships nothing below a folder that holds nothing, and needs the paths manifest", function()
		local R = Stage.new()
		local asked = {}
		helpers.assert_nil(R.bundled_dir("/root", { folder = "a/b", index_file = "index.json" }, function(path) asked[#asked + 1] = path end))
		helpers.assert_eq(asked[1], "/root/a/b/index.json")
		local RepoPaths = require("core.text._generated.repo_paths")
		for _, lost in ipairs({ "ergoptia.linux", "ergopti.linux.xkb_generation", "ergopti.linux.xkb_installation" }) do
			local ids = {}
			for id, path in pairs(RepoPaths.ids) do if id ~= lost then ids[id] = path end end
			package.loaded["core.text._generated.repo_paths"] = { ids = ids }
			local loaded, problem = pcall(helpers.fresh_module, "layouts.engine.registry.registry")
			package.loaded["core.text._generated.repo_paths"] = RepoPaths
			helpers.assert_eq(loaded, false, lost)
			helpers.assert_contains(tostring(problem), "the paths manifest names no Linux driver or ergopti.linux.xkb_", lost)
			helpers.assert_contains(tostring(problem), " folder", lost)
		end
	end)

	helpers.it("names an unknown installation once, and asks for its kind once", function()
		for _, installer in ipairs({ 7, { resolve = "absent" } }) do
			local _, stage = Stage.new()
			helpers.assert_eq(stage.deps({ ["updater.engine.installer"] = installer }).install_kind, "unknown")
			helpers.assert_eq(stage.deps().install_kind, "unknown")
			helpers.assert_eq(#stage.logged.error, 1)
			helpers.assert_contains(stage.logged.error[1], "resolve", "what the module lacks is named")
		end
		local _, stage = Stage.new()
		local preload, name = package.preload, "updater.engine.installer"
		local missing = preload[name]
		preload[name] = function() error("controlled absence", 0) end
		stage.with(nil, function()
			package.loaded[name] = nil
			stage.deps({ [name] = false })
		end)
		preload[name] = missing
		helpers.assert_contains(tostring(stage.logged.error[1]), "controlled absence")
		_, stage = Stage.new()
		stage.deps()
		stage.resolved = nil
		stage.deps()
		helpers.assert_nil(stage.resolved)
	end)
end

local function settings()
	helpers.it("reads a failure code by its name, and raises on one nobody declares", function()
		local R, stage = Stage.new()
		helpers.assert_eq({ R.FAILURE_FOREIGN_FILE, R.FAILURE_UNSUPPORTED }, { "foreign_file", "unsupported_platform" })
		for _, name in ipairs({ "FAILURE_", "failure_busy", "OTHER", 7 }) do helpers.assert_nil(R[name]) end
		local function raised()
			local called, problem = pcall(function() return R.FAILURE_NOBODY end)
			helpers.assert_eq(called, false)
			helpers.assert_contains(tostring(problem), "registry.failures.nobody")
			helpers.assert_contains(tostring(problem), "test_registry_ports.lua", "the typo's own line is named")
			return tostring(problem)
		end
		helpers.assert_eq(raised():sub(-25), " registry.failures.nobody", "a readable file is given no other cause")
		local path = require("core.fs.engine.paths").shared("layouts/data/defaults.json")
		for _, text in ipairs({ '{"registry": {"failures": {"nobody": "Not A Code"}}}', '{"registry": {"failures": {"nobody": 3}}}',
			'{"registry": {}}', '{"registry": 1}' }) do
			stage.files[path] = text
			raised()
		end
		stage.files[path] = false
		helpers.assert_contains(raised(), "failures.nobody: common/layouts/data/defaults.json is unreadable")
	end)

	helpers.it("answers why the settings cannot be resolved", function()
		local shared = require("core.fs.engine.paths").shared
		for _, name in ipairs({ "layouts/data/defaults.json", "updater/data/defaults.json" }) do
			local R, stage = Stage.new()
			stage.files[shared(name)] = false
			local resolved, problem = R.settings()
			helpers.assert_nil(resolved)
			helpers.assert_contains(problem, name)
			helpers.assert_eq({ pcall(R.shipped_extension_root) }, { false, "common/" .. name .. " is unreadable" })
		end
		local R, stage = Stage.new()
		for _, updater in ipairs({ 7, { installed_channel = "dev" } }) do
			stage.with({ ["updater.engine.manager"] = updater }, function()
				local resolved, problem = R.settings()
				helpers.assert_nil(resolved)
				helpers.assert_contains(problem, "updater")
				helpers.assert_contains(problem, "no installed_channel")
			end)
		end
		stage.with({ ["updater.engine.manager"] = { installed_channel = function() return "dev" end } }, function()
			helpers.assert_eq(R.settings().branch, "dev")
		end)
		stage.files[shared("layouts/data/defaults.json")] = "{}"
		helpers.assert_eq({ R.composer_settings() }, { nil, "the layout defaults have no composer table" })
		helpers.assert_eq({ pcall(R.shipped_extension_root) }, { false, "layout defaults declare no registry table" })
		stage.files[shared("layouts/data/defaults.json")] = false
		local composer, problem = R.composer_settings()
		helpers.assert_nil(composer)
		helpers.assert_contains(problem, "unreadable")
	end)

	helpers.it("finds the shipped Ergopti extension without the updater", function()
		local R, stage = Stage.new({ files = { [SHIPPED .. "index.json"] = "{}", [SHIPPED .. "ergopti/manifest.toml"] = "" } })
		stage.with({ ["updater.engine.manager"] = "absent" }, function()
			helpers.assert_eq(R.shipped_extension_root(), { pack = SHIPPED .. "ergopti" })
		end)
		helpers.assert_eq(#stage.logged.warn, 0)
		stage.files[SHIPPED .. "ergopti/manifest.toml"] = nil
		helpers.assert_nil(R.shipped_extension_root())
		helpers.assert_eq(#stage.logged.warn, 1)
		helpers.assert_eq(R.shipped_extension_root({ settings = { ergopti_family = "fam" }, bundled_dir = "/b/", exists = function() return true end }),
			{ pack = "/b/fam" })
	end)
end

helpers.describe("layout registry ports: requests", requests)
helpers.describe("layout registry ports: corpus texts", corpus)
helpers.describe("layout registry ports: files", files)
helpers.describe("layout registry ports: shipped files", shipped_files)
helpers.describe("layout registry ports: settings", settings)
