--- tests/unit/shortcuts/actions/test_action_labels.lua

--- ==============================================================================
--- MODULE: Assigned And Sticky Action Label Tests
--- DESCRIPTION:
--- What a menu row reads for a configured action: the value replaces the
--- « [...] » marker (a user action shows only its safe summary, a program none),
--- and a sticky action names its modifiers in the platform's key names.
--- ==============================================================================

local helpers = require("tests.helpers")

local Parameter = require("shortcuts.engine.actions.parameter_label")
local Sticky = require("shortcuts.engine.actions.sticky_label")

--- A catalogue where key names read as their own dotted key.
local function translate(key)
	if key == "sg_actions.sticky_template" then return "Sticky {1}" end
	if key == "sg_actions.sticky_hyper" then return "Hyper key" end
	return "(" .. key .. ")"
end

local function registry(spec, value)
	local reg = { asked = {} }
	function reg.get_action_parameter_spec(action)
		reg.asked[#reg.asked + 1] = "spec:" .. action
		return spec
	end
	function reg.get_action_parameter(binding, action)
		reg.asked[#reg.asked + 1] = binding .. "/" .. action
		return value
	end
	return reg
end

helpers.describe("assigned action label", function()

	helpers.it("parameter-label: the value replaces the trailing marker only", function()
		helpers.assert_eq(Parameter.format("Open [a site]", "ergopti.fr"), "Open [ergopti.fr]")
		helpers.assert_eq(Parameter.format("[x] Search [the web]", "v"), "[x] Search [v]")
		helpers.assert_eq(Parameter.format("Open [a site]", nil), "Open [a site]")
		helpers.assert_eq(Parameter.format("Open [a site]", ""), "Open [a site]")
		helpers.assert_eq(Parameter.format("No marker", nil), "No marker")
	end)

	helpers.it("parameter-label: a value without a marker to hold it is an error", function()
		local ok, err = pcall(Parameter.format, "No marker", "v")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "no configurable marker")
		helpers.assert_eq((pcall(Parameter.format, "[a] then text", "v")), false, "the marker must end the label")
	end)

	helpers.it("parameter-label: a program path never reaches the label", function()
		helpers.assert_eq(Parameter.for_spec("Run [a program]", "program", "/home/me/secret"), "Run [a program]")
		helpers.assert_eq(Parameter.for_spec("Open [a site]", "url", "https://a.fr"), "Open [https://a.fr]")
		helpers.assert_eq(Parameter.for_spec("Type [text]", nil, "hi"), "Type [hi]")
	end)

	helpers.it("parameter-label: a user action shows its safe summary, never the stored value", function()
		local User = require("shortcuts.engine.actions.user_action_parameter")
		local kind = next(User.KINDS)
		local real = User.label_value
		local seen = {}
		User.label_value = function(spec, value)
			seen[#seen + 1] = { spec, value }
			return "summary"
		end
		local ok, label = pcall(Parameter.for_spec, "Do [it]", kind, "stored")
		User.label_value = real
		helpers.assert_true(ok, tostring(label))
		helpers.assert_eq(label, "Do [summary]")
		helpers.assert_eq(seen, { { kind, "stored" } })
	end)

	helpers.it("parameter-label: a binding reads the value its registry holds", function()
		local reg = registry("url", "https://a.fr")
		helpers.assert_eq(Parameter.for_binding("Open [a site]", reg, "slot1", "open_url"), "Open [https://a.fr]")
		helpers.assert_eq(reg.asked, { "spec:open_url", "slot1/open_url" })
		helpers.assert_eq(Parameter.for_binding("Run [p]", registry("program", "/x"), "s", "run"), "Run [p]",
			"the registry's parameter kind decides what shows")
		local bare = registry(nil, "v")
		bare.get_action_parameter_spec = nil
		helpers.assert_eq(Parameter.for_binding("Open [a]", bare, "s", "a"), "Open [v]")
	end)

	helpers.it("parameter-label: no binding, no action or no parameters keeps the label", function()
		local label = "Open [a site]"
		local reg = registry("url", "v")
		helpers.assert_eq(Parameter.for_binding(label, reg, "s", "none"), label)
		helpers.assert_eq(Parameter.for_binding(label, reg, nil, "open_url"), label)
		helpers.assert_eq(reg.asked, {}, "nothing is read for an unbound row")
		helpers.assert_eq(Parameter.for_binding(label, {}, "s", "open_url"), label)
		helpers.assert_eq(Parameter.for_binding(label, { get_action_parameter = "no" }, "s", "open_url"), label)
	end)

end)

helpers.describe("sticky action label", function()

	helpers.it("sticky-label: the id spells the modifiers in order", function()
		helpers.assert_eq(Sticky.modifiers("sticky_cmd_shift"), { "cmd", "shift" })
		helpers.assert_eq(Sticky.modifiers("sticky_ctrl_option_altgr"), { "ctrl", "alt", "alt_gr" })
		helpers.assert_nil(Sticky.modifiers("sticky_hyper"))
	end)

	helpers.it("sticky-label: an unknown modifier or a foreign id is refused at the caller", function()
		for _, id in ipairs({ "sticky_fn", "copy", "sticky_", "not_sticky_cmd", 4 }) do
			local ok, err = pcall(function()
				local result = Sticky.modifiers(id)
				return result
			end)
			helpers.assert_eq(ok, false, tostring(id))
			helpers.assert_contains(err, "test_action_labels", "blamed on the caller")
			helpers.assert_contains(err, tostring(id))
		end
		local _, unknown = pcall(Sticky.modifiers, "sticky_cmd_fn")
		helpers.assert_contains(unknown, "unknown modifier fn in sticky_cmd_fn")
		local _, foreign = pcall(Sticky.modifiers, "copy")
		helpers.assert_contains(foreign, "not a sticky action")
	end)

	helpers.it("sticky-label: only sticky_<something> is sticky", function()
		helpers.assert_eq(Sticky.is_sticky("sticky_cmd"), true)
		helpers.assert_eq(Sticky.is_sticky("sticky_"), false)
		helpers.assert_eq(Sticky.is_sticky("unsticky_cmd"), false)
		helpers.assert_eq(Sticky.is_sticky("copy"), false)
		helpers.assert_eq(Sticky.is_sticky(nil), false)
		helpers.assert_eq(Sticky.is_sticky(4), false)
	end)

	helpers.it("sticky-label: the template is filled with the platform's key names", function()
		local KeyNames = require("platform.input.keycodes.key_names")
		for _, platform in ipairs({ "linux", "macos" }) do
			local names = KeyNames.modifiers_label({ "cmd", "shift" }, platform, translate)
			helpers.assert_eq(Sticky.label("sticky_cmd_shift", "sg_actions.sticky_template", platform, translate),
				"Sticky " .. names, platform)
		end
		helpers.assert_eq(Sticky.label("sticky_hyper", "sg_actions.sticky_hyper", "linux", translate), "Hyper key")
	end)

end)
