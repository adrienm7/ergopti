--- hotstrings/tests/macos/unit/ui/menu/test_custom_menu_scope.lua

--- ==============================================================================
--- MODULE: Personal Hotstrings Menu — Category Scopes
--- DESCRIPTION:
--- « Enable all », « disable all » and the « all sections » checkbox: one
--- acknowledged transaction over gates, sections and external modules, whose
--- refusal leaves every saved choice and module as it was.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.custom")

--- A module owner holding one acknowledged boolean.
local function module_owner(enabled)
	local owner = { enabled = enabled, sets = {} }
	function owner.is_enabled() return owner.enabled end
	function owner.set_enabled(value)
		owner.sets[#owner.sets + 1] = value
		if owner.refuse then return false end
		if not owner.ignore then owner.enabled = value end
		return true
	end
	return owner
end

local function world(w, module_enabled)
	w.group("alpha", { { name = "one" }, { name = "info", is_module_placeholder = true },
		{ name = "other", is_module_placeholder = true } })
	w.group("beta", { { name = "info", is_module_placeholder = true }, { name = "two" } })
	w.ctx.module_sections = { alpha = { info = "personal_info" }, beta = { info = { mod_id = "personal_info" } } }
	w.ctx.personal_info = module_owner(module_enabled ~= false)
	w.ctx.state.personal_info = "saved"
	w.ctx.state.hotstrings = { alpha = "was" }
end

local function scope(w, names, enabled, ...)
	return w.custom().category_scope_fn(w.ctx, names, enabled, ...)()
end

local function assert_restored(w, label)
	helpers.assert_eq(w.ctx.state.hotstrings, { alpha = "was" }, label)
	helpers.assert_eq(w.ctx.state.personal_info, "saved", label)
	helpers.assert_eq(w.ctx.personal_info.enabled, true, label)
	helpers.assert_eq(w.desk.redraws, 0, label)
end

local function all_on(w, names) return w.custom().all_sections_on(w.ctx, names) end

helpers.describe("personal hotstrings menu: category transaction", function()
	helpers.it("switches gates, sections and each external module once", function()
		World.run(function(w)
			world(w)
			helpers.assert_eq(scope(w, { "alpha", "beta" }, false), true)
			helpers.assert_eq(w.ctx.personal_info.sets, { false }, "one owner, one write")
			helpers.assert_eq(w.ctx.state.personal_info, false)
			helpers.assert_eq(w.ctx.state.hotstrings, { alpha = false, beta = false })
			helpers.assert_eq(w.km.is_section_enabled("beta", "two"), false)
			helpers.assert_eq({ w.desk.saves, w.desk.redraws }, { 1, 1 })
			helpers.assert_eq(scope(w, { "alpha", "beta" }, true), true)
			helpers.assert_eq(w.ctx.personal_info.sets, { false, true })
		end)
	end)

	helpers.it("leaves a module already in the target state unwritten", function()
		World.run(function(w)
			world(w)
			helpers.assert_eq(scope(w, { "alpha" }, true), true)
			helpers.assert_eq(w.ctx.personal_info.sets, {})
		end)
	end)

	helpers.it("passes the sections another submenu owns to the engine", function()
		World.run(function(w)
			world(w)
			helpers.assert_eq(scope(w, { "alpha" }, false, nil, { alpha = { one = true } }), true)
			helpers.assert_eq(w.km.is_section_enabled("alpha", "one"), true)
		end)
	end)

	helpers.it("restores every choice when the save refuses", function()
		World.run(function(w)
			world(w)
			w.desk.save_answer = false
			helpers.assert_eq(scope(w, { "alpha", "beta" }, false), false)
			assert_restored(w, "refused save")
			helpers.assert_eq(w.ctx.personal_info.sets, { false, true })
		end)
	end)

	helpers.it("restores nothing it never wrote when the engine refuses first", function()
		World.run(function(w)
			world(w)
			w.km.refuse.set_category_scope_enabled = true
			helpers.assert_eq(scope(w, { "alpha" }, false), false)
			assert_restored(w, "refused engine")
			helpers.assert_eq(w.ctx.personal_info.sets, {})
		end)
	end)

	helpers.it("refuses when a module owner refuses or does not take the value", function()
		for _, field in ipairs({ "refuse", "ignore" }) do
			World.run(function(w)
				world(w)
				w.ctx.personal_info[field] = true
				helpers.assert_eq(scope(w, { "alpha" }, false), false, field)
				assert_restored(w, field)
				helpers.assert_eq(w.desk.saves, 0, field)
			end)
		end
	end)
end)

helpers.describe("personal hotstrings menu: scope admission", function()
	helpers.it("refuses before any write when a module cannot be captured", function()
		local broken = {
			["unknown module"] = function(w) w.ctx.module_sections.alpha.other = "unknown" end,
			["no owner"] = function(w) w.ctx.personal_info = nil end,
			["no writer"] = function(w) w.ctx.personal_info.set_enabled = nil end,
			["no reader"] = function(w) w.ctx.personal_info.is_enabled = nil end,
			["not boolean"] = function(w) w.ctx.personal_info.enabled = "yes" end,
		}
		for label, breaks in pairs(broken) do
			World.run(function(w)
				world(w)
				breaks(w)
				helpers.assert_eq(scope(w, { "alpha" }, false), false, label)
				helpers.assert_eq(w.km.count("set_category_scope_enabled"), 0, label)
				helpers.assert_eq(w.ctx.state.hotstrings, { alpha = "was" }, label)
			end)
		end
	end)

	helpers.it("refuses without the engine writer or the owner's admission", function()
		World.run(function(w)
			world(w)
			helpers.assert_eq(scope(w, { "alpha" }, false, function() return false end), false)
			helpers.assert_eq(w.km.count("set_category_scope_enabled"), 0)
			helpers.assert_eq(scope(w, { "alpha" }, false, function() return true end), true)
			w.km.set_category_scope_enabled = nil
			helpers.assert_eq(scope(w, { "alpha" }, false), false)
			w.ctx.keymap = nil
			helpers.assert_eq(scope(w, { "alpha" }, false), false)
		end)
	end)

	helpers.it("checks every personal file of the scope before writing", function()
		World.run(function(w)
			local id = w.file({ "work.toml" }, { { name = "one" } })
			w.admitted = false
			helpers.assert_eq(scope(w, { id }, false), false)
			helpers.assert_eq(w.bound, { id })
			helpers.assert_eq(w.km.count("set_category_scope_enabled"), 0)
			w.admitted = true
			helpers.assert_eq(scope(w, { id }, false), true)
		end)
	end)

	helpers.it("keeps an acknowledged choice when only the redraw fails", function()
		World.run(function(w)
			world(w)
			w.ctx.updateMenu = function() error("redraw failed", 0) end
			helpers.assert_eq(scope(w, { "alpha" }, false), false)
			helpers.assert_eq(w.ctx.state.hotstrings.alpha, false)
			helpers.assert_eq(w.ctx.personal_info.enabled, false)
		end)
	end)
end)

helpers.describe("personal hotstrings menu: all sections checkbox", function()
	helpers.it("is on only when every gate, section and module is on", function()
		World.run(function(w)
			world(w)
			w.ctx.state.hotstrings = {}
			helpers.assert_eq(all_on(w, { "alpha", "beta" }), true)
			helpers.assert_eq(all_on(w, {}), false)
			w.ctx.personal_info.enabled = false
			helpers.assert_eq(all_on(w, { "alpha" }), false, "module off")
			w.ctx.personal_info = nil
			helpers.assert_eq(all_on(w, { "alpha" }), false, "module unreadable")
			w.ctx.module_sections = nil
			w.km.off["beta/two"] = true
			helpers.assert_eq(all_on(w, { "alpha", "beta" }), false, "section off")
			w.km.off["beta/two"] = nil
			w.km.groups.beta = false
			helpers.assert_eq(all_on(w, { "alpha", "beta" }), false, "gate off")
			w.km.groups.beta = true
			w.km.is_section_enabled = nil
			helpers.assert_eq(all_on(w, { "alpha" }), false, "sections unreadable")
		end)
	end)

	helpers.it("ignores separators, placeholders and strays, and reads saved gates", function()
		World.run(function(w)
			w.group("alpha", { { name = "-" }, { name = "m", is_module_placeholder = true }, "stray", { name = "one" } })
			w.km.off["alpha/-"], w.km.off["alpha/m"] = true, true
			helpers.assert_eq(all_on(w, { "alpha" }), true)
			w.km.is_group_enabled = nil
			helpers.assert_eq(all_on(w, { "alpha" }), true, "no saved refusal")
			w.ctx.state.hotstrings.alpha = false
			helpers.assert_eq(all_on(w, { "alpha" }), false, "saved off")
			w.km.is_group_enabled = function() return nil end
			helpers.assert_eq(all_on(w, { "alpha" }), false, "an unknown group reads the save")
			w.km.is_group_enabled = function() return true end
			helpers.assert_eq(all_on(w, { "alpha" }), true, "the live gate wins over the save")
			w.km.get_sections = nil
			helpers.assert_eq(all_on(w, { "alpha" }), true)
		end)
	end)

	helpers.it("draws one ticked row writing the opposite of what it shows", function()
		World.run(function(w)
			world(w)
			w.ctx.state.hotstrings = {}
			local targets = {}
			local function set(enable)
				targets[#targets + 1] = enable
				return function() return enable end
			end
			local row = w.custom().all_sections_row(w.ctx, { "alpha" }, set)
			helpers.assert_eq({ row.label or row.title, row.checked }, { "menu.hotstrings.enable_all_sections", true })
			helpers.assert_eq((row.action or row.fn)(), false)
			w.km.off["alpha/one"] = true
			row = w.custom().all_sections_row(w.ctx, { "alpha" }, set)
			helpers.assert_eq(row.checked == true, false)
			helpers.assert_eq(targets, { false, true })
			local Manifest = require("menu.engine.manifest_menu")
			Manifest.get_root().hotstring_scope_checkbox = nil
			helpers.assert_nil(w.custom().all_sections_row(w.ctx, { "alpha" }, set))
			helpers.assert_eq(#targets, 2, "no callback is built for a row that is not drawn")
		end)
	end)
end)
