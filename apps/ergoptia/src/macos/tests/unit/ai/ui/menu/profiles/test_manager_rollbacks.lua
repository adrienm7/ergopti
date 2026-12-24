--- tests/unit/ai/ui/menu/profiles/test_manager_rollbacks.lua

--- ==============================================================================
--- MODULE: Profile Candidate and Edit Rollback Contract
--- DESCRIPTION:
--- The exact boundary order of candidate activation and of an edit, and of each
--- rollback: what is reasserted, what stays owed and what is retried.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

local run = Fixture.run
local CREATE = "t:menu.profiles.create_profile"

local function state_with(active)
	return { llm_active_profile = active or "basic", llm_num_predictions = 1,
		llm_user_profiles = { { id = "u1", label = "Own" }, { id = "u2", label = "Two" } },
		llm_profile_shortcuts = {}, llm_model = "m", llm_app_profile_overrides = "" }
end

local function pending_message(world)
	for _, message in ipairs(world.messages("error")) do
		if message:find("rollback remains pending at", 1, true) then return message end
	end
	return nil
end

--- Creates a candidate through the deferred editor and reports the save receipt.
local function create(world, candidate)
	world.plan.editor_open = { function(_, save) world.saved = save(candidate) end }
	world.row(world.menu(), CREATE).action()
	world.fire()
	return world.saved
end

--- A selection that refuses and declares what it already touched.
local function refusing(status)
	return function() return false, nil, status end
end

helpers.describe("candidate activation rollback", function()
	helpers.it("reasserts the prior registry and owes only what the selection touched", function()
		local cases = {
			{ status = nil, journal = { "set_user_profiles:0", "set_user_profiles:0" } },
			{ status = { persistence_touched = true }, journal = { "set_user_profiles:0", "save_prefs",
				"set_user_profiles:0", "set_user_profiles:0" } },
			{ status = { menu_touched = true }, journal = { "set_user_profiles:0", "update_menu",
				"set_user_profiles:0", "set_user_profiles:0" } },
			{ status = { persistence_touched = true, menu_touched = true }, journal = { "set_user_profiles:0",
				"save_prefs", "set_user_profiles:0", "update_menu", "set_user_profiles:0", "set_user_profiles:0" } },
		}
		for _, case in ipairs(cases) do
			run(nil, function(world)
				local original = world.state.llm_user_profiles
				world.plan.set_llm_profile = { refusing(case.status) }
				helpers.assert_eq(create(world, { id = "n1", label = "N" }), false)
				local expected = { "editor_open:new", "set_user_profiles:1", "set_llm_profile:n1" }
				for _, entry in ipairs(case.journal) do expected[#expected + 1] = entry end
				helpers.assert_eq(world.journal, expected)
				helpers.assert_true(world.state.llm_user_profiles == original)
				helpers.assert_eq(world.messages("info"), { "Uncommitted profile candidate 'n1' rolled back." })
				helpers.assert_eq(world.manager.scope_idle(), true)
			end)
		end
	end)

	helpers.it("rolls back a refused registry publication", function()
		run(nil, function(world)
			world.plan.set_user_profiles = { "false" }
			helpers.assert_eq(create(world, { id = "n1", label = "N" }), false)
			helpers.assert_eq(world.journal, { "editor_open:new", "set_user_profiles:1", "set_user_profiles:0",
				"set_user_profiles:0" })
			helpers.assert_eq(#world.state.llm_user_profiles, 0)
			helpers.assert_eq(world.messages("error")[1],
				"Profile candidate registry publication refused: false.")
		end)
	end)

	helpers.it("waits for the switcher before touching the registry", function()
		run(nil, function(world)
			local settled = false
			local capabilities = {}
			world.deps.settle_llm_switcher_recovery = function(capability)
				capabilities[#capabilities + 1] = capability or "none"
				return settled
			end
			-- The gate must pass to reach the selection, then owe afterwards.
			settled = true
			world.plan.set_llm_profile = { function()
				settled = false
				return false, nil, { recovery_pending = true, persistence_touched = true }
			end }
			helpers.assert_eq(create(world, { id = "n1", label = "N" }), false)
			helpers.assert_eq(world.journal, { "editor_open:new", "set_user_profiles:1", "set_llm_profile:n1" })
			helpers.assert_eq(#world.state.llm_user_profiles, 1)
			helpers.assert_eq(world.messages("error")[#world.messages("error")],
				"Profile candidate 'n1' retained until runtime compensation settles.")
			local settle = world.deps.settle_profile_candidate_recovery
			world.journal = {}
			helpers.assert_eq(settle("token"), false)
			helpers.assert_eq(capabilities[#capabilities], "token")
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(world.messages("error")[#world.messages("error")],
				"Profile candidate 'n1' remains owned by pending runtime compensation.")
			settled = true
			helpers.assert_eq(settle("token"), true)
			helpers.assert_eq(world.journal, { "set_user_profiles:0", "save_prefs", "set_user_profiles:0",
				"set_user_profiles:0" })
			helpers.assert_eq(world.messages("warn")[1], "Retrying retained profile candidate rollback.")
			helpers.assert_eq(settle(), true)
			helpers.assert_eq(#world.journal, 4)
		end)
	end)
end)

helpers.describe("candidate activation rollback (2)", function()
	helpers.it("names each boundary still owed and retries only that", function()
		local cases = {
			{ plan = { save_prefs = { "false" } }, status = { persistence_touched = true },
				owed = "preferences", retry = { "set_user_profiles:0", "save_prefs", "set_user_profiles:0",
					"set_user_profiles:0" } },
			{ plan = { update_menu = { "false" } }, status = { menu_touched = true }, owed = "menu",
				retry = { "set_user_profiles:0", "update_menu", "set_user_profiles:0", "set_user_profiles:0" } },
			{ plan = { update_menu = { "throw" } }, status = { menu_touched = true }, owed = "menu",
				retry = { "set_user_profiles:0", "update_menu", "set_user_profiles:0", "set_user_profiles:0" } },
			{ plan = { set_user_profiles = { "ok", "false" } }, owed = "runtime registry",
				retry = { "set_user_profiles:0", "set_user_profiles:0" } },
			{ plan = { set_user_profiles = { "ok", "ok", "false" } }, status = { persistence_touched = true },
				owed = "post-preference runtime registry", retry = { "set_user_profiles:0", "set_user_profiles:0" } },
			{ plan = { set_user_profiles = { "ok", "ok", "false" } }, status = { menu_touched = true },
				owed = "post-menu runtime registry", retry = { "set_user_profiles:0", "set_user_profiles:0" } },
			{ plan = { set_user_profiles = { "ok", "ok", "false" } }, owed = "final runtime registry",
				retry = { "set_user_profiles:0", "set_user_profiles:0" } },
		}
		for _, case in ipairs(cases) do
			run(nil, function(world)
				for name, modes in pairs(case.plan) do world.plan[name] = modes end
				world.plan.set_llm_profile = { refusing(case.status) }
				helpers.assert_eq(create(world, { id = "n1", label = "N" }), false)
				helpers.assert_eq(pending_message(world),
					"Profile candidate rollback remains pending at: " .. case.owed .. ".")
				world.journal = {}
				helpers.assert_eq(world.deps.settle_profile_candidate_recovery(), true, case.owed)
				helpers.assert_eq(world.journal, case.retry, case.owed)
			end)
		end
	end)

	helpers.it("lists a refused preference save after its registry reassertion", function()
		run(nil, function(world)
			world.plan.save_prefs = { "false" }
			world.plan.set_user_profiles = { "ok", "ok", "false" }
			world.plan.set_llm_profile = { refusing({ persistence_touched = true }) }
			create(world, { id = "n1", label = "N" })
			helpers.assert_eq(pending_message(world),
				"Profile candidate rollback remains pending at: post-preference runtime registry, preferences.")
		end)
	end)

	helpers.it("refuses a candidate without an identity", function()
		for _, candidate in ipairs({ { label = "N" }, { id = 3, label = "N" }, { id = "", label = "N" } }) do
			run(nil, function(world)
				helpers.assert_eq(create(world, candidate), false)
				helpers.assert_eq(world.messages("error"),
					{ "Profile candidate activation refused because its identity is invalid." })
				helpers.assert_eq(world.journal, { "editor_open:new" })
			end)
		end
	end)

	helpers.it("appends the candidate after the stored profiles", function()
		run({ state = state_with() }, function(world)
			create(world, { id = "n1", label = "N" })
			helpers.assert_eq(world.state.llm_user_profiles,
				{ { id = "u1", label = "Own" }, { id = "u2", label = "Two" }, { id = "n1", label = "N" } })
			helpers.assert_true(world.published == world.state.llm_user_profiles)
		end)
	end)
end)

local EDIT = "t:menu.profiles.edit_profile"

local function edit(world)
	local save
	world.plan.editor_open = { function(_, given) save = given end }
	world.child("Own", EDIT).action()
	world.fire()
	world.journal = {}
	return save
end

local function updated() return { id = "u1", label = "Better" } end

local FORWARD = { "set_user_profiles:2", "set_active_profile:u2", "save_prefs", "update_menu" }

local BACK = { "set_user_profiles:2", "set_active_profile:u2" }

local function join(...)
	local out = {}
	for _, list in ipairs({ ... }) do
		for _, entry in ipairs(list) do out[#out + 1] = entry end
	end
	return out
end

helpers.describe("edit transaction rollback", function()
	helpers.it("undoes exactly the boundaries reached", function()
		local cases = {
			{ name = "set_user_profiles", journal = { "set_user_profiles:2", "set_user_profiles:2" },
				message = "Profile edit registry publication refused: false." },
			{ name = "set_active_profile", journal = join({ FORWARD[1], FORWARD[2] }, BACK),
				message = "Profile edit active-profile publication refused: false." },
			{ name = "save_prefs", journal = join({ FORWARD[1], FORWARD[2], FORWARD[3] }, BACK,
				{ "save_prefs" }, BACK), message = "Profile edit preference publication refused: false." },
			{ name = "update_menu", journal = join(FORWARD, BACK, { "save_prefs" }, BACK, { "update_menu" }, BACK),
				message = "Profile edit menu publication refused: false." },
		}
		for _, case in ipairs(cases) do
			run({ state = state_with("u2") }, function(world)
				local save = edit(world)
				local original = world.state.llm_user_profiles
				world.plan[case.name] = { "false" }
				helpers.assert_eq(save(updated()), false, case.name)
				helpers.assert_eq(world.journal, case.journal, case.name)
				helpers.assert_eq(world.messages("error")[1], case.message)
				helpers.assert_true(world.state.llm_user_profiles == original)
				helpers.assert_eq(world.state.llm_active_profile, "u2")
				helpers.assert_eq(#world.notified, 0)
				helpers.assert_eq(world.deps.settle_profile_edit_recovery(), true)
				helpers.assert_eq(#world.journal, #case.journal, "nothing stays owed")
			end)
		end
	end)

	helpers.it("names each boundary still owed and retries it", function()
		local cases = {
			{ first = "set_user_profiles", plan = { "false", "false" }, owed = "runtime identities" },
			{ first = "save_prefs", plan = { "false", "false" }, owed = "preferences" },
			{ first = "update_menu", plan = { "false", "false" }, owed = "menu" },
			{ first = "save_prefs", other = "set_user_profiles", plan = { "false" },
				modes = { "ok", "ok", "false" }, owed = "post-preference identities" },
			{ first = "update_menu", other = "set_user_profiles", plan = { "false" },
				modes = { "ok", "ok", "ok", "false" }, owed = "post-menu identities" },
			{ first = "save_prefs", other = "set_active_profile", plan = { "false", "false" },
				modes = { "ok", "ok", "false" }, owed = "preferences, post-preference identities" },
		}
		for _, case in ipairs(cases) do
			run({ state = state_with("u2") }, function(world)
				local save = edit(world)
				world.plan[case.first] = case.plan
				if case.other then world.plan[case.other] = case.modes end
				helpers.assert_eq(save(updated()), false, case.owed)
				helpers.assert_eq(pending_message(world),
					"Profile edit rollback remains pending at: " .. case.owed .. ".")
				helpers.assert_eq(world.manager.scope_idle(), false)
				helpers.assert_eq(world.deps.settle_profile_edit_recovery(), true, case.owed)
				helpers.assert_eq(world.messages("warn")[#world.messages("warn")],
					"Retrying retained profile edit rollback.")
				helpers.assert_eq(world.deps.settle_profile_edit_recovery(), true)
				helpers.assert_eq(#world.messages("warn"), 1)
			end)
		end
	end)

	helpers.it("refuses a second edit and a recovery while a boundary is running", function()
		run({ state = state_with("u2") }, function(world)
			local save = edit(world)
			local inner = {}
			world.plan.save_prefs = { function()
				inner.settle = world.deps.settle_profile_edit_recovery()
				inner.idle = world.manager.scope_idle()
				return true
			end }
			helpers.assert_eq(save(updated()), true)
			helpers.assert_eq(inner, { settle = false, idle = false })
			helpers.assert_eq(world.messages("warn"), { "Profile edit recovery refused inside an active boundary." })
		end)
	end)
end)

helpers.describe("edit transaction rollback (2)", function()
	helpers.it("restores the predecessor when a gate raises mid-transaction", function()
		run({ state = state_with("u2") }, function(world)
			local save = edit(world)
			world.plan.save_prefs = { function() return true end }
			local original = world.state.llm_user_profiles
			world.engine.set_user_profiles = nil
			helpers.assert_eq(save(updated()), false)
			helpers.assert_true(world.state.llm_user_profiles == original)
		end)
	end)
end)

--- Opens the editor of the first stored profile and returns its save.
local function edit_save(world)
	local save
	world.plan.editor_open = { function(_, given) save = given end }
	world.child("Own", "t:menu.profiles.edit_profile").action()
	world.fire()
	return save
end

helpers.describe("edit refusals before the transaction", function()
	helpers.it("refuses a new edit while the previous rollback cannot settle", function()
		run({ state = state_with() }, function(world)
			local save = edit_save(world)
			world.plan.save_prefs = { "false", "false", "false" }
			helpers.assert_eq(save({ id = "u1", label = "A" }), false)
			world.journal = {}
			helpers.assert_eq(save({ id = "u1", label = "B" }), false)
			helpers.assert_eq(world.journal, { "set_user_profiles:2", "set_active_profile:basic",
				"save_prefs", "set_user_profiles:2", "set_active_profile:basic" }, "only the owed rollback ran")
			helpers.assert_eq(world.state.llm_user_profiles[1].label, "Own")
		end)
	end)

	helpers.it("refuses an edit once the registry is gone", function()
		run({ state = state_with() }, function(world)
			local save = edit_save(world)
			world.state.llm_user_profiles = nil
			world.journal = {}
			helpers.assert_eq(save({ id = "u1", label = "A" }), false)
			helpers.assert_eq(world.journal, {})
		end)
	end)

	helpers.it("names a preference boundary that has no owner", function()
		run({ state = state_with() }, function(world)
			local save = edit_save(world)
			world.deps.save_prefs = nil
			helpers.assert_eq(save({ id = "u1", label = "A" }), false)
			helpers.assert_eq(world.messages("error")[1],
				"Profile edit preference publication refused because its callback is unavailable.")
		end)
	end)
end)

helpers.describe("profile rows over unusual stored data", function()
	helpers.it("refuses to delete a profile whose identity is empty", function()
		local state = state_with()
		state.llm_user_profiles = { { id = "", label = "Blank" } }
		run({ state = state }, function(world)
			helpers.assert_eq(world.child("Blank", "t:menu.profiles.delete_profile").action(), false)
			helpers.assert_eq(world.journal, {})
		end)
	end)

	helpers.it("draws the custom rows without a stored shortcut table", function()
		local state = state_with()
		state.llm_profile_shortcuts = nil
		run({ state = state }, function(world)
			helpers.assert_true(world.row(world.menu(), "Own") ~= nil)
		end)
	end)
end)
