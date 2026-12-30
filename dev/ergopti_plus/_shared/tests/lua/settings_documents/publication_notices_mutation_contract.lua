--- _shared/tests/lua/settings_documents/publication_notices_mutation_contract.lua

--- ==============================================================================
--- MODULE: Publication Notices Boundary Contract
--- DESCRIPTION:
--- Pins the text a refused restore or save shows, down to each placeholder and
--- each refusal of an incomplete report, and the admission of the saved model
--- records with the exact entry every retired record is reported under.
--- ==============================================================================

local Models = require("settings.engine.publication.user_models")
local Outdated = require("settings.engine.migration.outdated")
local ResetFailure = require("settings.engine.publication.reset_failure")
local SaveFailure = require("settings.engine.publication.save_failure")

local WRITER = "core.text.engine.toml_codec.writer"

--- The refusal text without the source position the runtime puts before it.
local function reason(failure) return (tostring(failure):gsub("^.-%.lua:%d+: ", "", 1)) end

--- The refusal assertion of one suite.
--- @param helpers table Driver test API.
--- @return function refuses
local function asserter(helpers)
	local eq = helpers.assert_eq
	local function refuses(message, call, label)
		eq(reason(helpers.assert_throws(call, label)), message, label)
	end
	return refuses
end

--- The message of a refused restore.
local function reset_failure_vectors(helpers)
	local eq = helpers.assert_eq
	local refuses = asserter(helpers)
	local TEXTS = {
		["dialog.reset_defaults.failed_title"] = "Restore failed",
		["dialog.reset_defaults.failed"] = "Not restored: {1} Try again.",
		["dialog.reset_defaults.reason.acquire"] = "{1} is busy ({2}).",
		["dialog.reset_defaults.reason.commit"] = "{1} refused, then {1} was reverted ({2}).",
		["dialog.reset_defaults.reason.rollback"] = "no placeholder here",
		["dialog.reset_defaults.reason.finalize"] = "{2} after {1}",
	}
	local function translate(key) return assert(TEXTS[key], "unknown locale key: " .. tostring(key)) end
	local function compose(report)
		local title, message = ResetFailure.message(report, translate)
		return { title, message }
	end

	helpers.it("fills the category and the kind into the reason of each point", function()
		eq(compose({ point = "acquire", kind = "pending", scope = "global" }),
			{ "Restore failed", "Not restored: global is busy (pending). Try again." })
		eq(compose({ point = "acquire", kind = "retained_debt", failed = "llm", scope = "global" }),
			{ "Restore failed", "Not restored: llm is busy (retained_debt). Try again." })
		eq(compose({ point = "commit", kind = "refused", failed = "llm" })[2],
			"Not restored: llm refused, then {1} was reverted (refused). Try again.", "only the first placeholder is filled")
		eq(compose({ point = "rollback", kind = "rollback_pending", failed = "llm" })[2],
			"Not restored: no placeholder here Try again.")
		eq(compose({ point = "finalize", kind = "release_refused", failed = "llm" })[2],
			"Not restored: release_refused after llm Try again.")
		eq(compose({ point = "acquire", kind = "50%1", failed = "a%0b" })[2],
			"Not restored: a%0b is busy (50%1). Try again.", "a replacement is literal text")
	end)

	helpers.it("raises for a report that names no point, kind or scope", function()
		refuses("a reset failure needs the composition report", function() ResetFailure.message("refused", translate) end)
		refuses("a reset failure needs the locale lookup", function() ResetFailure.message({ point = "commit" }, "fr") end)
		refuses("the refused scope report names no typed failure point: reload_refused",
			function() compose({ point = "reload_refused", kind = "x", scope = "global" }) end)
		refuses("the refused scope report names no typed failure point: false",
			function() compose({ point = false, kind = "x", scope = "global" }) end)
		for label, kind in pairs({ blank = "", number = 3 }) do
			refuses("the refused scope report names no failure kind for point commit",
				function() compose({ point = "commit", kind = kind, scope = "global" }) end, label)
		end
		refuses("the refused scope report names no failure kind for point commit",
			function() compose({ point = "commit", scope = "global" }) end)
		for label, subject in pairs({ blank = "", number = 3 }) do
			refuses("the refused scope report names no scope",
				function() compose({ point = "commit", kind = "refused", scope = subject }) end, label)
		end
		refuses("the refused scope report names no scope", function() compose({ point = "commit", kind = "refused" }) end)
	end)
end


--- The notice of a refused save.
local function save_failure_vectors(helpers)
	local eq = helpers.assert_eq
	local refuses = asserter(helpers)
	--- Presents one refusal while the writer reports the given case twin.
	local function present(twin)
		local previous, shown, taken = package.loaded[WRITER], {}, 0
		package.loaded[WRITER] = { take_case_twin_notice = function() taken = taken + 1; return twin end }
		local called, answer = pcall(SaveFailure.present, function(key) return "<" .. key .. ">" end,
			function(...) shown[#shown + 1] = { ... } end)
		package.loaded[WRITER] = previous
		assert(called, answer)
		return answer, shown, taken
	end

	helpers.it("shows the generic text once, and nothing after a named case twin", function()
		local answer, shown, taken = present(nil)
		eq({ answer, shown, taken }, { true, { { "<dialog.bulk_toggle.save_failed>" } }, 1 })
		answer, shown, taken = present("menu.key")
		eq({ answer, shown, taken }, { false, {}, 1 })
	end)

	helpers.it("raises without its locale lookup or presenter", function()
		refuses("a save failure notice needs the locale lookup", function() SaveFailure.present(nil, function() end) end)
		refuses("a save failure notice needs its presenter", function() SaveFailure.present(function() end, nil) end)
	end)
end


--- Admission of saved model records.
local function model_record_vectors(helpers)
	local eq = helpers.assert_eq
	local LIST_DETAIL = "a list of user model records is expected here"
	local RECORD_DETAIL = "a saved model record needs nonempty plain string backend and name fields"

	--- Partitions rows while recording each report and each consumption mark.
	local function partition(rows, shapes, marked)
		local reports, marks = {}, {}
		local original = Outdated.report
		Outdated.report = function(segments, detail) reports[#reports + 1] = { segments, detail }; return true end
		local called, kept = pcall(Models.partition, rows, shapes,
			marked ~= false and function(...) marks[#marks + 1] = { ... } end or nil)
		Outdated.report = original
		assert(called, kept)
		return kept, reports, marks
	end

	helpers.it("names its path and its reason", function()
		eq(Models.PATH, { "llm", "models", "user_models" })
		eq(Models.REASON, RECORD_DETAIL)
	end)

	helpers.it("admits only plain records whose two fields are plain nonempty strings", function()
		local row = { backend = "mlx", name = "custom" }
		eq(Models.fits(row), true)
		eq(Models.fits(row, {}), true)
		eq(Models.fits(row, { strings = {} }), true)
		eq(Models.fits(row, { strings = { [row] = { other = "date" } } }), true, "another field's kind does not matter")
		eq(Models.fits(row, { strings = { [row] = { backend = "date" } } }), false)
		eq(Models.fits(row, { strings = { [row] = { name = "date" } } }), false)
		eq(Models.fits(setmetatable({ backend = "mlx", name = "custom" }, {})), false)
		eq(Models.fits("mlx"), false)
		eq(Models.fits(nil), false)
		for label, broken in pairs({
			no_backend = { name = "a" }, no_name = { backend = "a" }, blank_backend = { backend = "", name = "a" },
			blank_name = { backend = "a", name = "" }, number_backend = { backend = 1, name = "a" }, number_name = { backend = "a", name = 1 },
		}) do eq(Models.fits(broken), false, label) end
	end)

	helpers.it("keeps detached admitted rows, marks them and reports the others by index", function()
		local rows = {
			{ backend = "mlx", name = "one", future = { deep = 1 } }, { backend = "mlx" }, { backend = "ollama", name = "three" },
		}
		local shapes = { arrays = { [rows] = true } }
		local kept, reports, marks = partition(rows, shapes)
		eq(kept, { { backend = "mlx", name = "one", future = { deep = 1 } }, { backend = "ollama", name = "three" } })
		eq(rawequal(kept[1], rows[1]), false)
		eq(rawequal(kept[1].future, rows[1].future), false)
		eq(reports, { { { "llm", "models", "user_models", "2" }, RECORD_DETAIL } })
		eq(marks, { { "llm", "models", "user_models", "1" }, { "llm", "models", "user_models", "3" } })
		kept, reports, marks = partition(rows, shapes, false)
		eq({ #kept, #reports, #marks }, { 2, 1, 0 }, "a reader without a marker keeps the same rows")
	end)

	helpers.it("reports a collection that is no list and keeps nothing of it", function()
		local rows = { { backend = "mlx", name = "one" } }
		local whole = { { { "llm", "models", "user_models" }, LIST_DETAIL } }
		for label, case in pairs({
			scalar = { "mlx", { arrays = {} } }, shapeless = { rows, nil }, arrayless = { rows, {} },
			map = { rows, { arrays = {} } }, truthy = { rows, { arrays = { [rows] = 1 } } },
		}) do
			local kept, reports, marks = partition(case[1], case[2])
			eq({ kept, reports, marks }, { {}, whole, {} }, label)
		end
		local kept, reports = partition(nil, nil)
		eq({ kept, reports }, { {}, whole })
	end)

	helpers.it("consumes an empty collection as the neutral spelling", function()
		local rows = {}
		local kept, reports, marks = partition(rows, nil)
		eq({ kept, reports, marks }, { {}, {}, { { "llm", "models", "user_models" } } })
		eq(rawequal(kept, rows), false, "the kept list is detached")
		kept, reports, marks = partition(rows, nil, false)
		eq({ kept, reports, marks }, { {}, {}, {} })
	end)
end


--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("reset failure message (boundaries)", function()
		reset_failure_vectors(helpers)
	end)

	helpers.describe("save failure notice (boundaries)", function()
		save_failure_vectors(helpers)
	end)

	helpers.describe("saved model records (boundaries)", function()
		model_record_vectors(helpers)
	end)
end
