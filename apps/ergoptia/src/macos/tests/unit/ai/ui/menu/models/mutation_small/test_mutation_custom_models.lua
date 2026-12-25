--- tests/unit/ai/ui/menu/models/mutation_small/test_mutation_custom_models.lua

--- ==============================================================================
--- MODULE: Custom Model List Exact Effects
--- DESCRIPTION:
--- The context refusals, the listing filter, every log and collaborator call of
--- an add or a removal, and the rollback when the list changes underneath.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"ai.ui.menu.models.custom_models", "core.ui.engine.dialog_util",
	"core.i18n.engine.i18n", "core.logger.engine.logger",
}

--- Runs one case over the real module with journalled collaborators.
local function with_models(initial, body)
	helpers.with_fresh_modules(OWNED, function()
		local world = { journal = {}, logs = {}, alerts = {}, state = initial or {} }
		local function record(level)
			return function(tag, message, ...)
				helpers.assert_eq(tag, "custom_models")
				world.logs[#world.logs + 1] = { level, string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = {
			debug = record("debug"), info = record("info"), warn = record("warn"), error = record("error"),
			callback = function(tag, label, fn, ...)
				world.callback = { tag, label, fn, select("#", ...) }
				return fn()
			end,
		}
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return key == "menu.llm.remove_model_body" and "body %s" or "T:" .. key end,
		}
		package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
			world.alerts[#world.alerts + 1] = table.pack(...)
			if world.dialog_error then error(world.dialog_error, 0) end
			return world.choice or "T:button.remove"
		end }
		local function step(name) world.journal[#world.journal + 1] = name end
		world.ctx = {
			state = world.state,
			disable_model = function(...)
				step("disable")
				helpers.assert_eq(select("#", ...), 0)
				if world.on_disable then return world.on_disable() end
				return true
			end,
			save_prefs = function(...)
				step("save")
				helpers.assert_eq(select("#", ...), 0)
				if world.on_save then return world.on_save() end
				return true
			end,
			update_menu = function() step("menu") end,
			on_changed = function() step("changed") end,
		}
		local Custom = require("ai.ui.menu.models.custom_models")
		body(Custom.new(world.ctx), world, Custom)
	end)
end

local function entry(backend, name) return { backend = backend, name = name } end

local function listed()
	return { llm_backend = "ollama", llm_model = "", llm_user_models = {
		"junk", entry("mlx", "b"), entry("ollama", "a"), entry("ollama", "b"), entry("ollama", "c"),
	} }
end

local function names(list)
	local out = {}
	for index, item in ipairs(list) do
		out[index] = type(item) == "table" and item.backend .. "/" .. item.name or item
	end
	return out
end

local ALL = { "junk", "mlx/b", "ollama/a", "ollama/b", "ollama/c" }





-- ===============================
-- ===============================
-- ======= 1/ Construction =======
-- ===============================
-- ===============================

helpers.describe("custom models context", function()
	helpers.it("refuses a missing context or state", function()
		with_models(nil, function(_, _, Custom)
			for _, ctx in ipairs({ false, "ctx", {}, { state = "s" } }) do
				local ok, err = pcall(Custom.new, ctx or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, ": custom_models.new requires ctx.state")
			end
		end)
	end)

	for _, name in ipairs({ "disable_model", "save_prefs", "update_menu" }) do
		helpers.it("refuses a context without " .. name, function()
			with_models(nil, function(_, world, Custom)
				world.ctx[name] = nil
				local ok, err = pcall(Custom.new, world.ctx)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, ": custom_models.new requires ctx." .. name)
			end)
		end)
	end

	helpers.it("works without a change listener", function()
		with_models(nil, function(_, world, Custom)
			world.ctx.on_changed = nil
			helpers.assert_eq(Custom.new(world.ctx).add("ollama", "a"), true)
			helpers.assert_nil(world.callback)
			helpers.assert_eq(world.journal, { "save", "menu" })
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Listing =======
-- ==========================
-- ==========================

helpers.describe("custom models listing", function()
	helpers.it("lists only well-formed entries of the backend, in order, as copies", function()
		local kept = entry("ollama", "b")
		with_models({ llm_user_models = {
			"junk", { backend = "ollama" }, { backend = "ollama", name = 4 }, entry("ollama", ""),
			kept, entry("mlx", "o/m"), entry("ollama", "a"),
		} }, function(ops)
			local listed = ops.list_for_backend("ollama")
			helpers.assert_eq(listed, { { name = "b" }, { name = "a" } })
			helpers.assert_true(listed[1] ~= kept)
		end)
	end)

	for label, state in pairs({
		absent = {}, ["a string"] = { llm_user_models = "broken" }, ["a number"] = { llm_user_models = 5 },
	}) do
		helpers.it("lists nothing when the list is " .. label, function()
			with_models(state, function(ops)
				helpers.assert_eq(ops.list_for_backend("ollama"), {})
			end)
		end)
	end
end)





-- ===========================
-- ===========================
-- ======= 3/ Addition =======
-- ===========================
-- ===========================

helpers.describe("custom models addition", function()
	helpers.it("warns about a refused identifier", function()
		with_models(nil, function(ops, world)
			helpers.assert_eq(ops.add("mlx", "bad name"), false)
			helpers.assert_eq(world.logs,
				{ { "warn", "Custom model refused: 'bad name' is not a valid mlx identifier." } })
			helpers.assert_eq(world.journal, {})
		end)
	end)

	helpers.it("appends, saves, redraws then notifies", function()
		local first = entry("mlx", "a")
		with_models({ llm_user_models = { "junk", first } }, function(ops, world)
			local list = world.state.llm_user_models
			helpers.assert_eq(ops.add("ollama", "a"), true, "the same name on another backend is new")
			helpers.assert_true(world.state.llm_user_models == list)
			helpers.assert_eq(list, { "junk", first, entry("ollama", "a") })
			helpers.assert_eq(world.journal, { "save", "menu", "changed" })
			helpers.assert_eq(world.logs, { { "info", "User model added: ollama/a." } })
			helpers.assert_eq(world.callback,
				{ "custom_models", "Custom model change", world.ctx.on_changed, 0 })
		end)
	end)

	helpers.it("changes nothing for a listed model", function()
		with_models({ llm_user_models = { entry("ollama", "a") } }, function(ops, world)
			helpers.assert_eq(ops.add("ollama", "a"), true)
			helpers.assert_eq(#world.state.llm_user_models, 1)
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(world.logs, { { "debug", "User model already present (ollama/a) — no-op." } })
		end)
	end)

	helpers.it("reports a raising save with its traceback", function()
		with_models(nil, function(ops, world)
			world.on_save = function() error("disk gone") end
			helpers.assert_eq(ops.add("ollama", "a"), false)
			local failure = world.logs[2]
			helpers.assert_eq(failure[1], "error")
			helpers.assert_eq(failure[2]:find("Custom model preferences were not persisted: ", 1, true), 1)
			helpers.assert_contains(failure[2], "disk gone")
			helpers.assert_contains(failure[2], "stack traceback")
			helpers.assert_eq(world.journal, { "save" })
		end)
	end)

	for _, previous in ipairs({ false, "broken" }) do
		helpers.it("returns a non-list " .. tostring(previous) .. " to its value after a refused save", function()
			with_models({ llm_user_models = previous }, function(ops, world)
				world.on_save = function() return "yes" end
				helpers.assert_eq(ops.add("ollama", "a"), false)
				helpers.assert_eq(world.state.llm_user_models, previous)
				helpers.assert_eq(world.logs[2], { "error", "Custom model preferences were not persisted: yes." })
			end)
		end)
	end

	helpers.it("keeps an originally empty list after a refused save", function()
		local list = {}
		with_models({ llm_user_models = list }, function(ops, world)
			world.on_save = function() return false end
			ops.add("ollama", "a")
			helpers.assert_true(world.state.llm_user_models == list)
			helpers.assert_eq(list, {})
		end)
	end)
end)

helpers.describe("custom models addition (continued)", function()
	helpers.it("rolls back only its own entry", function()
		local other = entry("ollama", "other")
		with_models(nil, function(ops, world)
			local later = entry("ollama", "later")
			world.on_save = function()
				table.insert(world.state.llm_user_models, 1, other)
				table.insert(world.state.llm_user_models, later)
				return false
			end
			ops.add("ollama", "a")
			helpers.assert_eq(world.state.llm_user_models, { other, later })
			helpers.assert_true(world.state.llm_user_models[1] == other)
		end)
	end)

	helpers.it("rolls back a single insertion even if the entry was repeated", function()
		with_models(nil, function(ops, world)
			world.on_save = function()
				local list = world.state.llm_user_models
				list[2], list[3] = entry("ollama", "other"), list[1]
				return false
			end
			ops.add("ollama", "a")
			helpers.assert_eq(world.state.llm_user_models, { entry("ollama", "other"), entry("ollama", "a") })
		end)
	end)

	helpers.it("leaves a list replaced during the save untouched", function()
		with_models(nil, function(ops, world)
			local replacement
			world.on_save = function()
				replacement = { world.state.llm_user_models[1] }
				world.state.llm_user_models = replacement
				return false
			end
			ops.add("ollama", "a")
			helpers.assert_true(world.state.llm_user_models == replacement)
			helpers.assert_eq(#replacement, 1)
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 4/ Removal =======
-- ==========================
-- ==========================

helpers.describe("custom models removal", function()
	helpers.it("asks before removing, then saves, redraws and notifies", function()
		with_models(listed(), function(ops, world)
			helpers.assert_eq(ops.remove("ollama", "b"), true)
			local alert = world.alerts[1]
			helpers.assert_eq(alert.n, 5)
			helpers.assert_eq({ alert[1], alert[2], alert[3], alert[4], alert[5] }, {
				"T:menu.llm.remove_model_title", "body b", "T:button.remove", "T:button.cancel", "warning",
			})
			helpers.assert_eq(names(world.state.llm_user_models), { "junk", "mlx/b", "ollama/a", "ollama/c" })
			helpers.assert_eq(world.journal, { "save", "menu", "changed" })
			helpers.assert_eq(world.logs, { { "info", "User model removed: ollama/b." } })
		end)
	end)

	helpers.it("keeps the model on any other answer", function()
		with_models(listed(), function(ops, world)
			world.choice = "T:button.cancel"
			helpers.assert_eq(ops.remove("ollama", "b"), false)
			helpers.assert_eq(names(world.state.llm_user_models), ALL)
			helpers.assert_eq(world.journal, {})
		end)
	end)

	helpers.it("keeps the model when the dialog raises, whatever it raised", function()
		with_models(listed(), function(ops, world)
			world.dialog_error = "T:button.remove"
			helpers.assert_eq(ops.remove("ollama", "b"), false)
			helpers.assert_eq(names(world.state.llm_user_models), ALL)
		end)
	end)

	for label, state in pairs({
		["no list"] = {}, ["a broken list"] = { llm_user_models = "broken" },
		["an empty list"] = { llm_user_models = {} },
	}) do
		helpers.it("removes nothing from " .. label, function()
			with_models(state, function(ops, world)
				helpers.assert_eq(ops.remove("ollama", "b"), false)
				helpers.assert_eq(world.journal, {})
				helpers.assert_eq(world.logs, {})
			end)
		end)
	end

	helpers.it("disables the active model and only notifies", function()
		local state = listed()
		state.llm_model = "b"
		with_models(state, function(ops, world)
			helpers.assert_eq(ops.remove("ollama", "b"), true)
			helpers.assert_eq(world.journal, { "disable", "changed" })
		end)
	end)

	for name, refusal in pairs({
		["a truthy disable"] = { "on_disable", function() return "yes" end },
		["a raising disable"] = { "on_disable", function() error("busy") end },
		["a truthy save"] = { "on_save", function() return "yes" end },
	}) do
		helpers.it("restores the entry at its index after " .. name, function()
			local state = listed()
			state.llm_model = refusal[1] == "on_disable" and "b" or ""
			with_models(state, function(ops, world)
				local removed = state.llm_user_models[4]
				world[refusal[1]] = refusal[2]
				helpers.assert_eq(ops.remove("ollama", "b"), false)
				helpers.assert_eq(names(world.state.llm_user_models), ALL)
				helpers.assert_true(world.state.llm_user_models[4] == removed)
				helpers.assert_eq(#world.journal, 1, "nothing is redrawn or notified")
			end)
		end)
	end
end)

helpers.describe("custom models removal (continued)", function()
	helpers.it("reports an unpersisted removal with its traceback", function()
		with_models(listed(), function(ops, world)
			world.on_save = function() error("disk gone") end
			ops.remove("ollama", "b")
			local failure = world.logs[2]
			helpers.assert_eq(failure[1], "error")
			helpers.assert_eq(failure[2]:find("Custom model removal was not persisted: ", 1, true), 1)
			helpers.assert_contains(failure[2], "disk gone")
			helpers.assert_contains(failure[2], "stack traceback")
		end)
	end)

	helpers.it("does not duplicate an entry the save already put back", function()
		with_models(listed(), function(ops, world)
			local removed = world.state.llm_user_models[4]
			world.on_save = function()
				table.insert(world.state.llm_user_models, removed)
				return false
			end
			ops.remove("ollama", "b")
			helpers.assert_eq(names(world.state.llm_user_models),
				{ "junk", "mlx/b", "ollama/a", "ollama/c", "ollama/b" })
		end)
	end)

	helpers.it("appends at the end when the list shrank meanwhile", function()
		with_models(listed(), function(ops, world)
			world.on_save = function()
				local list = world.state.llm_user_models
				while #list > 1 do table.remove(list) end
				return false
			end
			helpers.assert_eq(ops.remove("ollama", "b"), false)
			helpers.assert_eq(names(world.state.llm_user_models), { "junk", "ollama/b" })
		end)
	end)

	helpers.it("restores nothing into a list replaced meanwhile", function()
		with_models(listed(), function(ops, world)
			local replacement = {}
			local replaced = world.state.llm_user_models
			world.on_save = function()
				world.state.llm_user_models = replacement
				return false
			end
			helpers.assert_eq(ops.remove("ollama", "b"), false)
			helpers.assert_eq(replacement, {})
			helpers.assert_eq(names(replaced), { "junk", "mlx/b", "ollama/a", "ollama/c" })
		end)
	end)
end)

return true
