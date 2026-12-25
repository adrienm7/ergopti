--- tests/unit/settings/scope/test_script_scope_requests_mutation.lua

--- ==============================================================================
--- MODULE: Script Scope Requests
--- DESCRIPTION:
--- The start adoption, the rewrite of one configured row, the direct owner and
--- the restore or clear of every script row, over the real files and owners.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.scope.script_scope_fixture")
local Doubles = require("tests.support.settings.module_doubles")

local STAMP = Fixture.STAMP
local ALIASES = {
	["script.locale"] = { alias = "locale" },
	["script.log_level"] = { alias = "script.log_level" },
	["script.show_error_dialog"] = { alias = "script.show_error_dialog" },
	["script.reading_font"] = { alias = "script.reading_font" },
	["script.reading_spacing"] = { alias = "script.reading_spacing" },
	["script.confirm_quit"] = { alias = "script.confirm_quit" },
}
-- Every row away from its default, in both places.
local CHOSEN = '[script]\nlocale = "fr"\nlog_level = "ERROR"\nshow_error_dialog = false\nreading_font = "dyslexic"\n'
	.. 'reading_spacing = "wide"\nconfirm_quit = true\n[other]\nkeep = 1\n'
local STORED = '{"locale":"fr","script.log_level":"ERROR","script.show_error_dialog":false,"script.reading_font":"dyslexic",'
	.. '"script.reading_spacing":"wide","script.confirm_quit":true,"foreign":1}'

--- The six native values now, in one table.
local function live(fixture)
	return { font = fixture.native["script.reading_font"].get(), spacing = fixture.native["script.reading_spacing"].get(),
		quit = fixture.native["script.confirm_quit"].get(), dialog = fixture.native["script.show_error_dialog"].is_enabled(),
		level = fixture.native["script.log_level"].current(), locale = fixture.native["script.locale"].get_locale() }
end

--- The exact store bytes one of its rollback copies holds.
local function copied_store(fixture, path) return require("core.text.engine.json").decode(fixture.read(path)).source.content end

--- Asserts that config.toml states no script row and kept the rest.
local function assert_cleared(fixture)
	local document = fixture.document()
	helpers.assert_eq({ document.script or {}, document.other }, { {}, { keep = 1 } })
end

local CHOSEN_LIVE = { font = "dyslexic", spacing = "wide", quit = true, dialog = false, level = "ERROR", locale = "fr" }

helpers.describe("script scope requests: the start adoption", function()
	helpers.it("names each row's native alias", function()
		Fixture.run({}, function(fixture) helpers.assert_eq(fixture.scope.alias_names(), ALIASES) end)
	end)

	helpers.it("writes every configured row into the store and clears the rows the file lacks", function()
		Fixture.run({ config = '[script]\nlocale = "fr"\nconfirm_quit = true\n',
			storage = '{"locale":"en","script.log_level":"ERROR","foreign":1}' }, function(fixture)
			helpers.assert_eq(fixture.scope.adopt_configured(), { ["script.locale"] = "fr", ["script.confirm_quit"] = true })
			helpers.assert_eq({ fixture.storage.get("locale"), fixture.storage.get("script.confirm_quit"),
				fixture.storage.get("script.log_level") or "cleared", fixture.storage.get("foreign") }, { "fr", true, "cleared", 1 })
			helpers.assert_eq(fixture.logs, {})
		end)
	end)

	helpers.it("adopts nothing from a malformed file and says so", function()
		Fixture.run({ config = "[script\n", storage = '{"locale":"en"}' }, function(fixture)
			local adopted, detail = fixture.scope.adopt_configured()
			helpers.assert_eq({ adopted == nil, detail }, { true, "config.toml is not valid TOML" })
			helpers.assert_eq(fixture.storage.get("locale"), "en")
			helpers.assert_eq(fixture.logs, { "error: config.toml [script] rows were not adopted at start: config.toml is not valid TOML." })
		end)
	end)
end)

helpers.describe("script scope requests: one configured row", function()
	helpers.it("rewrites the row and reports a refusal", function()
		Fixture.run({ config = '[script]\nlog_level = "ERROR"\n' }, function(fixture)
			helpers.assert_eq(fixture.scope.rewrite_configured("script.log_level", "DEBUG"), true)
			helpers.assert_eq(fixture.document(), { script = { log_level = "DEBUG" } })
			fixture.write(fixture.config, "[script\n")
			helpers.assert_eq(fixture.scope.rewrite_configured("script.log_level", "INFO"), false)
			helpers.assert_eq(fixture.logs, { "error: script.log_level was not changed: config.toml is not valid TOML." })
		end)
	end)

	helpers.it("returns a receipt that verifies and restores the exact earlier bytes", function()
		local source = '# note\n[script]\nlog_level = "ERROR"\n'
		Fixture.run({ config = source }, function(fixture)
			local committed, detail, receipt = fixture.scope.rewrite_configured_owned("script.log_level", "DEBUG")
			helpers.assert_eq({ committed, detail == nil, receipt.path, receipt.before }, { true, true, fixture.config, source })
			helpers.assert_eq(receipt.after, fixture.read())
			helpers.assert_eq(fixture.document(), { script = { log_level = "DEBUG" } })
			helpers.assert_eq(fixture.scope.verify_configured_rewrite(receipt), true)
			helpers.assert_eq(fixture.scope.restore_configured_rewrite(receipt), true)
			helpers.assert_eq(fixture.read(), source)
			helpers.assert_eq(fixture.scope.verify_configured_rewrite(receipt), false)
			fixture.write(fixture.config, "later = 1\n")
			helpers.assert_eq(fixture.scope.restore_configured_rewrite(receipt), false, "a later writer's file is kept")
		end)
	end)
end)

--- Creates the owner over the fixture's files.
local function create(fixture, overrides)
	local options = { path = fixture.config, backup_path = fixture.config .. ".bak",
		storage_backup_path = fixture.store .. ".bak", files = require("core.fs.adapters.file_system") }
	for key, value in pairs(overrides or {}) do options[key] = value end
	return fixture.scope.new(options)
end

local function direct_owner_cases()
	helpers.it("needs its options", function()
		Fixture.run({}, function(fixture)
			helpers.assert_eq(Doubles.refusal(fixture.scope.new), "script scope requires its options")
		end)
	end)

	helpers.it("restores every row and gives all of it back", function()
		Fixture.run({ config = CHOSEN, storage = STORED }, function(fixture)
			assert(fixture.native["script.log_level"].apply())
			helpers.assert_eq(live(fixture), CHOSEN_LIVE)
			local owner = create(fixture)
			helpers.assert_eq(owner.pending(), false)
			helpers.assert_eq({ owner.apply("clear") }, { true })
			assert_cleared(fixture)
			helpers.assert_eq({ fixture.read(fixture.config .. ".bak"), copied_store(fixture, fixture.store .. ".bak") }, { CHOSEN, STORED })
			local neutral = live(fixture)
			neutral.locale = nil
			helpers.assert_eq(neutral, { font = "default", spacing = "default", quit = false, dialog = true, level = "INFO" })
			helpers.assert_eq({ fixture.storage.get("locale"), fixture.storage.get("foreign") }, { "", 1 })
			helpers.assert_eq(owner.revert(), true)
			helpers.assert_eq(fixture.read(), CHOSEN)
			helpers.assert_eq(live(fixture), CHOSEN_LIVE)
			helpers.assert_eq(owner.release(), true)
		end)
	end)

	helpers.it("refuses a file the start made read-only", function()
		Fixture.run({ config = CHOSEN, storage = STORED }, function(fixture)
			local owner = create(fixture)
			require("core.text.engine.toml_codec.writer").refuse_writes(fixture.config, "newer schema")
			helpers.assert_eq({ owner.apply("clear") }, { false, "configuration admission refused" })
			helpers.assert_eq({ fixture.read(), fixture.files() }, { CHOSEN, { "config.toml" } })
		end)
	end)

	helpers.it("prefers the given native aliases and store", function()
		Fixture.run({ config = CHOSEN, storage = STORED }, function(fixture)
			local key = "script.confirm_quit"
			local storage = { }
			helpers.assert_eq(Doubles.refusal(create, fixture, { storage = storage }), "script settings owner lacks acquire_owned")
			helpers.assert_eq(Doubles.refusal(create, fixture, { only = { [key] = true } }):match("^native script alias is outside") ~= nil,
				true, "all six aliases are too many for one row")
			local owner = create(fixture, { only = { [key] = true }, aliases = { [key] = { alias = key, native = fixture.native[key] } } })
			helpers.assert_eq({ owner.apply("clear") }, { true })
			local expected = {}
			for name, value in pairs(CHOSEN_LIVE) do expected[name] = value end
			expected.quit = false
			local observed = live(fixture)
			observed.level, expected.level = nil, nil
			helpers.assert_eq(observed, expected, "only the named row is cleared")
		end)
	end)
end

local function native_inverse_cases()
	helpers.it("keeps the inverse until every native owner forgets it", function()
		Fixture.run({ config = CHOSEN, storage = STORED }, function(fixture)
			local admit = fixture.refuse("script.confirm_quit", "scope_forget")
			local owner = create(fixture)
			assert(owner.apply("clear"))
			helpers.assert_eq(owner.release(), false)
			admit()
			helpers.assert_eq(owner.release(), true)
		end)
	end)

	helpers.it("hands the native owners a token that says whether the transaction is running", function()
		Fixture.run({ config = CHOSEN, storage = STORED }, function(fixture)
			local native, seen, owner = fixture.native["script.confirm_quit"], {}, nil
			local acquire, apply = native.scope_acquire, native.scope_apply
			native.scope_acquire = function(token)
				seen.acquiring, seen.released = token.pending(), owner.release()
				return acquire(token)
			end
			native.scope_apply = function(token, ...)
				seen.applying, seen.token = token.pending(), token
				return apply(token, ...)
			end
			owner = create(fixture)
			helpers.assert_eq({ owner.apply("clear") }, { true })
			helpers.assert_eq({ seen.acquiring, seen.released, seen.applying, seen.token.pending() }, { false, false, true, false })
		end)
	end)

	helpers.it("does not release while its rollback is owed", function()
		Fixture.run({ config = CHOSEN, storage = STORED }, function(fixture)
			local admit = fixture.refuse("script.confirm_quit", "scope_restore")
			local owner = create(fixture)
			assert(owner.apply("clear"))
			helpers.assert_eq(owner.revert(), false)
			helpers.assert_eq({ owner.pending(), owner.release() }, { true, false })
			helpers.assert_eq(fixture.storage.set("locale", "en"), false, "the store stays with the owed rollback")
			admit()
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq({ fixture.read(), owner.pending() }, { CHOSEN, false })
		end)
	end)
end

helpers.describe("script scope requests: the direct owner", function()
	direct_owner_cases()
	native_inverse_cases()
end)

helpers.describe("script scope requests: restore and clear", function()
	--- The names of the nth request's two copies.
	local function copies(index)
		local name = "config.toml.script-" .. STAMP .. "-" .. index .. ".bak"
		return name, name .. ".settings"
	end

	helpers.it("keeps one numbered pair of copies per request", function()
		Fixture.run({ config = CHOSEN, storage = STORED }, function(fixture)
			helpers.assert_eq({ fixture.scope.apply("clear") }, { true })
			local config, store = copies(1)
			helpers.assert_eq(fixture.files(), { "config.toml", config, store })
			helpers.assert_eq({ fixture.read(fixture.folder .. "/" .. config), copied_store(fixture, fixture.folder .. "/" .. store) },
				{ CHOSEN, STORED })
			helpers.assert_eq(fixture.scope.apply("recommended"), true)
			local second, second_store = copies(2)
			helpers.assert_eq(fixture.files(), { "config.toml", config, store, second, second_store })
			helpers.assert_eq(fixture.logs, {})
		end)
	end)

	helpers.it("says why a request was refused", function()
		Fixture.run({ config = "[script\n" }, function(fixture)
			local committed, detail = fixture.scope.apply("clear")
			helpers.assert_eq(committed, false)
			helpers.assert_type(detail, "string")
			helpers.assert_eq(fixture.logs, { "warn: Script scope refused: " .. detail .. "." })
			helpers.assert_eq(require("settings.engine.scope.registry").pending_names(), {})
		end)
	end)

	helpers.it("takes part in the composition with the request's own inverse", function()
		Fixture.run({ config = CHOSEN, storage = STORED }, function(fixture)
			assert(fixture.native["script.log_level"].apply())
			local participant = fixture.scope.participant()
			helpers.assert_eq(participant.pending(), false)
			local answer
			local function record(...) answer = { ... } end
			participant.apply("clear", record)
			helpers.assert_eq(answer, { true })
			helpers.assert_eq(participant.pending(), false)
			participant.revert(record)
			helpers.assert_eq(answer, { true })
			helpers.assert_eq({ fixture.read(), live(fixture) }, { CHOSEN, CHOSEN_LIVE })
		end)
	end)

	helpers.it("retains an owed rollback, refuses the next request and tells Quit", function()
		Fixture.run({ config = CHOSEN, storage = STORED }, function(fixture)
			local Registry = require("settings.engine.scope.registry")
			local admit = fixture.refuse("script.confirm_quit", "scope_restore")
			local participant, answer = fixture.scope.participant(), nil
			local function record(...) answer = { ... } end
			participant.apply("clear", record)
			participant.revert(record)
			helpers.assert_eq(answer[1], false)
			helpers.assert_eq({ participant.pending(), Registry.pending_names() }, { true, { "script_scope" } })
			helpers.assert_eq({ fixture.scope.apply("clear") }, { false, "script rollback remains pending" })
			helpers.assert_eq(#fixture.files(), 3, "a request refused at once writes no copy")
			admit()
			helpers.assert_eq(fixture.scope.apply("clear"), true, "the settled rollback admits the next request")
			helpers.assert_eq(Registry.pending_names(), {})
			assert_cleared(fixture)
		end)
	end)
end)
