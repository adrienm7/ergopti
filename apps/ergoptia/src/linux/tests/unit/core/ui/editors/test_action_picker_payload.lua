--- tests/unit/core/ui/editors/test_action_picker_payload.lua

--- ==============================================================================
--- MODULE: Action Picker Payload and Push (Linux)
--- DESCRIPTION:
--- What the picker's page receives once it is ready: its words, the binding's
--- current action, the catalogue and the editors' choices. A push that cannot
--- reach its page says why in the log, and a message the page never sends is
--- reported rather than ignored.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_picker = require("tests.unit.core.ui.editors.action_picker_window").with_picker

helpers.describe("action picker payload (Linux)", function()
	helpers.it("carries the words of the page in the user's language", function()
		with_picker(function(bridge)
			local payload = bridge.build_init_payload({ items = {} })
			local expected = { title = "", label = "<dialog.action_picker.label>", current = "none", allowNative = false,
				nativeLabel = "", noneLabel = "<dialog.action_picker.disabled>",
				searchPlaceholder = "<dialog.action_picker.search>", noResults = "<dialog.action_picker.no_results>",
				cancelLabel = "<button.cancel>", executableSyntax = "posix", commandIsPrimary = false }
			for field, value in pairs(expected) do helpers.assert_eq(payload[field], value, field) end
			helpers.assert_eq(payload.items, {})
			helpers.assert_eq(payload.programProviders, nil)
			helpers.assert_eq(payload.programProviderStrings.label, "<dialog.action_picker.program_provider_label>")
		end)
	end)

	helpers.it("carries what the opener asked for", function()
		with_picker(function(bridge)
			local heading = { type = "heading", level = 1, text = "Own" }
			local payload = bridge.build_init_payload({ title = "Left tap", label = "Pick", current = "copy", allow_native = true,
				native_label = "As typed", items = { heading }, send_vocabulary = { "v" }, parameter_strings = { ask = "?" },
				prompt_choices = { "p" }, vision_choices = { "o" }, language_choices = { "ui" }, default_count = 3,
				edit_current_label = "Edit" })
			local expected = { title = "Left tap", label = "Pick", current = "copy", allowNative = true, nativeLabel = "As typed",
				items = { heading }, sendVocabulary = { "v" }, parameterStrings = { ask = "?" }, promptChoices = { "p" },
				visionChoices = { "o" }, languageChoices = { "ui" }, defaultCount = 3, editCurrentLabel = "Edit" }
			for field, value in pairs(expected) do helpers.assert_eq(payload[field], value, field) end
			helpers.assert_eq(bridge.build_init_payload({ allow_native = "yes", items = {} }).allowNative, false)
		end)
	end)

	helpers.it("lists the catalogue when the opener names no list", function()
		local catalogue = { { type = "action", id = "copy", label = "Copy" } }
		with_picker(function(bridge)
			helpers.assert_eq(bridge.build_init_payload().items, catalogue)
			helpers.assert_eq(bridge.build_init_payload("a text").items, catalogue)
			helpers.assert_eq(bridge.build_init_payload({ items = "a text" }).items, catalogue)
		end, { ["gestures.engine.manager"] = { get_picker_items = function() return catalogue end } })
	end)

	for name, registry in pairs({ ["cannot load"] = false, ["has no picker list"] = {} }) do
		helpers.it("shows no action and says so when the registry " .. name, function()
			with_picker(function(bridge, fixture)
				helpers.assert_eq(bridge.build_init_payload().items, {})
				helpers.assert_eq(fixture.logged("error bridge.action_picker Cannot build the action catalogue"), 1)
			end, { ["gestures.engine.manager"] = registry })
		end)
	end

	helpers.it("lists the user's workflows under the action that runs one", function()
		with_picker(function(bridge)
			local items = bridge.build_init_payload({ items = { { type = "action", id = "run_workflow", label = "Run" } } }).items
			helpers.assert_eq(items[3], { type = "preset", action = "run_workflow", value = "wf_1", label = "Morning" })
		end, { ["shortcuts.engine.workflows"] = { choices = function() return { { value = "wf_1", label = "Morning" } } end } })
	end)

	helpers.it("adds the tray's rows under the action that runs one", function()
		local offered = { items = { { type = "action", id = "menu_command", label = "Run a menu row" } } }
		with_picker(function(bridge)
			local items = bridge.build_init_payload(offered).items
			helpers.assert_eq(items[#items], { type = "preset", action = "menu_command", value = "debug/logs", label = "Open logs",
				disabled = false })
		end, {
			["menu.ui.command"] = { tree = function() return "the published tray" end },
			["menu.engine.manifest_menu"] = { row_ref = "row_ref", resolve_menu_ref = "resolve" },
			["menu.engine.item_ref"] = { picker_tree = function(tree, row_ref, resolve)
				helpers.assert_eq({ tree, row_ref, resolve }, { "the published tray", "row_ref", "resolve" })
				return { { value = "debug/logs", label = "Open logs", type = "command" } }
			end },
		})
	end)
end)

helpers.describe("action picker push (Linux)", function()
	for name, message in pairs({ ["a table"] = { action = "ready" }, ["a bare text"] = "ready" }) do
		helpers.it("initializes the page that says ready as " .. name, function()
			with_picker(function(bridge, fixture)
				helpers.assert_eq(bridge.bridge_name, require("core.ui.ui.webkit_host").APP_BRIDGES.action_picker)
				fixture.open("Left tap")
				helpers.assert_eq(fixture.post(message), nil)
				helpers.assert_eq(#fixture.scripts, 1)
				helpers.assert_eq(fixture.scripts[1].app, "action_picker")
				local payload = fixture.pushed()
				helpers.assert_eq(payload.title, "Left tap")
				helpers.assert_eq(payload.programProviders.choices[1].key, "choice-1")
				helpers.assert_eq(fixture.logged("start bridge.action_picker Action picker UI ready"), 1)
				helpers.assert_eq(fixture.logged("success bridge.action_picker Action picker initialized ("
					.. (#fixture.scripts[1].script - #"init()") .. " byte(s) of payload)."), 1)
			end)
		end)
	end

	helpers.it("warns, without success, when the window went away meanwhile", function()
		with_picker(function(_, fixture)
			fixture.open("Left tap")
			fixture.manager.eval_js = function() return false end
			fixture.post({ action = "ready" })
			helpers.assert_eq(fixture.logged("warn bridge.action_picker Action picker reported ready but its window is gone"), 1)
			helpers.assert_eq(fixture.logged("success"), 0)
		end)
	end)

	for name, modules in pairs({
		["cannot load"] = { ["core.text.engine.json"] = false },
		["cannot encode"] = { ["core.text.engine.json"] = { decode = function() end } },
	}) do
		helpers.it("pushes nothing and says so when the JSON module " .. name, function()
			with_picker(function(_, fixture)
				fixture.open("Left tap")
				fixture.post({ action = "ready" })
				helpers.assert_eq(#fixture.scripts, 0)
				helpers.assert_eq(fixture.logged("error bridge.action_picker Cannot push init(): the shared json module is unavailable"), 1)
			end, modules)
		end)
	end

	for name, title in pairs({ ["raises"] = "raise", ["answers nothing"] = "nothing" }) do
		helpers.it("pushes nothing and says so when the encoder " .. name, function()
			with_picker(function(_, fixture)
				fixture.open("Left tap")
				fixture.post({ action = "ready" })
				helpers.assert_eq(#fixture.scripts, 0)
				helpers.assert_eq(fixture.logged("error bridge.action_picker Cannot push init(): payload encoding failed ("), 1)
			end, { ["core.text.engine.json"] = { encode = function()
				if title == "raise" then error("no such value") end
			end } })
		end)
	end

	helpers.it("pushes nothing and says so when the manager cannot evaluate a script", function()
		with_picker(function(_, fixture)
			fixture.open("Left tap")
			fixture.manager.eval_js = nil
			fixture.post({ action = "ready" })
			package.loaded["core.ui.ui.webview_manager"] = nil
			package.preload["core.ui.ui.webview_manager"] = function() error("no such module") end
			fixture.post({ action = "ready" })
			helpers.assert_eq(fixture.logged("error bridge.action_picker Cannot push init(): webview_manager.eval_js is unavailable."), 2)
		end)
	end)

	helpers.it("still initializes a page no binding opened", function()
		with_picker(function(bridge, fixture)
			helpers.assert_eq(bridge.pending_opts, nil)
			bridge.pending_opts = { title = "From the menu", items = {} }
			fixture.post("ready")
			helpers.assert_eq(fixture.pushed().title, "From the menu")
			helpers.assert_eq(fixture.pushed().programProviders, nil)
		end)
	end)
end)

helpers.describe("action picker messages it does not know (Linux)", function()
	helpers.it("reports an action the page never sends, and a payload of another type", function()
		with_picker(function(_, fixture)
			helpers.assert_eq(fixture.post({ action = "execute" }), nil)
			helpers.assert_eq(fixture.logged("warn bridge.action_picker Unknown action from the picker page: execute"), 1)
			helpers.assert_eq(fixture.post(12), nil)
			helpers.assert_eq(fixture.logged("warn bridge.action_picker Unknown payload type: number"), 1)
			fixture.post({ action = "ready" })
			helpers.assert_eq(fixture.logged("Unknown"), 2)
		end)
	end)
end)
