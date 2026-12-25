--- tests/unit/ai/engine/settings/test_scope_restoration_outcomes.lua

--- ==============================================================================
--- MODULE: AI Preference Scope Outcomes
--- DESCRIPTION:
--- Drives ai.engine.scope over a real private config.toml with fake prediction
--- engine and setting readers, and asserts what each port receives, what the
--- file holds and which claims stay held after a refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Registry = require("settings.engine.scope.registry")

local SOURCE = '[llm]\nenabled = true\n[llm.generation]\ntemperature = 0.9\n[foreign]\nvalue = 42\n'
local OWNERS = { "settings", "trigger_settings", "display_settings", "navigation_settings",
	"profile_settings", "agent_settings", "profiles" }
local TEMPERATURE = "llm.generation.temperature"
local CANCEL_PENDING = "AI work cancellation remains pending"

local function fake_world()
	local world = { calls = {}, quiesced = 0, images = {}, enabled = true, restored = {}, reload_reads = {} }
	world.engine = {
		quiesce_configuration = function(token)
			world.token = token
			world.quiesced = world.quiesced + 1
			if world.quiesce then return world.quiesce(world.quiesced) end
			return true
		end,
		acquire_configuration = function() world.engine_claims = (world.engine_claims or 0) + 1; return true end,
		release_configuration = function()
			world.engine_releases = (world.engine_releases or 0) + 1
			world.engine_claims = world.engine_claims - 1
			return true
		end,
		configuration_snapshot = function()
			if world.busy then return nil end
			return { marker = "engine-before" }
		end,
		apply_configuration = function(_, image)
			world.images[#world.images + 1] = image
			world.calls[#world.calls + 1] = "engine.apply"
			if world.engine_apply then return world.engine_apply(image) end
			return true
		end,
	}
	world.readers = {}
	for _, name in ipairs(OWNERS) do
		world.readers[name] = {
			configuration_snapshot = function() return name .. "-before" end,
			restore_configuration = function(snapshot)
				world.calls[#world.calls + 1] = "restore." .. name
				world.restored[name] = snapshot
				if world.restore then return world.restore(name) end
				return true
			end,
			reload_configuration = function()
				world.calls[#world.calls + 1] = "reload." .. name
				local Preferences = require("ai.engine.preferences")
				world.reload_reads[name] = Preferences.get(TEMPERATURE, "default")
				world.admitted_inside = Preferences.admit()
				if world.reload then return world.reload(name) end
				return true
			end,
		}
	end
	world.readers.profiles.is_enabled = function() return world.enabled end
	return world
end

--- Loads a private scope over a private config.toml and restores every module.
local function with_scope(body)
	Sandbox.with_config(SOURCE, function(path)
		local names = { "settings.engine.paths", "ai.engine.preferences", "ai.engine.scope",
			"ai.engine.prediction.engine" }
		for _, name in ipairs(OWNERS) do names[#names + 1] = "ai.engine.settings." .. name end
		local previous = {}
		for _, name in ipairs(names) do previous[name] = package.loaded[name]; package.loaded[name] = nil end
		local date, world = os.date, fake_world()
		local ok, err = pcall(function()
			package.loaded["settings.engine.paths"] = { config = function() return path end }
			package.loaded["ai.engine.prediction.engine"] = world.engine
			for _, name in ipairs(OWNERS) do package.loaded["ai.engine.settings." .. name] = world.readers[name] end
			os.date = function(format, ...)
				if format == "%Y%m%d-%H%M%S" then return "20000101-000000" end
				return date(format, ...)
			end
			world.path = path
			world.scope = require("ai.engine.scope")
			world.preferences = require("ai.engine.preferences")
			function world.owner()
				return world.scope.new({ path = path, backup_path = path .. ".scope-backup", engine = world.engine })
			end
			function world.bytes() return Sandbox.read_bytes(path) end
			body(world)
		end)
		os.date = date
		for _, name in ipairs(names) do package.loaded[name] = previous[name] end
		os.remove(path .. ".scope-backup")
		for index = 1, 4 do os.remove(path .. ".llm-20000101-000000-" .. index .. ".bak") end
		if not ok then error(err, 0) end
	end)
end

local function assert_released(world, owner)
	helpers.assert_eq(owner.pending(), false)
	helpers.assert_eq(world.preferences.admit(), true)
	helpers.assert_eq(world.engine_claims or 0, 0)
end

local function assert_retained(world, owner)
	helpers.assert_eq(owner.pending(), true)
	helpers.assert_eq(world.preferences.admit(), false)
	helpers.assert_eq(world.engine_claims, 1)
end

local function refused_reload(world)
	world.reload = function() return false end
end

helpers.describe("Linux AI scope application", function()
	for _, enabled in ipairs({ true, false }) do
		helpers.it("reloads every reader on the candidate, then applies enabled=" .. tostring(enabled), function()
			with_scope(function(world)
				world.enabled = enabled
				local owner = world.owner()
				helpers.assert_eq(owner.apply("clear"), true)
				local expected = {}
				for _, name in ipairs(OWNERS) do
					expected[#expected + 1] = "reload." .. name
					helpers.assert_eq(world.reload_reads[name], "default", name .. " sees the candidate")
				end
				expected[#expected + 1] = "engine.apply"
				helpers.assert_eq(world.calls, expected)
				helpers.assert_eq(world.images, { { enabled = enabled } })
				helpers.assert_eq(world.admitted_inside, false, "ordinary writes are fenced during the apply")
				helpers.assert_eq(world.bytes():find("temperature", 1, true), nil)
				helpers.assert_eq(require("core.text.engine.toml_codec").decode(world.bytes()).foreign.value, 42)
				assert_released(world, owner)
			end)
		end)
	end

	helpers.it("refuses before touching anything while prediction work is not quiescent", function()
		with_scope(function(world)
			world.busy = true
			local owner = world.owner()
			local ok, detail = owner.apply("clear")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "not quiescent")
			helpers.assert_eq(world.calls, {})
			helpers.assert_eq(world.bytes(), SOURCE)
			assert_released(world, owner)
		end)
	end)

	for _, vector in ipairs({
		{ name = "a reader refuses its reload", set = function(world)
			world.reload = function(name) return name ~= "display_settings" end
		end },
		{ name = "a reader does not acknowledge its reload", set = function(world)
			world.reload = function(name) if name ~= "profiles" then return true end end
		end },
		{ name = "the engine does not literally acknowledge", set = function(world)
			world.engine_apply = function(image) if image.marker then return true end return 1 end
		end },
	}) do
		helpers.it("restores readers, engine and file when " .. vector.name, function()
			with_scope(function(world)
				vector.set(world)
				local owner = world.owner()
				helpers.assert_eq(owner.apply("clear"), false)
				helpers.assert_eq(world.bytes(), SOURCE)
				for _, name in ipairs(OWNERS) do
					helpers.assert_eq(world.restored[name], name .. "-before")
				end
				helpers.assert_eq(world.images[#world.images], { marker = "engine-before" })
				assert_released(world, owner)
			end)
		end)
	end
end)

helpers.describe("Linux AI scope application: retained claims", function()
	for _, vector in ipairs({
		{ name = "cancellation is refused during the restore", after_calls = "reload.settings",
			set = function(world) world.quiesce = function(count) return count == 1 end end,
			heal = function(world) world.quiesce = nil end },
		{ name = "a reader refuses its restore", after_calls = "restore.trigger_settings",
			set = function(world) world.restore = function(name) return name ~= "trigger_settings" end end,
			heal = function(world) world.restore = nil end },
		{ name = "a reader does not acknowledge its restore", after_calls = "restore.settings",
			set = function(world) world.restore = function() return nil end end,
			heal = function(world) world.restore = nil end },
		{ name = "the engine does not acknowledge its restore", after_calls = "engine.apply",
			set = function(world) world.engine_apply = function() return 1 end end,
			heal = function(world) world.engine_apply = nil end },
	}) do
		helpers.it("retains the claims and resumes when " .. vector.name, function()
			with_scope(function(world)
				refused_reload(world)
				vector.set(world)
				local owner = world.owner()
				local ok, detail = owner.apply("clear")
				helpers.assert_eq(ok, false)
				helpers.assert_contains(detail, "rollback remains pending")
				helpers.assert_eq(world.calls[#world.calls], vector.after_calls, "the restore stops at the refusal")
				assert_retained(world, owner)
				helpers.assert_eq(owner.retry_restore(), false)
				assert_retained(world, owner)
				vector.heal(world)
				helpers.assert_eq(owner.retry_restore(), true)
				helpers.assert_eq(world.images[#world.images], { marker = "engine-before" })
				assert_released(world, owner)
			end)
		end)
	end

	for _, vector in ipairs({
		{ name = "answers false", stop = function() return false end },
		{ name = "answers nothing", stop = function() return nil end },
		{ name = "raises", stop = function() error("socket stuck") end },
	}) do
		helpers.it("changes nothing and keeps the claim while the cancellation " .. vector.name, function()
			with_scope(function(world)
				world.quiesce = vector.stop
				local owner = world.owner()
				local ok, detail = owner.apply("clear")
				helpers.assert_eq(ok, false)
				helpers.assert_eq(detail, CANCEL_PENDING)
				helpers.assert_eq(world.calls, {})
				helpers.assert_eq(world.bytes(), SOURCE)
				helpers.assert_eq(world.token.pending(), true)
				assert_retained(world, owner)
				helpers.assert_eq(owner.retry_restore(), false)
				assert_retained(world, owner)
				helpers.assert_eq(world.engine_releases, nil, "no claim is opened while work is still running")
				world.quiesce = nil
				helpers.assert_eq(owner.retry_restore(), true)
				helpers.assert_eq(world.token.pending(), false)
				assert_released(world, owner)
			end)
		end)
	end
end)

helpers.describe("Linux AI scope inverse", function()
	helpers.it("reverts the file and the runtime of its own commit", function()
		with_scope(function(world)
			local owner = world.owner()
			owner.apply("clear")
			helpers.assert_eq(owner.revert(), true)
			helpers.assert_eq(world.bytes(), SOURCE)
			helpers.assert_eq(world.images[#world.images], { marker = "engine-before" })
			assert_released(world, owner)
		end)
	end)

	helpers.it("does not revert until the running work is cancelled", function()
		with_scope(function(world)
			local owner = world.owner()
			owner.apply("clear")
			local committed, images = world.bytes(), #world.images
			world.quiesce = function() return false end
			local ok, detail = owner.revert()
			helpers.assert_eq(ok, false)
			helpers.assert_eq(detail, CANCEL_PENDING)
			helpers.assert_eq(world.bytes(), committed)
			helpers.assert_eq(#world.images, images)
			assert_retained(world, owner)
			world.quiesce = nil
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq(world.bytes(), SOURCE)
			assert_released(world, owner)
		end)
	end)
end)

helpers.describe("Linux AI scope entry points", function()
	local function backup(world, index)
		return Sandbox.read_bytes(world.path .. ".llm-20000101-000000-" .. index .. ".bak")
	end

	helpers.it("refuses an unknown mode without cancelling any work", function()
		with_scope(function(world)
			helpers.assert_eq(world.scope.apply("reset"), false)
			helpers.assert_eq(world.scope.apply(nil), false)
			helpers.assert_eq(world.quiesced, 0)
			helpers.assert_eq(world.bytes(), SOURCE)
			helpers.assert_eq(world.scope.apply("clear"), true)
			helpers.assert_eq(backup(world, 1), SOURCE, "a refused mode consumes no request")
		end)
	end)

	helpers.it("backs each application up under its own sequence number", function()
		with_scope(function(world)
			helpers.assert_eq(world.scope.apply("clear"), true)
			local cleared = world.bytes()
			helpers.assert_eq(backup(world, 1), SOURCE)
			Sandbox.write_bytes(world.path, SOURCE)
			helpers.assert_eq(world.scope.apply("recommended"), true)
			helpers.assert_eq(backup(world, 2), SOURCE)
			helpers.assert_eq(world.bytes() ~= cleared, true, "recommended is not a clear")
		end)
	end)

	helpers.it("reports a refused application and logs why", function()
		with_scope(function(world)
			local Logger = require("core.logger.engine.shim")
			local original, logged = Logger.error, {}
			Logger.error = function(_, format, ...) logged[#logged + 1] = string.format(format, ...) end
			world.busy = true
			local ok, result = pcall(world.scope.apply, "clear")
			Logger.error = original
			helpers.assert_eq(ok, true)
			helpers.assert_eq(result, false)
			helpers.assert_contains(table.concat(logged, "\n"), "AI preference scope clear refused")
			helpers.assert_contains(table.concat(logged, "\n"), "not quiescent")
		end)
	end)

	helpers.it("recovers a retained owner before starting the next application", function()
		with_scope(function(world)
			world.quiesce = function() return false end
			helpers.assert_eq(world.scope.apply("clear"), false)
			helpers.assert_eq(Registry.pending_names(), { "llm_scope" })
			local participant = world.scope.participant()
			helpers.assert_eq(participant.pending(), true)
			local asked = world.quiesced
			helpers.assert_eq(world.scope.apply("clear"), false)
			helpers.assert_eq(world.quiesced, asked + 1, "only the retained cancellation is retried")
			helpers.assert_eq(participant.pending(), true)
			helpers.assert_eq(world.bytes(), SOURCE)
			world.quiesce = nil
			helpers.assert_eq(world.scope.apply("clear"), true)
			helpers.assert_eq(participant.pending(), false)
			helpers.assert_eq(Registry.pending_names(), {})
		end)
	end)

	helpers.it("lets a composition apply a mode and revert that very request", function()
		for _, mode in ipairs({ "clear", "recommended" }) do
			local direct
			with_scope(function(world)
				world.scope.apply(mode)
				direct = world.bytes()
			end)
			with_scope(function(world)
				local participant, answers = world.scope.participant(), {}
				participant.apply(mode, function(ok) answers[#answers + 1] = ok end)
				helpers.assert_eq(world.bytes(), direct)
				participant.revert(function(ok) answers[#answers + 1] = ok end)
				helpers.assert_eq(answers, { true, true })
				helpers.assert_eq(world.bytes(), SOURCE)
			end)
		end
	end)
end)
