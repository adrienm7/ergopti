--- tests/unit/onboarding/wizard/test_wizard_commit_answers_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Wizard Finish Behaviour Tests, answers
--- DESCRIPTION:
--- Posts Finish to the real wizard over recording fakes and compares the order
--- of every side effect: validation, the folder and language published then
--- taken back on a refusal, the batch, the number row, the tap-hold import with
--- its navigation layer and timeout, and the reload that applies the answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.wizard_commit_mutation_fixture")

local CONFIG = F.CONFIG
local NEW_CONFIG = F.NEW_CONFIG
local ELSEWHERE = F.ELSEWHERE
local START = F.START
local ACTION = F.ACTION
local finish = F.finish
local alert = F.alert
local bound_to = F.bound_to
local retain_window = F.retain_window
local opened = F.opened
local has = F.has
local INVALID = F.INVALID
local PENDING = F.PENDING
local reload = F.reload

local function onboarding_finish_validation_cases_1()
	for _, case in ipairs({
		{ "a refused operation", function(ctx) ctx.refusal = "unknown path" end, {}, "unknown path" },
		{ "an unreadable catalogue", function(ctx) ctx.catalogue_error = "no catalogue" end, {}, "no catalogue" },
		{ "a refused import answer", function() end, { import = "bad" }, "the import answer is invalid" },
		{ "an unknown language", function() end, { locale = "xx" }, "the language or the folder is invalid" },
		{ "no folder answer", function() end, { config_dir = "nil" }, "the language or the folder is invalid" },
		{ "a folder that is no text", function() end, { config_dir = 4 }, "the language or the folder is invalid" },
	}) do
		helpers.it("changes nothing on " .. case[1], function()
			opened(function(_, ctx)
				case[2](ctx)
				finish(ctx, case[3])
				helpers.assert_eq(ctx.drain(), { ACTION, "begin", START,
					"error Onboarding answers refused: " .. case[4] .. ".", "delete", "release bridge", INVALID,
					"finish claim" })
			end)
		end)
	end

	helpers.it("refuses Finish while a publication awaits compensation", function()
		opened(function(_, ctx)
			ctx.claim_refused = true
			finish(ctx)
			helpers.assert_eq(ctx.drain(), { ACTION, "begin",
				"error Onboarding finish refused while publication compensation remains pending.", "delete",
				"release bridge", alert("en", "onboarding.error.title", "en", "onboarding.error.write_failed") })
		end)
	end)

	helpers.it("releases its claim and says so when a native callback raises", function()
		opened(function(_, ctx)
			ctx.commit = function() error("native broke", 0) end
			finish(ctx)
			local refused = ctx.lines("Onboarding commit refused after a native callback failure: native broke")
			helpers.assert_eq(#refused, 1)
			helpers.assert_eq(refused[1]:find("error Onboarding commit refused", 1, true), 1)
			helpers.assert_contains(refused[1], "stack traceback")
			helpers.assert_eq(ctx.log[#ctx.log],
				alert("fr", "onboarding.error.title", "fr", "onboarding.error.write_failed"))
			helpers.assert_eq(#ctx.lines("finish claim"), 1)
		end)
	end)
end

local function onboarding_finish_validation_cases_2()
	helpers.it("keeps one publication owner bound to the genuine writer and files", function()
		opened(function(wizard, ctx)
			local writer, files = ctx.writer.batch_write, ctx.filesystem.read_with_status
			finish(ctx)
			local options = ctx.publication_options
			helpers.assert_true(rawequal(options.files, ctx.filesystem))
			helpers.assert_true(rawequal(options.write, writer))
			helpers.assert_eq(options.current(), true)
			local function stale(change, restore)
				change()
				local current = options.current()
				restore()
				helpers.assert_eq(current, false)
			end
			for _, name in ipairs({ "onboarding.ui", "core.text.engine.toml.writer", "core.fs.adapters.file_system" }) do
				local owner = package.loaded[name]
				stale(function() package.loaded[name] = {} end, function() package.loaded[name] = owner end)
			end
			stale(function() ctx.writer.batch_write = function() end end, function() ctx.writer.batch_write = writer end)
			stale(function() ctx.filesystem.read_with_status = function() end end,
				function() ctx.filesystem.read_with_status = files end)
			helpers.assert_eq(options.current(), true)
			ctx.open()
			finish(ctx)
			helpers.assert_eq(ctx.publications, 1)
			ctx.ready = false
			ctx.drain()
			helpers.assert_eq(wizard.run(CONFIG), false)
			helpers.assert_eq(ctx.drain(),
				{ "error Cannot reopen onboarding while native publication compensation remains pending." })
		end)
	end)
end

local function onboarding_finish_commit_cases_1()
	helpers.it("switches and saves the language, writes the batch, then schedules the reload", function()
		opened(function(_, ctx)
			finish(ctx, { import = true })
			helpers.assert_eq(ctx.drain(), { ACTION, "begin", START, "switch locale fr", "persist locale fr",
				"commit " .. CONFIG, "success Onboarding answers committed (1 configuration row(s)).",
				"record import true storage", "record widgets false storage", "delete", "release bridge",
				"notify fr:onboarding.done.title | fr:onboarding.done.body", "finish claim" })
			local options = ctx.committed
			helpers.assert_true(rawequal(options.index, ctx.index))
			helpers.assert_true(rawequal(options.manifest, ctx.manifest))
			helpers.assert_eq(options.operations, { "op" })
			helpers.assert_true(rawequal(options.write, ctx.publication.write))
			helpers.assert_eq(ctx.deferred[#ctx.deferred].delay, 1.5)
			helpers.assert_eq(ctx.deferred[#ctx.deferred].label, "onboarding.reload")
		end)
	end)

	helpers.it("versions the destination before writing it", function()
		opened(function(_, ctx)
			finish(ctx)
			local prepare = ctx.committed.prepare
			helpers.assert_eq({ prepare("/d/hammerspoon/config.toml") }, { true })
			helpers.assert_eq(ctx.migration.path, "/d/hammerspoon/config.toml")
			helpers.assert_eq(ctx.migration.driver, "hs")
			helpers.assert_eq(ctx.migration.registry_path, "/shared/migration/registry.json")
			helpers.assert_true(rawequal(ctx.migration.file_adapter, ctx.filesystem))
			helpers.assert_eq(ctx.migration.companions, { ["tap_hold.toml"] = "/d/hammerspoon/tap_hold.toml" })
			prepare("config.toml")
			helpers.assert_eq(ctx.migration.companions, { ["tap_hold.toml"] = "tap_hold.toml" })
			ctx.migration_result = { read_only = true, detail = "newer version" }
			helpers.assert_eq({ prepare("/d/config.toml") }, { false, "newer version" })
		end)
	end)

	helpers.it("publishes the chosen folder before writing into it", function()
		opened(function(_, ctx)
			finish(ctx, { config_dir = "/new/", locale = "en" })
			helpers.assert_eq(ctx.drain(), { ACTION, "begin", START, "persist dir /new/",
				"info Config write retargeted to '" .. NEW_CONFIG .. "' (was '" .. CONFIG .. "').",
				"switch locale en", "persist locale en", "commit " .. NEW_CONFIG,
				"success Onboarding answers committed (1 configuration row(s)).", "record import false storage", "record widgets false storage",
				"delete", "release bridge", "notify en:onboarding.done.title | en:onboarding.done.body",
				"finish claim" })
		end)
	end)

	helpers.it("writes nothing when the folder cannot be saved", function()
		opened(function(wizard, ctx)
			retain_window(ctx)
			ctx.persist_dir = function()
				wizard.run(ELSEWHERE)
				return false, "read only"
			end
			finish(ctx, { config_dir = "/new/" })
			local log = ctx.drain()
			helpers.assert_eq(log[5], "focus false")
			helpers.assert_eq(log[6], "error Failed to persist config dir override: read only.")
			helpers.assert_eq(log[#log - 1],
				alert("en", "paths_editor.save_failed_title", "en", "paths_editor.save_failed"))
			helpers.assert_eq(ctx.committed, nil)
			helpers.assert_eq(bound_to(wizard, CONFIG), true, "a folder being saved cannot be retargeted")
		end)
	end)
end

local function onboarding_finish_commit_cases_2()
	helpers.it("takes the folder back when its configuration path cannot be resolved", function()
		opened(function(wizard, ctx)
			retain_window(ctx)
			ctx.config_toml = function() return "relative" end
			finish(ctx, { config_dir = "/new/" })
			local log = ctx.drain()
			helpers.assert_eq({ log[4], log[5], log[6], log[7] }, {
				"persist dir /new/",
				"error The selected configuration path could not be resolved; onboarding answers were not written.",
				"persist dir /cfg/",
				"info The refused Finish left the previous folder and language in force." })
			helpers.assert_eq(log[#log - 1],
				alert("en", "paths_editor.save_failed_title", "en", "paths_editor.save_failed"))
			helpers.assert_eq(ctx.committed, nil)
			helpers.assert_eq(bound_to(wizard, CONFIG), true)
		end)
	end)

	helpers.it("switches no language back when a refused folder never changed it", function()
		opened(function(_, ctx)
			ctx.config_toml = function() return "relative" end
			finish(ctx, { config_dir = "/new/", locale = "en" })
			helpers.assert_eq(ctx.lines("switch locale"), {})
		end)
	end)

	helpers.it("starts a reopened wizard with a confirmed folder", function()
		opened(function(_, ctx)
			ctx.persist_dir = function() return false end
			finish(ctx, { config_dir = "/new/" })
			ctx.open()
			finish(ctx)
			helpers.assert_eq(ctx.lines("commit "), { "commit " .. CONFIG })
		end)
	end)

	helpers.it("requires the folder to be confirmed again while its save is unsettled", function()
		opened(function(_, ctx)
			local callback = ctx.bridge.callback
			ctx.persist_dir = function()
				callback({ body = { action = "finish",
					answers = { locale = "en", config_dir = "", operations = {}, import = false } } })
				return false
			end
			finish(ctx, { config_dir = "/new/" })
			helpers.assert_true(has(ctx,
				"error The selected configuration folder must be confirmed again; onboarding answers were not written."))
			helpers.assert_true(has(ctx, alert("en", "paths_editor.save_failed_title", "en",
				"onboarding.error.commit_redirect_render")))
			helpers.assert_eq(ctx.committed, nil)
		end)
	end)
end

local function onboarding_finish_commit_cases_3()
	for label, persist in pairs({
		["answers false"] = { function() return false end, "false" },
		["answers no boolean"] = { function() return 1 end, "1" },
		["raises"] = { function() error("storage", 0) end, "storage" },
	}) do
		helpers.it("switches the language back when saving it " .. label, function()
			opened(function(wizard, ctx)
				retain_window(ctx)
				ctx.persist_locale = persist[1]
				finish(ctx, { config_dir = "/new/" })
				local failed = ctx.lines("commit: locale persistence failed — ")
				helpers.assert_eq(#failed, 1)
				helpers.assert_eq(failed[1]:find("error commit: locale", 1, true), 1)
				helpers.assert_contains(failed[1], persist[2])
				helpers.assert_eq(ctx.lines("persist locale"), { "persist locale fr" }, "nothing was saved to undo")
				helpers.assert_eq(ctx.lines("switch locale"), { "switch locale fr", "switch locale en" })
				helpers.assert_eq(ctx.lines("persist dir"), { "persist dir /new/", "persist dir /cfg/" })
				helpers.assert_true(has(ctx,
					alert("en", "onboarding.error.title", "fr", "onboarding.error.locale_persist_failed")))
				helpers.assert_eq(ctx.committed, nil)
				helpers.assert_eq(bound_to(wizard, CONFIG), true)
			end)
		end)
	end

	helpers.it("takes back the saved language and folder when the batch is refused", function()
		opened(function(wizard, ctx)
			retain_window(ctx)
			ctx.commit = function() return false, "rename failed" end
			finish(ctx, { config_dir = "/new/" })
			local log = ctx.drain()
			local from
			for index, line in ipairs(log) do
				if line == "commit " .. NEW_CONFIG then from = index end
			end
			helpers.assert_eq({ log[from + 1], log[from + 2], log[from + 3], log[from + 4], log[from + 5] }, {
				"error commit: the configuration batch failed — rename failed.", "persist locale en",
				"switch locale en", "persist dir /cfg/",
				"info The refused Finish left the previous folder and language in force." })
			helpers.assert_eq(log[#log - 1], alert("en", "onboarding.error.title", "fr", "onboarding.error.write_failed"))
			helpers.assert_eq(bound_to(wizard, NEW_CONFIG), false)
			helpers.assert_eq(bound_to(wizard, CONFIG), true)
		end)
	end)

	helpers.it("has no language to take back when it did not change", function()
		opened(function(_, ctx)
			ctx.commit = function() return false, "x" end
			finish(ctx, { locale = "en" })
			helpers.assert_eq(ctx.lines("persist locale"), { "persist locale en" })
			helpers.assert_eq(ctx.lines("switch locale"), { "switch locale en" })
			helpers.assert_eq(ctx.lines("persist dir"), {})
		end)
	end)

	helpers.it("keeps a language chosen elsewhere during Finish", function()
		opened(function(_, ctx)
			ctx.commit = function() ctx.locale = "en"; return false, "x" end
			finish(ctx)
			helpers.assert_eq(ctx.lines("persist locale"), { "persist locale fr" })
			helpers.assert_eq(ctx.lines("switch locale"), { "switch locale fr" })
		end)
	end)

	helpers.it("keeps a folder chosen elsewhere during Finish", function()
		opened(function(wizard, ctx)
			retain_window(ctx)
			ctx.commit = function() ctx.config_dir = "/third/"; return false, "x" end
			finish(ctx, { config_dir = "/new/" })
			helpers.assert_eq(ctx.lines("persist dir"), { "persist dir /new/" })
			helpers.assert_true(has(ctx, "warn The configuration folder changed during Finish; it is kept."))
			helpers.assert_eq(bound_to(wizard, CONFIG), true, "the refused Finish still releases its destination")
		end)
	end)
end

local function onboarding_finish_commit_cases_4()
	for label, answer in pairs({
		["answers false"] = function() return false end,
		["answers no boolean"] = function() return 1 end,
		["raises"] = function() error("storage", 0) end,
	}) do
		helpers.it("keeps the new destination when saving the previous language " .. label, function()
			opened(function(wizard, ctx)
				retain_window(ctx)
				ctx.persist_locale = function(code) if code == "en" then return answer() end return true end
				ctx.commit = function() return false, "x" end
				finish(ctx, { config_dir = "/new/" })
				helpers.assert_eq(#ctx.lines("error The previous language could not be saved again: "), 1)
				helpers.assert_eq(ctx.lines("switch locale"), { "switch locale fr", "switch locale en" })
				helpers.assert_eq(ctx.lines("left the previous folder"), {})
				helpers.assert_eq(bound_to(wizard, NEW_CONFIG), true)
			end)
		end)
	end

	helpers.it("keeps the new destination when the previous folder cannot be restored", function()
		opened(function(wizard, ctx)
			retain_window(ctx)
			ctx.persist_dir = function(dir)
				if dir == "/cfg/" then return false, "read only" end
				ctx.config_dir = dir
				return true
			end
			ctx.commit = function() return false, "x" end
			finish(ctx, { config_dir = "/new/" })
			helpers.assert_true(has(ctx, "error The previous configuration folder could not be restored: read only."))
			helpers.assert_eq(ctx.lines("left the previous folder"), {})
			helpers.assert_eq(bound_to(wizard, NEW_CONFIG), true)
		end)
	end)

	helpers.it("lets a later source replace a resolved destination", function()
		opened(function(wizard, ctx)
			ctx.rows = { { section = "layout", key = require("settings.engine.keys").LEAF.DIRECT_ACCESS_DIGITS,
				value = "digits" } }
			ctx.commit = function() wizard.run(ELSEWHERE); return true end
			finish(ctx, { config_dir = "/new/" })
			helpers.assert_eq(ctx.reads[#ctx.reads], ELSEWHERE)
		end)
	end)

	helpers.it("applies a stored number-row order before the reload", function()
		opened(function(_, ctx)
			ctx.rows = { { section = "layout", key = require("settings.engine.keys").LEAF.DIRECT_ACCESS_DIGITS,
				value = "digits" } }
			finish(ctx)
			helpers.assert_eq(ctx.reads[#ctx.reads], CONFIG)
			helpers.assert_eq(ctx.lines("apply"), { "apply digits edges=false" })
			helpers.assert_eq(ctx.lines("notify"), {})
			ctx.apply_done(true)
			helpers.assert_eq(#ctx.lines("notify"), 1)
		end)
	end)
end

local function onboarding_reload_cases()
	helpers.it("asks the termination owner once it runs", function()
		opened(function(_, ctx)
			reload(ctx)
			helpers.assert_eq(ctx.drain(), { "request reload onboarding" })
			helpers.assert_eq(#ctx.deferred, 0)
		end)
	end)

	for _, answer in ipairs({ false, 1 }) do
		helpers.it("reloads natively when the owner answers " .. tostring(answer) .. " about running", function()
			opened(function(_, ctx)
				ctx.coordinated = answer
				reload(ctx)
				helpers.assert_eq(ctx.drain(), { "native reload" })
			end)
		end)
	end

	for _, case in ipairs({
		{ "is refused", function() return false end, "the reload request was refused" },
		{ "answers no boolean", function() return 1 end, "the reload request was refused" },
		{ "raises", function() error("owner gone", 0) end, "owner gone" },
		{ "aborts during the request and is refused", function(abort) abort("aborted"); return false end, "aborted" },
	}) do
		helpers.it("says once that the answers wait for a reload that " .. case[1], function()
			opened(function(_, ctx)
				ctx.request = case[2]
				reload(ctx)
				ctx.aborted("later abort")
				helpers.assert_eq(ctx.lines("error"),
					{ "error The reload that applies the onboarding answers did not run: " .. case[3] .. "." })
				local work = ctx.run_deferred("onboarding.notice")
				helpers.assert_eq(work.delay, 0)
				helpers.assert_eq(ctx.lines("alert"), { PENDING })
				helpers.assert_eq(#ctx.deferred, 0)
			end)
		end)
	end

	for _, answer in ipairs({ false, 1 }) do
		helpers.it("says so when scheduling the reload answers " .. tostring(answer), function()
			opened(function(_, ctx)
				ctx.defer = function(work) if work.label == "onboarding.reload" then return answer end end
				finish(ctx)
				helpers.assert_true(has(ctx,
					"error The reload that applies the onboarding answers could not be scheduled."))
				ctx.run_deferred("onboarding.notice")
				helpers.assert_eq(ctx.log[#ctx.log], PENDING)
			end)
		end)
	end

	helpers.it("logs a notice it cannot schedule", function()
		opened(function(_, ctx)
			ctx.defer = function() return false end
			finish(ctx)
			helpers.assert_true(has(ctx, "error The notice 'onboarding.error.reload_pending' could not be scheduled."))
			helpers.assert_eq(ctx.lines("alert"), {})
		end)
	end)
end

helpers.describe("onboarding finish validation", function()
	onboarding_finish_validation_cases_1()
	onboarding_finish_validation_cases_2()
end)

helpers.describe("onboarding finish commit", function()
	onboarding_finish_commit_cases_1()
	onboarding_finish_commit_cases_2()
	onboarding_finish_commit_cases_3()
	onboarding_finish_commit_cases_4()
end)

helpers.describe("onboarding reload", function()
	onboarding_reload_cases()
end)
