--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_physical_admission.lua

--- ==============================================================================
--- MODULE: Physical Shortcut Admission
--- DESCRIPTION:
--- A press of a physical-key shortcut runs only while the same layer, the same
--- configuration on screen and on disk, and the same action catalogue still
--- stand. A change seen at any proof refuses the press at once, without asking
--- the remaining ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local SLOT = "physical_ctrl_KeyJ"

local function context(ctx)
	ctx.paused_answer, ctx.inhibited_answer = false, false
	return {
		paused = function()
			ctx.hook("paused")
			return ctx.paused_answer
		end,
		inhibited = function()
			ctx.hook("inhibited")
			return ctx.inhibited_answer
		end,
	}
end

--- Starts the layer with one physical slot and the ★ gates configured.
local function armed(scenario, options)
	options = options or { store = { [SLOT] = "copy" } }
	desk.run(options, function(subject, ctx)
		subject.configure_star_slot(context(ctx))
		helpers.assert_eq(subject.start(), true)
		ctx.consulted, ctx.on = {}, {}
		scenario(subject, ctx, ctx.physical)
	end)
end

local PROOFS = { "capture_parameters", "config_path", "capture_source", "capture_disk", "snapshot",
	"disk_guard", "paused", "inhibited" }





-- =================================
-- =================================
-- ======= 1/ A proven press =======
-- =================================
-- =================================

helpers.describe("physical shortcut admission: a proven press", function()
	helpers.it("runs the action under the slot's binding, with every proof taken", function()
		armed(function(_, ctx, spec)
			local admitted, receipt = spec.admitted()
			helpers.assert_eq(admitted, true)
			for _, proof in ipairs(PROOFS) do
				helpers.assert_true(table.concat(ctx.consulted, ","):find(proof, 1, true) ~= nil, proof)
			end
			helpers.assert_eq(ctx.source_path, "keyboard-fixture-config")
			helpers.assert_eq(spec.execute(SLOT, "copy", receipt), true)
			helpers.assert_eq(ctx.executed, { { "copy", "keyboard__" .. SLOT } })
			helpers.assert_eq(ctx.callback_labels, { "Physical configurable shortcut" })
		end)
	end)

	helpers.it("keeps the captured proofs for the second look of one press", function()
		armed(function(_, ctx, spec)
			local _, receipt = spec.admitted()
			ctx.consulted = {}
			helpers.assert_eq(spec.admitted(receipt), true)
			local seen = table.concat(ctx.consulted, ",")
			for _, proof in ipairs({ "capture_parameters", "capture_source", "capture_disk" }) do
				helpers.assert_true(seen:find(proof, 1, true) == nil, "captured once: " .. proof)
			end
		end)
	end)

	helpers.it("answers not handled when the action refuses, changed or raises", function()
		armed(function(_, ctx, spec)
			local _, receipt = spec.admitted()
			helpers.assert_eq(spec.execute(SLOT, "paste", receipt), false, "another action than assigned")
			helpers.assert_eq(spec.execute("physical_ctrl_KeyK", "copy", receipt), false)
			helpers.assert_eq(#ctx.executed, 0)
			ctx.execute_answer = false
			helpers.assert_eq(spec.execute(SLOT, "copy", receipt), false)
			ctx.execute_answer, ctx.execute_raises = true, true
			helpers.assert_eq(spec.execute(SLOT, "copy", receipt), false)
		end)
	end)

	helpers.it("leaves an AI action unarmed while the AI is off", function()
		armed(function(_, ctx, spec)
			helpers.assert_eq(spec.assignments[SLOT], "llm_generate_prediction")
			helpers.assert_eq(spec.action(SLOT), "llm_generate_prediction")
			ctx.ai.on = false
			helpers.assert_nil(spec.action(SLOT))
		end, { store = { [SLOT] = "llm_generate_prediction" } })
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Refusals =======
-- ===========================
-- ===========================

local function refused(label, arrange, options)
	helpers.it(label, function()
		armed(function(subject, ctx, spec)
			arrange(subject, ctx)
			helpers.assert_eq(spec.admitted(), false)
		end, options)
	end)
end

helpers.describe("physical shortcut admission: refused", function()
	refused("once the layer stops", function(subject) subject.stop() end)
	refused("once the layer pauses", function(subject) subject.pause() end)
	refused("where physical delivery is unavailable", function(subject)
		subject.physical_delivery_available = function() return false end
	end)
	refused("without a parameter proof in the catalogue", function() end,
		{ store = { [SLOT] = "copy" }, no_parameter_guard = true })
	refused("when the parameters moved", function(_, ctx) ctx.parameters_answer = false end)
	refused("when the parameter proof raises", function(_, ctx)
		ctx.on.parameters = function() error("parameters broke") end
	end)
	refused("when the loaded source moved", function(_, ctx) ctx.source_answer = false end)
	refused("when the source proof raises", function(_, ctx)
		ctx.on.source_guard = function() error("source broke") end
	end)
	refused("without a source proof", function()
		require("settings.engine.preferences.preferences").capture_source_delivery_guard = nil
	end)
	refused("without a disk agreement proof", function()
		require("settings.engine.preferences.preferences").capture_disk_agreement_guard = nil
	end)
	refused("when the disk no longer agrees", function(_, ctx) ctx.disk_answer = false end)
	refused("when the disk proof raises", function(_, ctx)
		ctx.on.disk_guard = function() error("disk broke") end
	end)
	refused("without a loaded source", function(_, ctx) ctx.snapshot = nil end)
	refused("when the loaded source is an error", function(_, ctx)
		ctx.snapshot = { status = "error", content = "x" }
	end)
	refused("when the loaded source has no text", function(_, ctx) ctx.snapshot = { status = "ok" } end)
	refused("while the script is paused", function(_, ctx) ctx.paused_answer = nil end)
	refused("while input is inhibited", function(_, ctx) ctx.inhibited_answer = true end)

	helpers.it("refuses the second look once the source text changed", function()
		armed(function(_, ctx, spec)
			local _, receipt = spec.admitted()
			ctx.snapshot = { status = "ok", content = "source-2" }
			helpers.assert_eq(spec.admitted(receipt), false)
		end)
	end)

	helpers.it("refuses a receipt of an earlier configuration or catalogue", function()
		armed(function(subject, ctx, spec)
			local _, receipt = spec.admitted()
			subject.configure_star_slot(context(ctx))
			helpers.assert_eq(spec.admitted(receipt), false)
			helpers.assert_eq(spec.execute(SLOT, "copy", receipt), false)
			helpers.assert_eq(#ctx.executed, 0)
		end)
	end)

	helpers.it("refuses a receipt from before a stop and restart", function()
		armed(function(subject, ctx, spec)
			local _, receipt = spec.admitted()
			subject.stop()
			subject.start()
			helpers.assert_eq(ctx.physical.admitted(receipt), false)
			helpers.assert_eq(ctx.physical.admitted(), true)
			helpers.assert_eq(spec.admitted(7), false)
		end)
	end)
end)





-- ===========================================
-- ===========================================
-- ======= 3/ Withdrawn between proofs =======
-- ===========================================
-- ===========================================

helpers.describe("physical shortcut admission: withdrawn between two proofs", function()
	-- The proofs in the order one press takes them.
	local order = { "capture_parameters", "parameters", "config_path", "parameters", "capture_source",
		"parameters", "source_guard", "parameters", "capture_disk", "snapshot" }

	-- A proof can still finish the one step it belongs to.
	local same_step = { capture_disk = { "snapshot" }, source_guard = { "parameters" } }

	for _, port in ipairs({ "capture_parameters", "config_path", "capture_source", "capture_disk",
		"snapshot", "disk_guard", "paused", "inhibited", "parameters", "source_guard" }) do
		helpers.it("asks nothing further once " .. port .. " saw the layer pause", function()
			armed(function(subject, ctx, spec)
				local after
				ctx.on[port] = function()
					ctx.on[port] = nil
					subject.pause()
					after = #ctx.consulted
				end
				helpers.assert_eq(spec.admitted(), false)
				local later = {}
				for index = after + 1, #ctx.consulted do
					local name = ctx.consulted[index]
					-- The pause itself releases the native owners.
					if name ~= "unbind" and name ~= "set_enabled" then later[#later + 1] = name end
				end
				helpers.assert_eq(later, same_step[port] or {}, "no further proof after " .. port)
			end)
		end)
	end

	helpers.it("takes the proofs in the order that ends on the disk and the gates", function()
		armed(function(_, ctx, spec)
			spec.admitted()
			local filtered = {}
			for _, name in ipairs(ctx.consulted) do
				if #filtered < #order then filtered[#filtered + 1] = name end
			end
			helpers.assert_eq(filtered[1], "capture_parameters")
			helpers.assert_eq(ctx.consulted[#ctx.consulted], "parameters", "the last word is a fresh check")
		end)
	end)

	helpers.it("does not run an action withdrawn by the callback wrapper", function()
		armed(function(subject, ctx, spec)
			local _, receipt = spec.admitted()
			local Logger = require("core.logger.engine.logger")
			local wrapped = Logger.callback
			Logger.callback = function(tag, label, fn)
				subject.pause()
				return wrapped(tag, label, fn)
			end
			helpers.assert_eq(spec.execute(SLOT, "copy", receipt), false)
			Logger.callback = wrapped
			helpers.assert_eq(#ctx.executed, 0)
		end)
	end)
end)

return true
