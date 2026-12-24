--- tests/unit/layouts/ui/test_layout_manager_page_ports.lua

--- ==============================================================================
--- MODULE: Layout Manager Window — What The Page Is Handed
--- DESCRIPTION:
--- The shared bridge acts only through the collaborators the macOS host hands
--- it: what each one does, which window has it, and what the menu's bindings
--- add to it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.layout_manager_host")

--- Opens both windows and hands back their collaborators.
--- @param run function run(manager_deps, editor_deps, host, world)
--- @param bind function|nil bind(host) before the windows are built.
local function with_deps(run, bind)
	Fixture.with_host(function(host, world)
		if bind then bind(host) end
		assert(host.open() and host.open_studio())
		run(world.controllers[1].deps, world.controllers[2].deps, host, world)
	end)
end

helpers.describe("layout manager page ports: pushes", function()
	helpers.it("calls the page function of its own open window", function()
		with_deps(function(manager, editor, host, world)
			helpers.assert_eq(manager.push("receive", { a = 1 }), true)
			helpers.assert_eq(world.views[1].scripts[1], 'if(window.receive)window.receive({"a":1})')
			helpers.assert_eq(editor.push("receive", { a = 2 }), true)
			helpers.assert_eq(#world.views[1].scripts, 1)
			helpers.assert_eq(#world.views[2].scripts, 1)
			helpers.assert_eq(manager.push("receive", { bad = print }), false, "an unencodable payload")
			helpers.assert_eq(#world.errors, 1)
			world.refuse.script = true
			helpers.assert_eq(manager.push("receive", {}), false)
			helpers.assert_eq(#world.errors, 2)
			world.refuse.script = false
			host.close()
			helpers.assert_eq(manager.push("receive", {}), false, "a closed window receives nothing")
			helpers.assert_eq(#world.views[1].scripts, 1)
		end)
	end)

	helpers.it("runs corpus scripts in the open editor only", function()
		with_deps(function(manager, editor, host, world)
			helpers.assert_nil(manager.run_script, "the manager runs no corpus")
			helpers.assert_eq(editor.run_script("window.X=1"), true)
			helpers.assert_eq(world.views[2].scripts[1], "window.X=1")
			helpers.assert_eq(#world.errors, 0)
			world.refuse.script = true
			helpers.assert_eq(editor.run_script("window.X=2"), false)
			helpers.assert_eq(#world.errors, 1)
			world.refuse.script = false
			host.close_editor()
			helpers.assert_eq(editor.run_script("window.X=3"), false)
			helpers.assert_eq(#world.views[2].scripts, 1)
			helpers.assert_eq(host._controller_for(nil).deps.push("f", {}), false, "no window at all")
		end)
	end)

	helpers.it("gives each window the strings of its own page", function()
		with_deps(function(manager, editor, host, world)
			world.files["/shared/ui/layout_manager/strings.json"] = "M"
			world.files["/shared/ui/layout_editor_window/strings.json"] = "E"
			helpers.assert_eq(manager.strings().read, "M")
			helpers.assert_eq(manager.strings().title, "t:page.key")
			helpers.assert_eq(editor.strings().read, "E")
			helpers.assert_eq(host._page_strings().read, "M", "the manager's by default")
		end)
	end)

	helpers.it("gives each window only the ports of its page", function()
		with_deps(function(manager, editor, host)
			helpers.assert_eq(manager.editor_window, false)
			helpers.assert_eq(editor.editor_window, true)
			for _, port in ipairs({ "take_tab", "take_nav", "run_script", "read_keystats", "read_hotstrings",
				"read_corpus_text" }) do
				helpers.assert_nil(manager[port], port)
				helpers.assert_eq(type(editor[port]), "function", port)
			end
			helpers.assert_eq(type(manager.open_editor_window), "function")
			helpers.assert_nil(editor.open_editor_window)
			for _, port in ipairs({ "apply_nav", "emulate" }) do
				helpers.assert_nil(manager[port], port .. " is not offered before the menu binds it")
			end
			helpers.assert_true(host._controller_for ~= host._editor_controller_for)
			helpers.assert_eq(host._editor_controller_for({}).deps.editor_window, true)
		end)
	end)
end)

helpers.describe("layout manager page ports: actions", function()
	helpers.it("closes its own window and no successor", function()
		with_deps(function(manager, _, host, world)
			manager.close()
			helpers.assert_nil(host.window())
			helpers.assert_true(host.editor_window() ~= nil, "the editor stays")
			host.open()
			manager.close()
			helpers.assert_true(rawequal(host.window(), world.views[3]))
		end)
	end)

	helpers.it("opens a web address through the window factory", function()
		with_deps(function(manager, _, _, world)
			manager.open_url("https://example.test")
			helpers.assert_eq(world.urls, { "https://example.test" })
		end)
	end)

	helpers.it("opens the editor from the manager, on its editor tab", function()
		with_deps(function(manager, editor, host, world)
			editor.take_tab()
			host.close_editor()
			helpers.assert_eq(manager.open_editor_window(), true)
			helpers.assert_true(host.editor_window() ~= nil)
			helpers.assert_eq(world.controllers[3].deps.take_tab(), "edit")
			helpers.assert_nil(world.controllers[3].deps.take_tab(), "a tab is shown once")
		end)
	end)

	helpers.it("shows the tab or the navigation layer in an already open editor at once", function()
		with_deps(function(_, _, host, world)
			local editor = world.controllers[2]
			helpers.assert_eq(host.open_editor(), true)
			helpers.assert_eq(editor.shown_tab, 1)
			helpers.assert_eq(host.open_editor_on_nav({ karabiner = "facade" }), true)
			helpers.assert_eq(editor.shown_nav, 1)
			package.loaded["keyboard.engine.layers.nav_layer_save"] = { studio_nav = function(opts)
				return { text = opts.karabiner }
			end }
			helpers.assert_eq(editor.deps.take_nav(), { text = "facade" })
			helpers.assert_nil(editor.deps.take_nav(), "the layer is taken once")
		end)
	end)

	helpers.it("hands a navigation layer that cannot be read to the page as an error", function()
		with_deps(function(_, editor, host, world)
			host.open_editor_on_nav({})
			package.loaded["keyboard.engine.layers.nav_layer_save"] = { studio_nav = function() error("no layers", 0) end }
			helpers.assert_eq(editor.take_nav(), { error = "no layers" })
			helpers.assert_eq(#world.errors, 1)
		end)
	end)

end)

helpers.describe("layout manager page ports: what waits for a page or a binding", function()
	helpers.it("keeps a wanted tab for a window that is not open yet", function()
		Fixture.with_host(function(host, world)
			helpers.assert_eq(host.open_editor(), true)
			helpers.assert_eq(world.controllers[1].deps.take_tab(), "edit")
			helpers.assert_nil(world.controllers[1].deps.take_nav())
		end)
	end)

	helpers.it("forwards a changed layout once the menu listens", function()
		local changed = {}
		with_deps(function(manager, _, host)
			manager.layout_changed("a")
			host.set_layout_change_handler(function(id) changed[#changed + 1] = id end)
			manager.layout_changed("b")
			host.set_layout_change_handler(nil)
			manager.layout_changed("c")
			helpers.assert_eq(changed, { "b" })
		end)
	end)

	helpers.it("accepts only functions or nothing as bindings", function()
		Fixture.with_host(function(host)
			for _, setter in ipairs({ "set_nav_applier", "set_emulation_applier", "set_layout_change_handler",
				"set_extension_applier", "set_extension_reloader" }) do
				local ok, detail = pcall(function() host[setter]("not a function") end)
				helpers.assert_eq(ok, false, setter)
				helpers.assert_contains(tostring(detail), setter)
				helpers.assert_contains(tostring(detail), "test_layout_manager_page_ports", "the caller is blamed")
				host[setter](function() end)
				host[setter](nil)
			end
		end)
	end)
end)

helpers.describe("layout manager page ports: the menu's bindings", function()
	helpers.it("saves the navigation layer through the bound applier", function()
		local host_ref
		with_deps(function(manager, editor)
			local answers = {}
			local function done(result) answers[#answers + 1] = result end
			manager.apply_nav("a", done)
			editor.apply_nav("b", done)
			helpers.assert_eq(answers, { "saved a", "saved b" })
			host_ref.set_nav_applier(nil)
			manager.apply_nav("c", done)
			helpers.assert_eq(answers[3], { saved = false, applied = false, errors = {} }, "unbound meanwhile")
			helpers.assert_eq(#answers, 3)
		end, function(host)
			host_ref = host
			host.set_nav_applier(function(text) return "saved " .. text end)
		end)
	end)

	helpers.it("emulates through the bound preferences", function()
		local host_ref
		with_deps(function(manager)
			local answers = {}
			local function done(...) answers[#answers + 1] = { ... } end
			manager.emulate("x", done)
			helpers.assert_eq(answers[1], { true, "code-x" })
			host_ref.set_emulation_applier(nil)
			manager.emulate("x", done)
			helpers.assert_eq(answers[2], { false, "emulate_failed", "the layout emulation is not bound" })
			helpers.assert_eq(#answers, 2)
		end, function(host)
			host_ref = host
			host.set_emulation_applier(function(id) return true, "code-" .. id end)
		end)
	end)
end)

--- Runs `run` with the extension bindings and the recorded calls.
--- @param applied any What the live applier answers, "raise" to raise.
--- @param reloads any What the reloader answers, nil for no reloader.
local function with_extensions(applied, reloads, run)
	with_deps(function(manager, _, host, world)
		local calls = { applied = {}, reloaded = {}, changed = {} }
		if applied ~= nil then
			host.set_extension_applier(function(id)
				calls.applied[#calls.applied + 1] = id
				if applied == "raise" then error("scan failed") end
				return applied
			end)
		end
		if reloads ~= nil then
			host.set_extension_reloader(function(id) calls.reloaded[#calls.reloaded + 1] = id; return reloads end)
		end
		host.set_layout_change_handler(function(id) calls.changed[#calls.changed + 1] = id end)
		run(manager, calls, host, world)
	end)
end

helpers.describe("layout manager page ports: a layout's extension packs", function()
	helpers.it("applies them live, then reloads the emulation, without a driver reload", function()
		with_extensions(true, true, function(manager, calls, _, world)
			helpers.assert_eq(manager.reload_extensions("x"), true)
			helpers.assert_eq(calls.applied, { "x" })
			helpers.assert_eq(calls.changed, { "x" })
			helpers.assert_eq(calls.reloaded, {})
			helpers.assert_eq(#world.errors, 0)
		end)
	end)

	helpers.it("still succeeds live with nobody listening for the change", function()
		with_extensions(true, true, function(manager, calls, host)
			host.set_layout_change_handler(nil)
			helpers.assert_eq(manager.reload_extensions("x"), true)
			helpers.assert_eq(calls.reloaded, {})
		end)
	end)

	helpers.it("falls back to the driver reload and answers what it answered", function()
		local cases = { { false, true, true }, { "raise", true, true }, { "yes", true, true },
			{ false, false, false }, { false, "started", false }, { false, nil, false }, { nil, true, true } }
		for _, case in ipairs(cases) do
			with_extensions(case[1], case[2], function(manager, calls, _, world)
				local label = tostring(case[1]) .. "/" .. tostring(case[2])
				helpers.assert_eq(manager.reload_extensions("x"), case[3], label)
				helpers.assert_eq(#calls.changed, 0, label)
				helpers.assert_eq(#calls.reloaded, case[2] ~= nil and 1 or 0, label)
				helpers.assert_eq(#world.errors, 1, label)
			end)
		end
	end)
end)
