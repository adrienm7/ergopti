--- tests/unit/ai/ui/menu/profiles/test_manager_transactions.lua

--- ==============================================================================
--- MODULE: Profile Registry Transactions Contract
--- DESCRIPTION:
--- The exact boundary order of Delete, candidate activation and edit, and of
--- each rollback: what is reasserted, what stays owed and what is retried.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.profiles.manager_ports_fixture")

local run = Fixture.run
local DELETE, CREATE = "t:menu.profiles.delete_profile", "t:menu.profiles.create_profile"

local function state_with(active)
	return { llm_active_profile = active or "basic", llm_num_predictions = 1,
		llm_user_profiles = { { id = "u1", label = "Own" }, { id = "u2", label = "Two" } },
		llm_profile_shortcuts = {}, llm_model = "m", llm_app_profile_overrides = "" }
end

local function delete(world, label) return world.child(label or "Own", DELETE).action() end

--- A selection port that also hands out an intent lease when asked for one.
local function leasing(world)
	return function(pid, opts)
		world.state.llm_active_profile = pid
		world.options_seen = world.options_seen or {}
		world.options_seen[#world.options_seen + 1] = opts
		if not opts.defer_intent then return true end
		return true, {
			commit = function() world.note("intent_commit"); return true end,
			cancel = function()
				world.note("intent_cancel")
				local queue = world.plan.intent_cancel
				local mode = queue and table.remove(queue, 1)
				if mode == "false" then return false end
				return true
			end,
		}
	end
end

local function select_plan(world, count)
	world.plan.set_llm_profile = {}
	for index = 1, count do world.plan.set_llm_profile[index] = leasing(world) end
end

local function pending_message(world)
	for _, message in ipairs(world.messages("error")) do
		if message:find("rollback remains pending at", 1, true) then return message end
	end
	return nil
end

helpers.describe("confirmed profile deletion", function()
	helpers.it("asks a critical confirmation naming the profile", function()
		run({ state = state_with() }, function(world)
			world.choice = "t:common.cancel"
			helpers.assert_eq(delete(world), false)
			helpers.assert_eq(world.dialogs, { { "Delete Own?", "t:menu.profiles.delete_confirm_body",
				"t:button.delete", "t:common.cancel", "critical" } })
			helpers.assert_eq(world.journal, {})
		end)
	end)

	helpers.it("treats a failing dialog as a refusal", function()
		run({ state = state_with(), dialog_throws = true }, function(world)
			helpers.assert_eq(delete(world), false)
			helpers.assert_eq(world.journal, {})
		end)
	end)

	helpers.it("publishes, persists, refreshes and releases in order", function()
		run({ state = state_with() }, function(world)
			helpers.assert_eq(delete(world), true)
			helpers.assert_eq(world.journal, { "shortcut:u1:nil:nil", "set_user_profiles:1",
				"lease_publish", "save_prefs", "update_menu", "lease_commit" })
			helpers.assert_eq(world.state.llm_user_profiles, { { id = "u2", label = "Two" } })
			helpers.assert_eq(world.messages("info"), { "User profile 'u1' deleted transactionally." })
			helpers.assert_eq(world.manager.scope_idle(), true)
		end)
	end)

	helpers.it("falls back to basic first and commits the deferred intent last", function()
		run({ state = state_with("u1") }, function(world)
			select_plan(world, 1)
			helpers.assert_eq(delete(world), true)
			helpers.assert_eq(world.journal, { "shortcut:u1:nil:nil", "set_llm_profile:basic",
				"set_user_profiles:1", "lease_publish", "save_prefs", "update_menu", "lease_commit",
				"intent_commit" })
			helpers.assert_eq(world.options_seen[1],
				{ persist = false, update_menu = false, defer_intent = true, skip_delete_recovery = true })
		end)
	end)

	helpers.it("rejects a fallback that gives no usable intent lease and restores the choice", function()
		for _, lease in ipairs({ "none", {}, { commit = function() end }, { cancel = function() end } }) do
			run({ state = state_with("u1") }, function(world)
				world.plan.set_llm_profile = { function(pid)
					world.state.llm_active_profile = pid
					return true, lease ~= "none" and lease or nil
				end }
				helpers.assert_eq(delete(world), false)
				helpers.assert_eq(world.state.llm_active_profile, "u1")
				helpers.assert_eq(#world.state.llm_user_profiles, 2)
				helpers.assert_contains(world.messages("error")[1],
					"Profile deletion failed at 'active-profile intent lease'")
			end)
		end
	end)

	helpers.it("restores nothing that was not acquired when the fallback itself refuses", function()
		run({ state = state_with("u1") }, function(world)
			world.plan.set_llm_profile = { "false" }
			helpers.assert_eq(delete(world), false)
			helpers.assert_eq(world.journal, { "shortcut:u1:nil:nil", "set_llm_profile:basic",
				"lease_restore", "lease_restore", "lease_finish_rollback" })
			helpers.assert_contains(world.messages("error")[2], "'active-profile fallback'")
		end)
	end)

	helpers.it("restores every boundary it touched after a failure at each step", function()
			local cases = {
			{ plan = { set_user_profiles = { "false" } }, boundary = "runtime registry", journal = {
				"shortcut:u1:nil:nil", "set_user_profiles:1",
				"set_user_profiles:2", "lease_restore", "set_user_profiles:2", "lease_restore", "lease_finish_rollback" } },
			{ plan = { lease_publish = { "false" } }, boundary = "shortcut preference", journal = {
				"shortcut:u1:nil:nil", "set_user_profiles:1", "lease_publish",
				"set_user_profiles:2", "lease_restore", "set_user_profiles:2", "lease_restore", "lease_finish_rollback" } },
			{ plan = { save_prefs = { "false" } }, boundary = "preferences", journal = {
				"shortcut:u1:nil:nil", "set_user_profiles:1", "lease_publish", "save_prefs",
				"set_user_profiles:2", "lease_restore", "save_prefs", "set_user_profiles:2", "lease_restore",
				"lease_finish_rollback" } },
			{ plan = { update_menu = { "false" } }, boundary = "menu", journal = {
				"shortcut:u1:nil:nil", "set_user_profiles:1", "lease_publish", "save_prefs", "update_menu",
				"set_user_profiles:2", "lease_restore", "save_prefs", "set_user_profiles:2", "lease_restore",
				"update_menu", "lease_finish_rollback" } },
			{ plan = { lease_commit = { "false" } }, boundary = "shortcut release", journal = {
				"shortcut:u1:nil:nil", "set_user_profiles:1", "lease_publish", "save_prefs", "update_menu",
				"lease_commit", "set_user_profiles:2", "lease_restore", "save_prefs", "set_user_profiles:2",
				"lease_restore", "update_menu", "lease_finish_rollback" } },
		}
		for _, case in ipairs(cases) do
			for _, mode in ipairs({ "false", "throw" }) do
				run({ state = state_with() }, function(world)
					local original = world.state.llm_user_profiles
					for name, plan in pairs(case.plan) do
						world.plan[name] = { mode == "throw" and "throw" or plan[1] }
					end
					helpers.assert_eq(delete(world), false, case.boundary)
					helpers.assert_eq(world.journal, case.journal, case.boundary .. " " .. mode)
					helpers.assert_true(world.state.llm_user_profiles == original)
					helpers.assert_eq(world.state.llm_active_profile, "basic")
					helpers.assert_eq(pending_message(world), nil)
					helpers.assert_eq(world.manager.scope_idle(), true)
				end)
			end
		end
	end)

	helpers.it("cancels the intent and restores the active profile twice", function()
		run({ state = state_with("u1") }, function(world)
			select_plan(world, 3)
			world.plan.save_prefs = { "false" }
			helpers.assert_eq(delete(world), false)
			helpers.assert_eq(world.journal, { "shortcut:u1:nil:nil", "set_llm_profile:basic",
				"set_user_profiles:1", "lease_publish", "save_prefs",
				"intent_cancel", "set_user_profiles:2", "lease_restore", "set_llm_profile:u1", "save_prefs",
				"set_user_profiles:2", "lease_restore", "set_llm_profile:u1", "lease_finish_rollback" })
			local restore = { persist = false, update_menu = false, record_intent = false, skip_delete_recovery = true }
			helpers.assert_eq(world.options_seen[2], restore)
			helpers.assert_eq(world.options_seen[3], restore)
			helpers.assert_eq(world.state.llm_active_profile, "u1")
		end)
	end)

	helpers.it("names every boundary it still owes and retries it before anything else", function()
		for _, case in ipairs({
			{ plan = "set_user_profiles", modes = { "ok", "false" }, owed = "runtime registry" },
			{ plan = "set_user_profiles", modes = { "ok", "ok", "false" }, owed = "runtime registry reassertion" },
			{ plan = "lease_restore", modes = { "false" }, owed = "shortcut owner" },
			{ plan = "lease_restore", modes = { "ok", "false" }, owed = "shortcut reassertion" },
			{ plan = "save_prefs", modes = { "false", "false" }, owed = "preferences", first = true },
			{ plan = "lease_finish_rollback", modes = { "false" }, owed = "shortcut fence" },
			{ plan = "update_menu", modes = { "false", "false" }, owed = "menu", menu = true },
			{ plan = "update_menu", modes = { "false", "throw" }, owed = "menu", menu = true },
		}) do
			run({ state = state_with() }, function(world)
				if not case.first and not case.menu then world.plan.save_prefs = { "false" } end
				world.plan[case.plan] = case.modes
				helpers.assert_eq(delete(world), false, case.owed)
				helpers.assert_eq(pending_message(world),
					"Profile deletion rollback remains pending at: " .. case.owed .. ".")
				helpers.assert_eq(world.manager.scope_idle(), false, case.owed)
				world.journal = {}
				helpers.assert_eq(world.deps.settle_profile_delete_recovery(), true)
				helpers.assert_eq(world.messages("warn"), { "Retrying retained profile deletion rollback." })
				helpers.assert_eq(world.journal[#world.journal], "lease_finish_rollback")
				helpers.assert_eq(world.manager.scope_idle(), true)
			end)
		end
	end)

	helpers.it("names an active profile and intent it could not restore", function()
		for _, case in ipairs({
			{ selects = 1, refusals = { "false", "ok" }, owed = "active profile" },
			{ selects = 2, refusals = { "ok", "false" }, owed = "active profile reassertion" },
			{ selects = 3, intent = true, owed = "profile intent" },
		}) do
			run({ state = state_with("u1") }, function(world)
				select_plan(world, 1)
				for index, mode in ipairs(case.refusals or { "ok", "ok" }) do
					world.plan.set_llm_profile[index + 1] = mode == "ok" and leasing(world) or mode
				end
				world.plan.save_prefs = { "false" }
				if case.intent then world.plan.intent_cancel = { "false" } end
				helpers.assert_eq(delete(world), false)
				helpers.assert_eq(pending_message(world),
					"Profile deletion rollback remains pending at: " .. case.owed .. ".")
				world.journal = {}
				select_plan(world, 2)
				helpers.assert_eq(world.deps.settle_profile_delete_recovery(), true)
				helpers.assert_eq(world.journal[1] == "intent_cancel", case.intent == true)
			end)
		end
	end)

	helpers.it("joins several owed boundaries in order", function()
		run({ state = state_with() }, function(world)
			world.plan.save_prefs = { "false", "false" }
			world.plan.lease_restore = { "false", "false" }
			delete(world)
			helpers.assert_eq(pending_message(world),
				"Profile deletion rollback remains pending at: shortcut owner, preferences, shortcut reassertion.")
		end)
	end)

	helpers.it("refuses a second deletion while the first rollback is owed", function()
		run({ state = state_with() }, function(world)
			world.plan.save_prefs = { "false" }
			world.plan.lease_finish_rollback = { "false", "false" }
			delete(world)
			local row = world.child("Two", DELETE)
			world.journal = {}
			helpers.assert_eq(row.action(), false)
			helpers.assert_eq(#world.dialogs, 1, "the gate refuses before asking")
		end)
	end)

	helpers.it("refuses an incomplete shortcut lease before any other effect", function()
		local function whole()
			return { publish = function() end, commit = function() end, restore = function() end,
				finish_rollback = function() end }
		end
		local leases = { function() error("no lease") end, function() return "lease" end }
		for _, method in ipairs({ "publish", "commit", "restore", "finish_rollback" }) do
			leases[#leases + 1] = function()
				local lease = whole()
				lease[method] = nil
				return lease
			end
		end
		for _, lease in ipairs(leases) do
			run({ state = state_with() }, function(world)
				world.plan.shortcut_lease = { lease }
				helpers.assert_eq(delete(world), false)
				helpers.assert_eq(world.journal, { "shortcut:u1:nil:nil" })
				helpers.assert_contains(world.messages("error")[1],
					"Profile deletion could not acquire the exact shortcut lease: ")
				helpers.assert_eq(#world.state.llm_user_profiles, 2)
			end)
		end
	end)

	helpers.it("refuses a confirmed deletion whose other owners are unsettled", function()
		for _, key in ipairs({ "settle_profile_candidate_recovery", "settle_profile_edit_recovery",
			"settle_llm_switcher_recovery" }) do
			run({ state = state_with() }, function(world)
				local action = world.child("Own", DELETE).action
				local calls = 0
				world.deps[key] = function()
					calls = calls + 1
					return calls == 1
				end
				helpers.assert_eq(action(), false, key)
				helpers.assert_eq(world.journal, {}, key)
			end)
		end
	end)

	helpers.it("deletes nothing once the profile or registry disappeared during the dialog", function()
		for _, case in ipairs({ "gone", "no_registry" }) do
			run({ state = state_with() }, function(world)
				local action = world.child("Own", DELETE).action
				package.loaded["core.ui.engine.dialog_util"].block_alert = function()
					if case == "gone" then world.state.llm_user_profiles = { { id = "u2" }, "stray" }
					else world.state.llm_user_profiles = nil end
					return "t:button.delete"
				end
				helpers.assert_eq(action(), false, case)
				helpers.assert_eq(world.journal, {})
			end)
		end
	end)
end)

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

helpers.describe("edit transaction rollback", function()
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
