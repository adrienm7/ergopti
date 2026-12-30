--- tests/unit/metrics/ui/apps/test_apps_category_file_faults.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, A Category File That Cannot Be Trusted
--- DESCRIPTION:
--- The categories are the user's own work and exist nowhere else. An edit made
--- over a file that could not be read, or that changed meanwhile, would erase
--- them, so it is refused; the log says which of the many reasons it was.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

local STORED = '{"schema":"ergopti.app_categories","version":1,"apps":{"Code":{"score":1,"type":"Work"}}}'

local function files() return package.loaded["core.fs.adapters.file_system"] end

--- Opens a desk over a file in the current layout.
local function with_desk(scenario, spec)
	spec = spec or {}
	spec.categories = spec.categories or STORED
	Desk.open(scenario, spec)
end

--- Picks a category in the list on screen and gives it a score.
local function pick(desk, during)
	desk.answers = { { text = "1", during = during } }
	desk.choose({ _kind = "pick", _value = "Chat" })
end

helpers.describe("apps dashboard: a category file that cannot be read", function()
	for _, case in ipairs({
		{ name = "that raises", read = function() error("the disk is gone") end,
			said = { "App categories read did not commit; edit refused — ", "the disk is gone" } },
		{ name = "that fails", read = function() return nil, "error", "permission denied" end,
			said = { "App categories read did not commit; edit refused — permission denied." } },
		{ name = "with an unknown outcome", read = function() return STORED, "perhaps" end,
			said = { "App categories returned an invalid read status; edit refused — perhaps." } },
		{ name = "without content", read = function() return nil, "ok" end,
			said = { "App categories returned an invalid read status; edit refused — ok." } },
		{ name = "that holds no categories", read = function() return "{broken", "ok" end,
			said = { "App categories are invalid (the store is not a JSON object); edit refused." } },
	}) do
		helpers.it("opens no editor over a file " .. case.name, function()
			with_desk(function(dashboard, desk)
				files().read_with_status = case.read
				helpers.assert_eq(dashboard.prompt_category("Code", "Work", 1), false)
				helpers.assert_eq({ #desk.choosers, desk.category_writes, #desk.logs.error }, { 0, 0, 1 })
				for _, text in ipairs(case.said) do helpers.assert_contains(desk.logs.error[1], text) end
			end)
		end)
	end

	helpers.it("opens over a file of the previous layout, and says the next save upgrades it", function()
		for content, notes in pairs({ ['{"Code":{"score":1,"type":"Work"}}'] = 1, [STORED] = 0 }) do
			with_desk(function(dashboard, desk)
				helpers.assert_eq(dashboard.prompt_category("Code", "Work", 1), true)
				local noted = 0
				for _, line in ipairs(desk.logs.info) do
					if line:find("read from the previous layout", 1, true) then noted = noted + 1 end
				end
				helpers.assert_eq(noted, notes)
			end, { categories = content })
		end
	end)
end)

helpers.describe("apps dashboard: an edit that is not saved", function()
	for _, case in ipairs({
		{ name = "the write raises", break_it = function()
			files().write_if_unchanged = function() error("the disk is full") end
		end, said = "App-categories atomic publication did not commit; changes were not saved." },
		{ name = "the write answers nothing", break_it = function()
			files().write_if_unchanged = function() return nil end
		end, said = "App-categories atomic publication did not commit; changes were not saved." },
		{ name = "the categories cannot be encoded", break_it = function()
			package.loaded["hs.json"].encode = function() error("not a value") end
		end, said = "App categories encode failed; changes were not saved." },
	}) do
		helpers.it("is reported and changes nothing when " .. case.name, function()
			with_desk(function(dashboard, desk)
				desk.settle()
				local sent = #desk.evaluations
				dashboard.prompt_category("Code", "Work", 1)
				case.break_it()
				pick(desk)
				helpers.assert_eq(desk.logs.error, { case.said })
				helpers.assert_eq(desk.categories, STORED)
				helpers.assert_eq(#desk.evaluations, sent)
			end)
		end)
	end
end)

helpers.describe("apps dashboard: an edit over a file that moved on", function()
	helpers.it("is refused when the file changed while the score was asked", function()
		with_desk(function(dashboard, desk)
			dashboard.prompt_category("Code", "Work", 1)
			pick(desk, function() desk.categories = STORED:gsub("Work", "Play") end)
			helpers.assert_eq(desk.category_writes, 0)
			helpers.assert_eq(desk.logs.warn, { "App categories changed while the editor was open; edit refused." })
		end)
	end)

	helpers.it("is refused when the file appeared or vanished while the score was asked", function()
		for _, case in ipairs({ { before = nil, after = STORED }, { before = STORED, after = nil } }) do
			Desk.open(function(dashboard, desk)
				desk.categories = case.before
				dashboard.prompt_category("Code", "Work", 1)
				pick(desk, function() desk.categories = case.after end)
				helpers.assert_eq(desk.category_writes, 0)
				helpers.assert_eq(#desk.logs.warn, 1)
			end)
		end
	end)

	helpers.it("is refused when the file changed while the new name was asked", function()
		with_desk(function(dashboard, desk)
			dashboard.prompt_category("Code", "Work", 1)
			desk.choose({ _kind = "rename" })
			desk.answers = { { text = "Job", during = function() desk.categories = STORED:gsub("Work", "Play") end } }
			desk.choose({ text = "Work" })
			helpers.assert_eq(desk.category_writes, 0)
			helpers.assert_eq(desk.logs.warn, { "App categories changed while the editor was open; rename refused." })
		end)
	end)

	helpers.it("is refused for a new name made of spaces, and says why", function()
		with_desk(function(dashboard, desk)
			dashboard.prompt_category("Code", "Work", 1)
			desk.choose({ _kind = "rename" })
			desk.answers = { { text = "  " } }
			desk.choose({ text = "Work" })
			helpers.assert_eq(desk.category_writes, 0)
			helpers.assert_eq(desk.logs.error,
				{ "Category rename refused: the new category must be a nonempty string." })
		end)
	end)

	helpers.it("is refused for a category made of spaces, and says why", function()
		with_desk(function(dashboard, desk)
			dashboard.prompt_category("Code", "Work", 1)
			desk.answers = { { text = "  " }, { text = "1" } }
			desk.choose({ _kind = "new" })
			helpers.assert_eq(desk.category_writes, 0)
			helpers.assert_eq(desk.logs.error,
				{ "App category refused: the category of 'Code' must be a nonempty string." })
		end)
	end)
end)

helpers.describe("apps dashboard: saved categories the page cannot take", function()
	helpers.it("are saved all the same, and the log names the step", function()
		with_desk(function(dashboard, desk)
			desk.settle()
			dashboard.prompt_category("Code", "Work", 1)
			local json = package.loaded["hs.json"]
			local encode, encoded = json.encode, 0
			json.encode = function(...)
				encoded = encoded + 1
				if encoded == 2 then error("not a value") end
				return encode(...)
			end
			pick(desk)
			helpers.assert_eq(desk.category_writes, 1)
			helpers.assert_eq(#Desk.category_pushes(desk), 0)
			helpers.assert_eq(desk.logs.error, { "Apps dashboard category serialization failed." })
		end)
	end)

	helpers.it("are named in the log when the page fails on them", function()
		with_desk(function(dashboard, desk)
			desk.settle()
			dashboard.prompt_category("Code", "Work", 1)
			pick(desk)
			desk.evaluations[#desk.evaluations].done(nil, { code = 4 })
			helpers.assert_eq(desk.logs.error,
				{ "Apps dashboard JavaScript execution failed (categories, generation=1); repeats suppressed." })
		end)
	end)
end)
