--- tests/unit/layouts/ui/test_layout_manager_page_reads.lua

--- ==============================================================================
--- MODULE: Layout Manager Window — What The Editor Reads
--- DESCRIPTION:
--- The files the layout editor opens through a native panel, and the reads of
--- the Studio: each one runs after the page's message returned and reaches
--- the owner of the data with the request it was given.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.layout_manager_host")

local DEFAULTS = "/shared/layouts/data/defaults.json"

--- Stubs the native panel and the source store, then picks a file.
--- @param options table { defaults?, path?, picked?, invalid? }
--- @param run function run(answers, seen, world)
local function pick(options, run)
	Fixture.with_host(function(host, world)
		local seen = { reads = 0 }
		world.files[DEFAULTS] = options.defaults
		package.loaded["layouts.engine.registry.registry"] = { FAILURE_INVALID = "invalid" }
		package.loaded["layouts.engine.composer.source_store"] = {
			settings = function(defaults)
				seen.defaults = defaults
				if options.invalid then return nil, "no limits" end
				return { pick_extension_list = "toml,keylayout" }
			end,
			read_picked = function(_, path, read)
				seen.reads, seen.path, seen.content = seen.reads + 1, path, read(path)
				return options.picked
			end,
		}
		package.loaded["core.ui.engine.dialog_util"] = { choose_layout_source = function(message, title, types)
			seen.dialog = { message, title, types }
			return options.path
		end }
		local answers = {}
		host._controller_for({}).deps.pick_source(function(answer) answers[#answers + 1] = answer end)
		run(answers, seen, world)
	end)
end

helpers.describe("layout manager page reads: opening a source file", function()
	helpers.it("reads the file chosen in a panel bounded by the shared defaults", function()
		local picked = { filename = "a.toml", text = "x" }
		pick({ defaults = '{"limit":3}', path = "/tmp/a.toml", picked = picked }, function(answers, seen, world)
			helpers.assert_eq(seen.defaults, { limit = 3 })
			helpers.assert_eq(seen.dialog,
				{ "t:layout_editor.pick_message", "t:layout_editor.pick_title", "toml,keylayout" })
			helpers.assert_eq(seen.path, "/tmp/a.toml")
			helpers.assert_eq(#answers, 1)
			helpers.assert_true(rawequal(answers[1], picked))
			helpers.assert_eq(world.told, {})
		end)
	end)

	helpers.it("answers nothing chosen when the panel is cancelled", function()
		pick({ defaults = "{}" }, function(answers, seen)
			helpers.assert_eq(answers, { {} })
			helpers.assert_eq(seen.reads, 0)
		end)
	end)

	helpers.it("answers the store's refusal of a chosen file", function()
		pick({ defaults = "{}", path = "/p", picked = { code = "too_big", detail = "9 MB" } }, function(answers, _, world)
			helpers.assert_eq(answers, { { code = "too_big", detail = "9 MB" } })
			helpers.assert_eq(world.told, { warn = 1 })
		end)
	end)

	helpers.it("opens no panel without usable defaults", function()
		for _, defaults in ipairs({ false, "{not json" }) do
			pick({ defaults = defaults or nil, invalid = true, path = "/p" }, function(answers, seen, world)
				helpers.assert_nil(seen.defaults)
				helpers.assert_nil(seen.dialog)
				helpers.assert_eq(answers, { { code = "invalid", detail = "no limits" } })
				helpers.assert_eq(#world.errors, 1)
			end)
		end
	end)
end)

--- Stubs the keystats owners and runs the editor's deferred read.
local function read_keystats(run)
	Fixture.with_host(function(host, world)
		local seen = { rev = 0 }
		package.loaded["metrics.engine.view.studio_ngrams"] = { read = function(options, on_done)
			seen.options, seen.on_done = options, on_done
		end }
		package.loaded["metrics.engine.journal.log_manager"] = { get_sqlite_path = function() return "/db" end }
		package.loaded["metrics.engine.reader.sqlite_reader"] = { read_studio_ngrams = "reader" }
		package.loaded["metrics.engine.reader.export"] = { get_db_rev = function() return seen.rev end }
		package.loaded["metrics.engine.studio_snapshot"] = { ports = function() return "snapshot" end }
		local done = function() end
		host.open_studio()
		world.controllers[1].deps.read_keystats(done)
		helpers.assert_nil(seen.options, "nothing is read inside the page message")
		helpers.assert_eq(world.deferred[1].name, "layout_manager.read_keystats")
		helpers.assert_eq(world.deferred[1].delay, 0)
		world.deferred[1].run()
		helpers.assert_true(rawequal(seen.on_done, done))
		run(seen.options, seen, world)
	end)
end

helpers.describe("layout manager page reads: the Studio", function()
	helpers.it("reads the local keystats store through its owners", function()
		read_keystats(function(options, _, world)
			helpers.assert_eq(options.path, "/db")
			helpers.assert_eq(options.read, "reader")
			helpers.assert_eq(options.snapshot, "snapshot")
			helpers.assert_eq(options.exists("/db"), false)
			world.files["/db"] = "data"
			helpers.assert_eq(options.exists("/db"), true)
			options.log("debug", "from the reader")
			helpers.assert_eq(world.debugs[#world.debugs], "from the reader")
		end)
	end)

	helpers.it("stamps an open store with its revision and a closed one with nothing", function()
		read_keystats(function(options, seen)
			helpers.assert_nil(options.stamp())
			seen.rev = 1
			helpers.assert_eq(options.stamp(), "1")
		end)
	end)

	helpers.it("defers the store read behind the saved one", function()
		read_keystats(function(options, _, world)
			local ran = 0
			options.defer(function() ran = ran + 1 end)
			helpers.assert_eq(ran, 0)
			helpers.assert_eq(world.deferred[2].delay, 0)
			helpers.assert_eq(world.deferred[2].name, "layout_manager.read_keystats_fresh")
			world.deferred[2].run()
			helpers.assert_eq(ran, 1)
		end)
	end)

	helpers.it("reads the hotstrings and the corpus texts after the message returned", function()
		Fixture.with_host(function(host, world)
			local asked = {}
			package.loaded["hotstrings.engine.catalogue.studio_ports"] = { read = function(sections, on_done)
				asked[#asked + 1] = { sections, on_done }
			end }
			package.loaded["layouts.engine.registry.registry"] = { studio_corpus_text = function(payload, on_done)
				asked[#asked + 1] = { payload, on_done }
			end }
			host.open_studio()
			local deps = world.controllers[1].deps
			local done = function() end
			deps.read_hotstrings("sections", done)
			deps.read_corpus_text("payload", done)
			helpers.assert_eq(#asked, 0)
			local names = { "layout_manager.read_hotstrings", "layout_manager.read_corpus_text" }
			for index, expected in ipairs({ "sections", "payload" }) do
				helpers.assert_eq(world.deferred[index].name, names[index])
				helpers.assert_eq(world.deferred[index].delay, 0)
				world.deferred[index].run()
				helpers.assert_eq(asked[index][1], expected)
				helpers.assert_true(rawequal(asked[index][2], done))
			end
		end)
	end)

	helpers.it("logs the bridge's messages at the level it names", function()
		Fixture.with_host(function(host, world)
			host._controller_for({}).deps.log("error", "refused %s", "x")
			helpers.assert_eq(world.errors, { "refused x" })
		end)
	end)
end)

helpers.describe("layout manager page reads: the menu commands", function()
	helpers.it("open their window once the menu has closed", function()
		for _, case in ipairs({ { "menu_command", "layout_manager.open", "window" },
			{ "editor_menu_command", "layout_manager.open_studio", "editor_window" } }) do
			Fixture.with_host(function(host, world)
				host[case[1]]()()
				helpers.assert_nil(host[case[3]](), "not inside the menu callback")
				helpers.assert_eq(world.deferred[1].delay, 7)
				helpers.assert_eq(world.deferred[1].name, case[2])
				world.deferred[1].run()
				helpers.assert_true(host[case[3]]() ~= nil, case[1])
			end)
		end
	end)
end)
