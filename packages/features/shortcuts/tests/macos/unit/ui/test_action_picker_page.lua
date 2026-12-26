--- tests/unit/shortcuts/ui/test_action_picker_page.lua

--- ==============================================================================
--- MODULE: Action Picker Page Contract
--- DESCRIPTION:
--- What the picker window is, what its page receives, and what a message from
--- the page chooses or refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_picker = require("tests.support.shortcuts.action_picker_window_fixture")





-- =====================================
-- =====================================
-- ======= 1/ Window and Payload =======
-- =====================================
-- =====================================

helpers.describe("action picker window", function()
	helpers.it("opens one owned window of the declared size on the shared page", function()
		with_picker(function(_, h)
			helpers.assert_eq(h.open({ title = "Slot", items = { { type = "action", id = "a" } } }), true)
			helpers.assert_eq(h.geometry_app, "action_picker")
			helpers.assert_eq(h.controllers[1].name, "action_picker_bridge")
			local options = h.views[1].options
			helpers.assert_eq(options.title, "Slot")
			helpers.assert_eq(options.delete_on_close, true)
			helpers.assert_eq(options.frame, { x = 1, y = 2, w = 640, h = 480 })
			helpers.assert_eq(options.style_masks, { "titled", "closable", "resizable", "utility" })
			helpers.assert_eq(options.assets_dir, "/shared/ui/action_picker/")
			helpers.assert_eq(options.usercontent, h.controllers[1])
			helpers.assert_nil(options.app_id)
			helpers.assert_nil(options.is_current)
			helpers.assert_true(h.logged("info", "Action picker opened (1 item(s))."))
		end)
	end)

	helpers.it("titles a window opened without options with the picker label", function()
		with_picker(function(picker, h)
			helpers.assert_eq(picker.open(nil, function() end), true)
			helpers.assert_eq(h.views[1].options.title, "dialog.action_picker.label")
			local payload = h.init()
			helpers.assert_eq(payload.title, "")
			helpers.assert_eq(payload.label, "dialog.action_picker.label")
			helpers.assert_eq(payload.current, "none")
			helpers.assert_eq(payload.allowNative, false)
			helpers.assert_eq(payload.nativeLabel, "")
			helpers.assert_eq(#payload.items, 0)
		end)
	end)

	helpers.it("sends the page every caller field and translated caption", function()
		with_picker(function(_, h)
			h.open({ title = "T", label = "L", current = "copy", allow_native = true, native_label = "Keep",
				send_vocabulary = "v", parameter_strings = "s", prompt_choices = "p", default_count = 4,
				vision_choices = "vc", language_choices = "lc", edit_current_label = "edit",
				items = { { type = "action", id = "copy" } } })
			local payload = h.init()
			local expected = {
				title = "T", label = "L", current = "copy", allowNative = true, nativeLabel = "Keep",
				noneLabel = "dialog.action_picker.disabled", searchPlaceholder = "dialog.action_picker.search",
				noResults = "dialog.action_picker.no_results", cancelLabel = "button.cancel",
				executableSyntax = "posix", commandIsPrimary = true, sendVocabulary = "v", parameterStrings = "s",
				promptChoices = "p", defaultCount = 4, visionChoices = "vc", languageChoices = "lc",
				editCurrentLabel = "edit",
			}
			for key, value in pairs(expected) do helpers.assert_eq(payload[key], value, key) end
			helpers.assert_eq(payload.items, { { type = "action", id = "copy" } })
			helpers.assert_eq(payload.programProviders, { choices = {} })
			helpers.assert_eq(payload.programProviderStrings.label, "dialog.action_picker.program_provider_label")
		end)
	end)

	helpers.it("appends the user's workflows and the tray rows as presets", function()
		with_picker(function(_, h)
			h.workflows = { { value = "w1", label = "Morning" } }
			h.tree = { "published" }
			h.menu_nodes = { { value = "menu.x", label = "X", type = "action" } }
			h.open({ items = { { type = "action", id = "run_workflow" }, { type = "action", id = "menu_command" } } })
			local items = h.init().items
			helpers.assert_eq(h.tree_request, { tree = { "published" }, ref = "row_ref", resolve = "resolve_ref" })
			helpers.assert_eq(items[3].text, "dialog.action_picker.workflows_section")
			helpers.assert_eq(items[4].label, "Morning")
			helpers.assert_eq(items[#items].value, "menu.x")
		end)
	end)
end)

helpers.describe("action picker window, part 2", function()
	helpers.it("lists no tray row before the tray can be read", function()
		with_picker(function(_, h)
			package.loaded["menu.ui.init"] = {}
			h.open({ items = { { type = "action", id = "menu_command" } } })
			h.init()
			helpers.assert_nil(h.tree_request.tree)
		end)
	end)

	helpers.it("initializes on the page's ready message and on navigation", function()
		with_picker(function(_, h)
			h.open()
			local view = h.views[1]
			local before = #view.evaluations
			helpers.assert_eq(view.options.on_navigation("didStartNavigation"), true)
			helpers.assert_eq(#view.evaluations, before)
			helpers.assert_eq(view.options.on_navigation("didFinishNavigation"), true)
			local script = view.evaluations[before + 1]
			helpers.assert_true(script:find("init({", 1, true) == 1)
			helpers.assert_eq(script:sub(-1), ")")
			h.post({ action = "ready" })
			helpers.assert_eq(#view.evaluations, before + 2)
		end)
	end)

	helpers.it("reports each initialization failure once and keeps the page", function()
		for name, case in pairs({
			raise = { set = function(h) h.eval_mode = "throw" end, text = "submission raised" },
			refuse = { set = function(h) h.eval_mode = "refuse" end, text = "submission was refused" },
			encode = { set = function(h) h.encode_mode = "throw" end, text = "could not be encoded" },
			shape = { set = function(h) h.encode_mode = "number" end, text = "could not be encoded" },
		}) do
			with_picker(function(_, h)
				h.open()
				case.set(h)
				h.post({ action = "ready" })
				h.post({ action = "ready" })
				local count = 0
				for _, record in ipairs(h.logs) do if record.level == "error" then count = count + 1 end end
				helpers.assert_eq(count, 1, name)
				helpers.assert_true(h.logged("error", "Action picker initialization " .. case.text), name)
				helpers.assert_eq(h.views[1].deleted, false, name)
			end)
		end
	end)

	helpers.it("reports a script error of the page, not a healthy completion", function()
		with_picker(function(_, h)
			h.open()
			h.init()
			local view = h.views[1]
			local completion = view.completions[#view.completions]
			completion(nil, nil)
			helpers.assert_eq(h.logged("error", "failed in the page"), false)
			completion(nil, { code = 4 })
			helpers.assert_true(h.logged("error", "failed in the page"))
		end)
	end)

	helpers.it("ignores the completion of a closed picker", function()
		with_picker(function(picker, h)
			h.open()
			h.init()
			local completion = h.views[1].completions[#h.views[1].completions]
			picker.close()
			completion(nil, { code = 4 })
			helpers.assert_eq(h.logged("error", "failed in the page"), false)
		end)
	end)
end)

helpers.describe("action picker window, part 3", function()
	helpers.it("pushes the automation inventory when it arrives, while open", function()
		with_picker(function(picker, h)
			h.open()
			h.init()
			local view = h.views[1]
			h.deliver_automation({ choices = { { key = "k", provider = "p", label = "Run me" } } })
			local script = view.evaluations[#view.evaluations]
			helpers.assert_true(script:find("updateAutomationProviders({", 1, true) == 1)
			helpers.assert_true(script:find("automation:k", 1, true) ~= nil)
			helpers.assert_eq(h.init().automationProviders.choices[1].label, "Run me", "a reload keeps it")
			local seen = #view.evaluations
			picker.close()
			h.deliver_automation({ choices = {} })
			helpers.assert_eq(#view.evaluations, seen)
		end)
	end)

	helpers.it("sends no automation inventory the page cannot read", function()
		with_picker(function(_, h)
			h.open()
			local view = h.views[1]
			local before = #view.evaluations
			for _, mode in ipairs({ "throw", "number" }) do
				h.encode_mode = mode
				h.deliver_automation({ choices = {} })
				helpers.assert_eq(#view.evaluations, before, mode)
			end
		end)
	end)
end)
