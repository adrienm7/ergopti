--- tests/unit/hotstrings/adapters/test_desktop_forwarders.lua

--- ==============================================================================
--- MODULE: Template Desktop Adapter, What It Asks Other Owners
--- DESCRIPTION:
--- The clipboard, the selection, the personal information, a file, a
--- notification and a workflow: each is asked of its owner and its answer
--- handed back unchanged.
--- ==============================================================================

local helpers = require("tests.helpers")

local DESKTOP = "hotstrings.adapters.template_desktop"
local OWNERS = { "clipboard.borrowers", "clipboard.adapters.clipboard", "shortcuts.engine.actions.text",
	"hotstrings.engine.dynamic.personal_info", "core.fs.adapters.file_system", "platform.system.notifier",
	"shortcuts.engine.workflows" }

--- Runs `body(Desktop)` with these owner doubles.
local function with_owners(doubles, body)
	local names = { DESKTOP }
	for _, name in ipairs(OWNERS) do names[#names + 1] = name end
	helpers.with_fresh_modules(names, function()
		for name, double in pairs(doubles) do package.loaded[name] = double end
		body(require(DESKTOP))
	end)
end

helpers.describe("template desktop adapter: clipboard and selection", function()
	helpers.it("asks who else borrows the clipboard, under its own family name", function()
		local asked
		with_owners({ ["clipboard.borrowers"] = { foreign_holder = function(family) asked = family; return "ai" end },
			["clipboard.adapters.clipboard"] = { read = function() return "copied" end } }, function(Desktop)
			helpers.assert_eq(Desktop.clipboard_holder(), "ai")
			helpers.assert_eq(asked, require("core.text._generated.identifiers").hotstring_template.borrower)
			helpers.assert_eq(Desktop.CLIPBOARD_FAMILY, asked)
			helpers.assert_eq(Desktop.clipboard_text(), "copied")
		end)
	end)

	helpers.it("reads the selection, then copies it and answers once either way", function()
		for _, started in ipairs({ true, false }) do
			local seen
			local text = {
				read_ax_selection = function() return "direct", true end,
				read_copied_selection = function(parent, on_text, on_nothing, _, is_selection)
					seen = { parent = parent, check = is_selection }
					on_text("picked")
					on_nothing()
					return started
				end,
			}
			with_owners({ ["shortcuts.engine.actions.text"] = text }, function(Desktop)
				helpers.assert_eq({ Desktop.selection_ax() }, { "direct", true })
				local answers, check = {}, function() return true end
				helpers.assert_eq(Desktop.selection_copy(function(copied) answers[#answers + 1] = copied or "none" end,
					check), started)
				helpers.assert_eq(answers, { "picked", "none" })
				helpers.assert_eq(seen.check, check)
				helpers.assert_eq(seen.parent, require("core.text._generated.identifiers").hotstring_template.borrower)
			end)
		end
	end)
end)

helpers.describe("template desktop adapter: the other owners", function()
	helpers.it("names why a personal field cannot be given", function()
		local enabled = false
		local info = { is_enabled = function() return enabled end, get_info = function() return { age = 36 } end }
		with_owners({ ["hotstrings.engine.dynamic.personal_info"] = info }, function(Desktop)
			helpers.assert_eq({ Desktop.personal_info("age") }, { nil, "unavailable" })
			enabled = true
			helpers.assert_eq({ Desktop.personal_info("age") }, { "36" })
			helpers.assert_eq({ Desktop.personal_info("city") }, { nil, "not_found" })
		end)
	end)

	helpers.it("reads a file bounded, sends a notification and runs a workflow", function()
		local seen = {}
		with_owners({
			["core.fs.adapters.file_system"] = { read_with_status = function(path, _, max)
				seen.read = { path, max }
				return "text", "ok", "extra"
			end },
			["platform.system.notifier"] = { send = function(text, options) seen.note = { text, options.kind }; return true end },
			["shortcuts.engine.workflows"] = { run = function(target) seen.ran = target.id; return target.id == "wf" end },
		}, function(Desktop)
			helpers.assert_eq({ Desktop.read_file("/a", 9) }, { "text", "ok" })
			helpers.assert_eq(Desktop.notify("hello"), true)
			helpers.assert_eq(Desktop.run_workflow("wf"), true)
			helpers.assert_eq(seen, { read = { "/a", 9 }, note = { "hello", "info" }, ran = "wf" })
			helpers.assert_eq(Desktop.run_workflow("other"), false)
		end)
	end)
end)
