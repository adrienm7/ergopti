--- tests/unit/ai/engine/ollama/test_local_model_offer_flow.lua

--- ==============================================================================
--- MODULE: Local Model Offer Flow Tests
--- DESCRIPTION:
--- The dialog, the automatic notification and the download outcome of
--- ai/engine/ollama/local_model_offer.lua: what is shown, what is posted once,
--- when a notification may be posted again and which outcome is logged.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.local_model_offer_fixture")

local MODEL = "qwen2.5:7b"
local AUTO = { automatic = true }

helpers.describe("Local model dialog", function()
	helpers.it("names the model with a Download and a Cancel button, and downloads on Download", function()
		Fixture.run(function(Offer, world)
			helpers.assert_eq(Offer.offer(MODEL), true)
			helpers.assert_eq(world.dialogs[1], { "llm.local_model.missing_title",
				"llm.local_model.missing_body:" .. MODEL, "menu.llm.btn_download", "common.cancel", "warning" })
			helpers.assert_eq(#world.installs, 1)
			helpers.assert_eq(world.installs[1].model, MODEL)
		end)
	end)

	helpers.it("counts a declined dialog as offered and downloads nothing", function()
		Fixture.run(function(Offer, world)
			world.choice = "common.cancel"
			helpers.assert_eq(Offer.offer(MODEL), true)
			helpers.assert_eq(#world.installs, 0)
			helpers.assert_true(world.logged("info", "declined"))
		end)
	end)

	helpers.it("falls back to a tooltip when the dialog cannot be shown", function()
		Fixture.run(function(Offer, world)
			world.on_dialog = function() error("no window server") end
			helpers.assert_eq(Offer.offer(MODEL), false)
			helpers.assert_eq(world.tooltips, { { "llm.local_model.missing_notice:" .. MODEL, true, true } })
			helpers.assert_true(world.logged("error", "could not be shown"))
			world.on_dialog = nil
			helpers.assert_eq(Offer.offer(MODEL), true, "a failed dialog is no longer open")
		end)
	end)

	helpers.it("asks nothing more while its dialog is open, then asks again", function()
		Fixture.run(function(Offer, world)
			local nested
			world.on_dialog = function()
				world.on_dialog = nil
				nested = Offer.offer("llama3")
			end
			helpers.assert_true(Offer.offer(MODEL))
			helpers.assert_eq(nested, false)
			helpers.assert_eq(#world.dialogs, 1)
			helpers.assert_true(world.logged("info", "its dialog is already open"))
			helpers.assert_true(Offer.offer(MODEL))
			helpers.assert_eq(#world.dialogs, 2)
		end)
	end)

	helpers.it("keeps a successor's dialog marked open when a reset predecessor's one returns", function()
		Fixture.run(function(Offer, world)
			world.on_dialog = function() coroutine.yield() end
			local first = coroutine.create(function() return Offer.offer(MODEL) end)
			assert(coroutine.resume(first))
			Offer.reset()
			Offer.set_installer(world.installer)
			local second = coroutine.create(function() return Offer.offer("llama3") end)
			assert(coroutine.resume(second))
			local resumed, offered = coroutine.resume(first)
			helpers.assert_true(resumed, tostring(offered))
			helpers.assert_eq(offered, false, "the reset consent is expired")
			world.on_dialog = nil
			helpers.assert_eq(Offer.offer("mistral"), false, "the successor's dialog is still open")
			helpers.assert_eq(#world.dialogs, 2)
			assert(coroutine.resume(second))
		end)
	end)

	for _, model in ipairs({ "", 7 }) do
		helpers.it("requires a model name, not " .. type(model) .. " '" .. tostring(model) .. "'", function()
			Fixture.run(function(Offer)
				for _, call in ipairs({ "offer", "install" }) do
					local ok, err = pcall(Offer[call], model)
					helpers.assert_eq(ok, false)
					helpers.assert_contains(tostring(err), "local_model_offer." .. call .. ": a model name is required")
				end
			end)
		end)
	end
end)

helpers.describe("Local model automatic notification", function()
	helpers.it("posts one warning per endpoint and model, never a dialog", function()
		Fixture.run(function(Offer, world)
			helpers.assert_eq(Offer.offer(MODEL, AUTO), true)
			local notice = world.notices[1]
			helpers.assert_eq({ notice.title, notice.body, notice.level },
				{ "llm.local_model.missing_title", "llm.local_model.missing_click:" .. MODEL, "warning" })
			helpers.assert_eq(Offer.offer(MODEL, AUTO), false)
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(Offer.offer("llama3", AUTO), true)
			world.origin = "http://127.0.0.1:11999"
			helpers.assert_eq(Offer.offer(MODEL, AUTO), true)
			helpers.assert_eq(#world.notices, 3)
			helpers.assert_eq(#world.dialogs, 0)
		end)
	end)

	helpers.it("posts again once the first notification's owner is retired", function()
		Fixture.run(function(Offer, world)
			Offer.offer(MODEL, AUTO)
			Offer.set_installer(world.installer)
			helpers.assert_eq(Offer.offer(MODEL, AUTO), true)
			helpers.assert_eq(#world.notices, 2)
		end)
	end)

	helpers.it("opens the dialog once from the notification's click", function()
		Fixture.run(function(Offer, world)
			Offer.offer(MODEL, AUTO)
			helpers.assert_true(world.notices[1].on_click())
			helpers.assert_eq(world.notices[1].on_click(), false)
			helpers.assert_eq(#world.dialogs, 1)
			helpers.assert_eq(#world.installs, 1)
		end)
	end)

	helpers.it("opens nothing from a notification whose owner was retired", function()
		Fixture.run(function(Offer, world)
			Offer.offer(MODEL, AUTO)
			Offer.set_installer(world.installer)
			helpers.assert_eq(world.notices[1].on_click(), false)
			helpers.assert_eq(#world.dialogs, 0)
			helpers.assert_true(world.logged("warn", "offer expired"))
		end)
	end)

	helpers.it("holds a click delivered while posting until the notification is admitted", function()
		Fixture.run(function(Offer, world)
			local early, dialogs_while_posting
			world.on_notify = function(on_click)
				early = on_click()
				dialogs_while_posting = #world.dialogs
			end
			helpers.assert_eq(Offer.offer(MODEL, AUTO), true)
			helpers.assert_eq(early, false)
			helpers.assert_eq(dialogs_while_posting, 0)
			helpers.assert_eq(#world.dialogs, 1)
		end)
	end)

	for _, mode in ipairs({ "notify_refuses", "notify_raises" }) do
		helpers.it("forgets a notification that " .. mode, function()
			Fixture.run(function(Offer, world)
				world[mode] = true
				world.on_notify = function(on_click) on_click() end
				helpers.assert_eq(Offer.offer(MODEL, AUTO), false)
				helpers.assert_true(world.logged("error", "was not posted"))
				helpers.assert_eq(world.notices[1].on_click(), false, "a refused notification cannot be clicked")
				helpers.assert_eq(#world.dialogs, 0)
				world[mode], world.on_notify = nil, nil
				helpers.assert_eq(Offer.offer(MODEL, AUTO), true, "the next failure still tells the user")
			end)
		end)
	end
end)

helpers.describe("Local model download outcome", function()
	helpers.it("forgets the model inventory and the notification after a successful download", function()
		Fixture.run(function(Offer, world)
			Offer.offer(MODEL, AUTO)
			helpers.assert_true(Offer.install(MODEL))
			helpers.assert_true(world.logged("start", MODEL))
			helpers.assert_true(world.installs[1].is_current())
			world.installs[1].on_done(true)
			helpers.assert_eq(world.forgotten, 1)
			helpers.assert_true(world.logged("success", "Local model '" .. MODEL .. "' downloaded."))
			helpers.assert_eq(Offer.offer(MODEL, AUTO), true, "a later absence is news again")
		end)
	end)

	helpers.it("logs why a download failed, keeps the notification and settles once", function()
		Fixture.run(function(Offer, world)
			Offer.offer(MODEL, AUTO)
			Offer.install(MODEL)
			world.installs[1].on_done(false, "disk_full")
			helpers.assert_true(world.logged("warn", "was not downloaded (disk_full)."))
			helpers.assert_eq(Offer.offer(MODEL, AUTO), false)
			world.installs[1].on_done(true)
			helpers.assert_eq(world.forgotten, 1, "a second settlement is ignored")
			helpers.assert_eq(world.logged("success", MODEL), false)
		end)
	end)

	helpers.it("publishes the first outcome delivered before the download was accepted", function()
		Fixture.run(function(Offer, world)
			local forgotten_before_accept
			world.on_install = function(on_done)
				on_done(false, "first")
				on_done(true)
				forgotten_before_accept = world.forgotten
				return true
			end
			helpers.assert_true(Offer.install(MODEL))
			helpers.assert_eq(forgotten_before_accept, 0)
			helpers.assert_eq(world.forgotten, 1)
			helpers.assert_true(world.logged("warn", "was not downloaded (first)."))
			helpers.assert_eq(world.logged("success", MODEL), false)
		end)
	end)

	for _, case in ipairs({
		{ "refuses", function(on_done) on_done(true); return false end },
		{ "answers a truthy non-true", function() return "queued" end },
		{ "raises", function() error("manager gone") end },
	}) do
		helpers.it("reports a refusal and publishes nothing when the installer " .. case[1], function()
			Fixture.run(function(Offer, world)
				world.on_install = case[2]
				helpers.assert_eq(Offer.install(MODEL), false)
				helpers.assert_true(world.logged("error", "was refused"))
				world.installs[1].on_done(true)
				helpers.assert_eq(world.forgotten, 0)
			end)
		end)
	end
end)

helpers.describe("Local model download without a current owner or installer", function()
	helpers.it("publishes nothing for an owner retired while the download ran", function()
		Fixture.run(function(Offer, world)
			Offer.install(MODEL)
			world.origin = "http://127.0.0.1:11999"
			helpers.assert_eq(world.installs[1].is_current(), false)
			world.installs[1].on_done(true)
			helpers.assert_eq(world.forgotten, 0)
			helpers.assert_eq(world.logged("success", MODEL), false)
		end)
	end)

	helpers.it("keeps the notification when forgetting the inventory retires the owner", function()
		Fixture.run(function(Offer, world)
			Offer.offer(MODEL, AUTO)
			Offer.install(MODEL)
			world.on_forget = function() Offer.set_installer(world.installer) end
			world.installs[1].on_done(true)
			helpers.assert_eq(world.logged("success", MODEL), false)
		end)
	end)

	helpers.it("downloads through an API that keeps no model inventory", function()
		Fixture.run(function(Offer, world)
			world.api.forget_local_models = nil
			Offer.install(MODEL)
			world.installs[1].on_done(true)
			helpers.assert_true(world.logged("success", MODEL))
		end)
	end)

	helpers.it("says how to get the model when no installer is registered", function()
		Fixture.run(function(Offer, world)
			Offer.set_installer(nil)
			helpers.assert_eq(Offer.install(MODEL), false)
			helpers.assert_eq(world.tooltips, { { "llm.local_model.missing_notice:" .. MODEL, true, true } })
			helpers.assert_true(world.logged("error", "no installer is registered"))
		end)
	end)

	for _, case in ipairs({
		{ "refuses", { show = function() return false end } },
		{ "raises", { show = function() error("no canvas") end } },
		{ "has no show", {} },
		{ "is not a module", true },
	}) do
		helpers.it("warns when the tooltip " .. case[1], function()
			Fixture.run(function(Offer, world)
				package.loaded["core.ui.ui.tooltip"] = case[2]
				Offer.set_installer(nil)
				helpers.assert_eq(Offer.install(MODEL), false)
				helpers.assert_true(world.logged("warn", "notice was not shown"))
			end)
		end)
	end

	helpers.it("does not warn about a tooltip that was shown", function()
		Fixture.run(function(Offer, world)
			Offer.set_installer(nil)
			Offer.install(MODEL)
			helpers.assert_eq(world.logged("warn", "notice was not shown"), false)
		end)
	end)

	helpers.it("accepts only a function or nil as installer and logs which happened", function()
		Fixture.run(function(Offer, world)
			local ok, err = pcall(Offer.set_installer, "manager")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "a function or nil is required")
			Offer.set_installer(nil)
			helpers.assert_true(world.logged("debug", "installer cleared"))
			helpers.assert_true(world.logged("debug", "installer registered"))
		end)
	end)
end)

helpers.describe("Local model missing reason", function()
	helpers.it("is the transport's missing-model reason with a named model", function()
		Fixture.run(function(Offer, world)
			helpers.assert_eq(Offer.is_missing("model_missing", { model = MODEL }), true)
			helpers.assert_eq(Offer.is_missing("timeout", { model = MODEL }), false)
			helpers.assert_eq(Offer.is_missing("model_missing", { model = "" }), false)
			helpers.assert_eq(Offer.is_missing("model_missing", { model = 7 }), false)
			helpers.assert_eq(Offer.is_missing("model_missing", {}), false)
			helpers.assert_eq(Offer.is_missing("model_missing", nil), false)
			world.api.MODEL_MISSING = nil
			helpers.assert_eq(Offer.is_missing(nil, { model = MODEL }), false)
		end)
	end)
end)
