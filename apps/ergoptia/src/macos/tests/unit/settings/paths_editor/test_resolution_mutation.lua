--- tests/unit/settings/paths_editor/test_resolution_mutation.lua

--- ==============================================================================
--- MODULE: Paths Editor Initialization And Picker Guards
--- DESCRIPTION:
--- Initialization refusals, folder persistence and the native folder picker of
--- settings/ui/menu/paths.lua over recording ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.settings.paths_editor_ports")

local SCOPE = Ports.SCOPE
local with_editor = Ports.with_editor
local messages = Ports.messages





-- ======================================
-- ======================================
-- ======= 1/ Init And Public API =======
-- ======================================
-- ======================================

local function register_initialization()
	helpers.it("refuses bad arguments with a named error", function()
		with_editor(nil, function(editor, world)
			for _, case in ipairs({ { nil, world.reload }, { "", world.reload }, { 4, world.reload } }) do
				helpers.assert_eq(editor.init(case[1], case[2]), false)
			end
			helpers.assert_eq(messages(world, "error"), {
				"M.init(): base_dir must be a non-empty string — editor unavailable.",
				"M.init(): base_dir must be a non-empty string — editor unavailable.",
				"M.init(): base_dir must be a non-empty string — editor unavailable." })
			world.lines = {}
			helpers.assert_eq(editor.init("/base/", "no"), false)
			helpers.assert_eq(messages(world, "error"), { "M.init(): reload_fn must be a function — editor unavailable." })
			helpers.assert_eq(editor.is_initialized(), false)
		end)
	end)

	helpers.it("logs a start and success pair once and ignores a second call", function()
		with_editor(nil, function(editor, world)
			helpers.assert_eq(editor.init("/base/", world.reload), true)
			helpers.assert_eq(editor.is_initialized(), true)
			helpers.assert_eq(world.lines, {
				{ "start", SCOPE, "Initializing paths editor…" },
				{ "success", SCOPE, "Paths editor initialized." } })
			helpers.assert_eq(world.inits, {}, "an initialized resolver is not initialized again")
			world.lines = {}
			helpers.assert_eq(editor.init("/base/", world.reload), false)
			helpers.assert_eq(messages(world, "warn"), { "M.init() called more than once — ignoring duplicate call." })
		end)
	end)

	helpers.it("requires a resolver that can say whether it is initialized", function()
		with_editor(nil, function(editor, world)
			package.loaded["settings.engine.paths"].is_initialized = nil
			helpers.assert_eq(editor.init("/base/", world.reload), false)
			helpers.assert_eq(messages(world, "error"), { "M.init(): ConfigPaths.is_initialized is unavailable." })
		end)
	end)

	helpers.it("initializes an uninitialized resolver with the driver folder", function()
		with_editor(nil, function(editor, world)
			world.initialized = false
			helpers.assert_eq(editor.init("/base/", world.reload), true)
			helpers.assert_eq(world.inits, { "/base/" })
		end)
	end)

	helpers.it("fails when the resolver raises or stays uninitialized", function()
		for _, case in ipairs({
			{ effect = function() end, detail = "nil" },
			{ effect = function() error("no home") end, detail = "no home" },
		}) do
			with_editor(nil, function(editor, world)
				world.initialized = false
				world.init_effect = case.effect
				helpers.assert_eq(editor.init("/base/", world.reload), false)
				local errors = messages(world, "error")
				helpers.assert_true(errors[1]:find("^M%.init%(%): ConfigPaths initialization failed: ") ~= nil, errors[1])
				helpers.assert_true(errors[1]:find(case.detail, 1, true) ~= nil, errors[1])
				helpers.assert_eq(errors[1]:sub(-1), ".")
				helpers.assert_eq(editor.is_initialized(), false)
			end)
		end
	end)

	helpers.it("fails when a raising resolver nevertheless reports ready", function()
		with_editor(nil, function(editor, world)
			world.initialized = false
			world.init_effect = function() world.initialized = true; error("half done") end
			helpers.assert_eq(editor.init("/base/", world.reload), false)
		end)
	end)
end

local function register_resolver_answers()
	helpers.it("answers resolver reads and refuses to open before init", function()
		with_editor(nil, function(editor, world)
			helpers.assert_eq(editor.get("ConfigTomlPath"), "/get/ConfigTomlPath")
			helpers.assert_eq(editor.get_config_dir(), "/cfg/")
			helpers.assert_eq(editor.get_default_config_dir(), "/def/cfg/")
			helpers.assert_eq(editor.open_editor(), false)
			helpers.assert_eq(world.lines,
				{ { "error", SCOPE, "'open_editor' called before M.init() — path editor not initialized." } })
			helpers.assert_eq(world.shown, {})
		end)
	end)

	helpers.it("persists a folder for the wizard without reloading", function()
		with_editor(nil, function(editor, world)
			helpers.assert_eq({ editor.persist_config_dir_for_wizard("/new/") }, { true, true })
			helpers.assert_eq(world.saves, { { "config", "/new/" } })
			world.set_result = { false }
			helpers.assert_eq({ editor.persist_config_dir_for_wizard("/new/") }, { true, false })
			world.set_result = { "truthy" }
			helpers.assert_eq({ editor.persist_config_dir_for_wizard("/new/") }, { true, false })
			world.set_result = { false, "disk full" }
			helpers.assert_eq({ editor.persist_config_dir_for_wizard(nil) }, { false, "disk full" })
			world.set_result = { false, 5 }
			helpers.assert_eq({ editor.persist_config_dir_for_wizard(nil) }, { false, "5" })
			world.set_raises = true
			local persisted, detail = editor.persist_config_dir_for_wizard("/x/")
			helpers.assert_eq(persisted, false)
			helpers.assert_true(detail:find("write exploded", 1, true) ~= nil and detail:find("traceback", 1, true) ~= nil,
				detail)
		end)
	end)
end

helpers.describe("paths editor initialization", function()
	register_initialization()
	register_resolver_answers()
end)





-- ================================
-- ================================
-- ======= 2/ Folder Picker =======
-- ================================
-- ================================

local function register_picker_start()
	helpers.it("opens at the current folder with the translated prompt", function()
		with_editor(nil, function(editor, world)
			helpers.assert_eq(editor.pick_config_dir("/given/dir/"), "/picked/dir/")
			local script = world.pickers[1]
			helpers.assert_true(script:find('choose folder with prompt "t:menu.paths.pick_prompt" '
				.. 'default location ((POSIX file "/given/dir/") as alias)', 1, true) ~= nil, script)
			helpers.assert_true(script:find("return POSIX path of r", 1, true) ~= nil)
			helpers.assert_true(script:find('on error\n%s*return ""\n%s*end try') ~= nil, "a cancel answers empty")
			helpers.assert_eq(world.stats, { "/given/dir/" })
			helpers.assert_eq(world.lines,
				{ { "debug", SCOPE, "Folder picker completed (ok=true, result_type=string)." } })
		end)
	end)

	helpers.it("escapes both AppleScript literals and accepts a given prompt", function()
		with_editor(nil, function(editor, world)
			editor.pick_config_dir('/we"ird/', 'say "hi"')
			helpers.assert_true(world.pickers[1]:find('with prompt "say \\"hi\\"" default location ((POSIX file '
				.. '"/we\\"ird/")', 1, true) ~= nil, world.pickers[1])
		end)
	end)

	helpers.it("uses an empty prompt when the translation is missing", function()
		with_editor(nil, function(editor, world)
			world.i18n_get = function() return nil end
			editor.pick_config_dir("/g/")
			helpers.assert_true(world.pickers[1]:find('with prompt "" default location', 1, true) ~= nil)
		end)
	end)

	helpers.it("falls back to the current config folder, then to the root", function()
		with_editor(nil, function(editor, world)
			editor.pick_config_dir(nil)
			editor.pick_config_dir("")
			editor.pick_config_dir(12)
			helpers.assert_eq(world.stats, { "/cfg/", "/cfg/", "/cfg/" })
			world.current = nil
			editor.pick_config_dir(nil)
			helpers.assert_eq(world.stats[4], "/")
		end)
	end)

	helpers.it("opens the containing folder of a path without a trailing separator", function()
		with_editor(nil, function(editor, world)
			editor.pick_config_dir("/a/b/c")
			editor.pick_config_dir("bare")
			helpers.assert_eq(world.stats, { "/a/b/", "bare" })
		end)
	end)

	helpers.it("starts at home, then the root, when the folder is not a directory", function()
		for _, attributes in ipairs({ false, { mode = "file" }, "raise" }) do
			with_editor(nil, function(editor, world)
				world.attributes = attributes
				editor.pick_config_dir("/gone/")
				helpers.assert_true(world.pickers[1]:find('(POSIX file "/Users/tester")', 1, true) ~= nil,
					world.pickers[1])
				world.home = nil
				editor.pick_config_dir("/gone/")
				helpers.assert_true(world.pickers[2]:find('(POSIX file "/")', 1, true) ~= nil, world.pickers[2])
			end)
		end
	end)
end

local function register_picker_answers()
	helpers.it("reports a refused native script without reading its diagnostic", function()
		for _, ok in ipairs({ false, "yes" }) do
			with_editor(nil, function(editor, world)
				world.picker = { ok, "/looks/like/a/dir", '"/raw/dir"' }
				helpers.assert_eq(editor.pick_config_dir("/g/"), nil)
				helpers.assert_eq(messages(world, "error"),
					{ "Native configuration-folder picker failed; diagnostic content withheld." })
			end)
		end
	end)

	helpers.it("reads the result, then the raw descriptor, trimming both", function()
		local cases = {
			{ { true, "/a b/ \r\n" }, "/a b/" },
			{ { true, "/no/slash" }, "/no/slash/" },
			{ { true, "", '"/raw/quoted/ "' }, "/raw/quoted/" },
			{ { true, nil, "/raw/bare  " }, "/raw/bare/" },
			{ { true, 4, "/raw/number" }, "/raw/number/" },
			{ { true, "", "" }, nil },
			{ { true, "", '"  "' }, nil },
			{ { true, nil, nil }, nil },
			{ { true, {}, 7 }, nil },
		}
		for _, case in ipairs(cases) do
			with_editor(nil, function(editor, world)
				world.picker = case[1]
				helpers.assert_eq(editor.pick_config_dir("/g/"), case[2])
			end)
		end
	end)
end

helpers.describe("paths editor folder picker", function()
	register_picker_start()
	register_picker_answers()
end)
