--- _shared/tests/lua/shortcuts/keep_awake_presets_contract.lua

--- ==============================================================================
--- MODULE: Anti-Sleep Presets Contract
--- DESCRIPTION:
--- What the shared presets store answers: why a preset or a saved document is
--- refused, what each edit changes and what a refusal leaves alone, what one OS
--- runs for a preset and how its lists are tagged for the window.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Presets = require("shortcuts.engine.keep_awake.presets")

local LONGEST_ID = string.rep("a", 64)

local function image(id, extra)
	local out = { id = id, file = id .. ".png", enabled = true }
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

local function caption(id, extra)
	local out = { id = id, variants = { "Allow" }, max_distance = 1, enabled = true }
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

local function preset(id, extra)
	local out = {
		id = id, name = "Mine", keep_awake = true, auto_click = false,
		allowed_apps = { macos = { "mac.app" }, windows = { "Win.exe" }, linux = { "lin" } },
		images = {}, texts = {},
	}
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

local function starters()
	return { version = 1, default_active = "one", presets = {
		preset("one", { name_key = "keepawake.preset.one" }),
		preset("two", { name_key = "keepawake.preset.two", auto_click = true }),
	} }
end

--- A fresh document of the two starters, names included.
local function document() return assert(Presets.load(starters(), nil)) end

local function ids(doc)
	local out = {}
	for index, entry in ipairs(doc.presets) do out[index] = entry.id end
	return table.concat(out, ",")
end

local function answer(ok, reason) return tostring(ok) .. " " .. tostring(reason) end

local function assert_refuses(helpers, fn, fragment, label)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false, label .. " is refused")
	helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil,
		label .. " says « " .. fragment .. " », got: " .. tostring(err))
end

local function validation(helpers)
	local function invalid(extra) return tostring(Presets.invalid(preset("p", extra))) end

	helpers.it("presets: an id is 1 to 64 letters, digits, _ or -", function()
		for _, id in ipairs({ "a", "A-b_9", LONGEST_ID }) do
			helpers.assert_nil(Presets.invalid(preset(id)), "accepted: " .. id)
		end
		for _, id in ipairs({ "", "a b", "é", "a.b", LONGEST_ID .. "a", 5, false }) do
			helpers.assert_eq(Presets.invalid(preset(id)), "preset_invalid_id", "refused: " .. tostring(id))
		end
		helpers.assert_eq(Presets.invalid("p"), "preset_invalid_id", "not a table")
		helpers.assert_eq(Presets.invalid(nil), "preset_invalid_id", "nothing")
	end)

	helpers.it("presets: each broken field has its own reason", function()
		helpers.assert_eq(invalid(), "nil", "the sample is valid")
		local nameless = preset("p")
		nameless.name = nil
		helpers.assert_eq(Presets.invalid(nameless), "preset_invalid_name", "no name at all")
		nameless.name_key = "keepawake.preset.one"
		helpers.assert_nil(Presets.invalid(nameless), "a translated name is a name")
		helpers.assert_eq(invalid({ keep_awake = 1 }), "preset_invalid_switch", "keep_awake")
		helpers.assert_eq(invalid({ auto_click = "yes" }), "preset_invalid_switch", "auto_click")
		helpers.assert_eq(invalid({ allowed_apps = "code" }), "preset_invalid_apps", "apps not by OS")
		helpers.assert_eq(invalid({ allowed_apps = 5 }), "preset_invalid_apps", "apps as a number")
		for _, os_name in ipairs({ "macos", "windows", "linux" }) do
			local apps = { macos = {}, windows = {}, linux = {} }
			apps[os_name] = nil
			helpers.assert_eq(invalid({ allowed_apps = apps }), "preset_invalid_apps", "no list for " .. os_name)
			for _, bad in ipairs({ "", 4 }) do
				apps[os_name] = { "code", bad }
				helpers.assert_eq(invalid({ allowed_apps = apps }), "preset_invalid_apps", os_name .. " app " .. tostring(bad))
			end
		end
		for _, field in ipairs({ "images", "texts" }) do
			local broken = preset("p")
			broken[field] = nil
			local ok, reason = pcall(Presets.invalid, broken)
			helpers.assert_eq(ok, true, "no " .. field .. " is answered, not raised")
			helpers.assert_eq(reason, "preset_invalid_targets", "no " .. field)
		end
	end)

end

local function target_validation(helpers)
	local function invalid(extra) return tostring(Presets.invalid(preset("p", extra))) end

	helpers.it("presets: an image target is checked field by field", function()
		local function one(extra) return invalid({ images = { image("a", extra) } }) end
		helpers.assert_eq(one(), "nil", "the sample image")
		helpers.assert_eq(one({ threshold = 1, capture_scale = 1.25 }), "nil", "the highest threshold")
		helpers.assert_eq(one({ threshold = 0.01 }), "nil", "a low threshold")
		for label, extra in pairs({
			id = { id = "a b" }, file_type = { file = 3 }, extension = { file = "a.jpg" }, path = { file = "../a.png" },
			enabled = { enabled = "yes" }, threshold_type = { threshold = "0.5" }, threshold_low = { threshold = 0 },
			threshold_high = { threshold = 1.01 }, scale_zero = { capture_scale = 0 }, scale_text = { capture_scale = "1" },
		}) do
			helpers.assert_eq(one(extra), "preset_invalid_targets", label)
		end
		helpers.assert_eq(invalid({ images = { image("a"), image("a") } }), "preset_invalid_targets", "twice one id")
		helpers.assert_eq(invalid({ images = { image("a"), image("b") } }), "nil", "two ids")
	end)

	helpers.it("presets: a text target is checked field by field", function()
		local function one(extra) return invalid({ texts = { caption("t", extra) } }) end
		helpers.assert_eq(one(), "nil", "the sample caption")
		helpers.assert_eq(one({ max_distance = 0 }), "nil", "an exact caption")
		for label, extra in pairs({
			id = { id = "" }, variants_type = { variants = "a" }, no_variant = { variants = {} },
			distance_type = { max_distance = "1" }, distance_negative = { max_distance = -1 },
			distance_fraction = { max_distance = 0.5 }, enabled = { enabled = 1 },
			empty_variant = { variants = { "a", "" } }, variant_type = { variants = { 4 } },
		}) do
			helpers.assert_eq(one(extra), "preset_invalid_targets", label)
		end
		helpers.assert_eq(invalid({ texts = { caption("t"), caption("t") } }), "preset_invalid_targets", "twice one id")
		helpers.assert_eq(invalid({ images = { image("t") }, texts = { caption("t") } }), "preset_invalid_targets",
			"one id for an image and a caption")
	end)

	helpers.it("presets: a capture scale is a finite number above zero", function()
		for _, scale in ipairs({ 0.5, 1, 3 }) do
			helpers.assert_eq(Presets.valid_capture_scale(scale), true, tostring(scale))
		end
		for _, scale in ipairs({ 0, -1, math.huge, 0 / 0, "1" }) do
			helpers.assert_eq(Presets.valid_capture_scale(scale), false, tostring(scale))
		end
	end)
end

local function loading(helpers)
	local function reason_of(saved)
		local doc, reason = Presets.load(starters(), saved)
		return tostring(doc) .. " " .. tostring(reason)
	end

	helpers.it("presets: broken starters are a programming error", function()
		assert_refuses(helpers, function() Presets.load(nil) end, "the starter presets are required", "none")
		assert_refuses(helpers, function() Presets.load({ version = 1 }) end, "the starter presets are required",
			"no list")
		local broken = starters()
		broken.presets[2].auto_click = nil
		assert_refuses(helpers, function() Presets.load(broken) end, "a starter preset is invalid: two", "a bad one")
	end)

	helpers.it("presets: with no saved document the starters are copied", function()
		local source = starters()
		local doc = assert(Presets.load(source, nil))
		helpers.assert_eq(doc.version .. " " .. doc.active .. " " .. ids(doc), "1 one one,two", "the starters")
		doc.presets[1].allowed_apps.linux[1] = "changed"
		helpers.assert_eq(source.presets[1].allowed_apps.linux[1], "lin", "an edit leaves the starters alone")
	end)

	helpers.it("presets: a broken saved document is refused whole", function()
		local good = { version = 1, active = "p", presets = { preset("p") } }
		helpers.assert_eq(Presets.load(starters(), good).active, "p", "the sample is accepted")
		for label, saved in pairs({
			number = 5, text = "{}", version = { version = 2, active = "p", presets = { preset("p") } },
			no_list = { version = 1 }, list_type = { version = 1, presets = "p" }, empty = { version = 1, presets = {} },
			invalid = { version = 1, presets = { preset("p", { keep_awake = 0 }) } },
			twice = { version = 1, presets = { preset("p"), preset("p") } },
		}) do
			helpers.assert_eq(reason_of(saved), "nil presets_document_invalid", label)
		end
		helpers.assert_eq(reason_of(false), "nil presets_document_invalid", "unreadable")
	end)

	helpers.it("presets: a saved document keeps the user's names and ticks a preset it has", function()
		local gone = preset("teams", { name_key = "keepawake.preset.teams" })
		gone.name = nil
		local shipped = preset("one", { name_key = "keepawake.preset.one" })
		shipped.name = nil
		local renamed = preset("own", { name_key = "keepawake.preset.teams" })
		local saved = { version = 1, active = "lost", presets = { gone, shipped, renamed } }
		local doc = assert(Presets.load(starters(), saved))
		helpers.assert_eq(doc.active, "teams", "an unknown active preset gives way to the first")
		helpers.assert_eq(doc.presets[1].name, "teams", "a starter no longer shipped is named by its id")
		helpers.assert_nil(doc.presets[1].name_key, "its key is gone")
		helpers.assert_nil(doc.presets[2].name, "a shipped starter stays translated")
		helpers.assert_eq(doc.presets[2].name_key, "keepawake.preset.one", "by its key")
		helpers.assert_eq(doc.presets[3].name, "Mine", "a named preset keeps its name")
		helpers.assert_eq(saved.presets[1].name_key, "keepawake.preset.teams", "what was read is not changed")
		saved.active = "own"
		helpers.assert_eq(assert(Presets.load(starters(), saved)).active, "own", "a known active preset stays")
	end)
end

local function preset_edits(helpers)
	helpers.it("presets: the active preset and its switches change only for a preset it has", function()
		local doc = document()
		helpers.assert_eq(Presets.active(doc).id, "one", "the default")
		helpers.assert_eq(answer(Presets.set_active(doc, "two")), "true nil", "chosen")
		helpers.assert_eq(Presets.active(doc).id, "two", "now active")
		helpers.assert_eq(answer(Presets.set_active(doc, "no")), "false preset_unknown", "unknown")
		helpers.assert_eq(doc.active, "two", "unchanged")
		helpers.assert_eq(Presets.get(doc, "one").id, "one", "by id")
		helpers.assert_nil(Presets.get(doc, "no"), "none")
		helpers.assert_eq(answer(Presets.set_switch(doc, "one", "auto_click", true)), "true nil", "set")
		helpers.assert_eq(doc.presets[1].auto_click, true, "on")
		helpers.assert_eq(answer(Presets.set_switch(doc, "no", "auto_click", true)), "false preset_unknown", "unknown")
		helpers.assert_eq(answer(Presets.set_switch(doc, "one", "name", true)), "false preset_invalid_switch", "no switch")
		helpers.assert_eq(answer(Presets.set_switch(doc, "one", "keep_awake", "on")), "false preset_invalid_switch",
			"no boolean")
		helpers.assert_eq(doc.presets[1].keep_awake, true, "unchanged")
		helpers.assert_eq(answer(Presets.set_switch(doc, "one", "keep_awake", false)), "true nil", "the other switch")
		helpers.assert_eq(doc.presets[1].keep_awake, false, "off")
	end)

	helpers.it("presets: a duplicate is an independent copy under a new name", function()
		local doc = document()
		for _, case in ipairs({ { "no", "c", "C", "preset_unknown" }, { "one", "a b", "C", "preset_invalid_id" },
			{ "one", "two", "C", "preset_id_taken" }, { "one", "c", "", "preset_invalid_name" },
			{ "one", "c", 4, "preset_invalid_name" } }) do
			helpers.assert_eq(answer(Presets.duplicate(doc, case[1], case[2], case[3])), "false " .. case[4], case[4])
		end
		helpers.assert_eq(ids(doc), "one,two", "nothing added")
		helpers.assert_eq(answer(Presets.duplicate(doc, "one", "c", "Copy")), "true nil", "copied")
		local copy = doc.presets[3]
		helpers.assert_eq(copy.id .. " " .. copy.name .. " " .. tostring(copy.name_key), "c Copy nil", "its own name")
		copy.allowed_apps.linux[1] = "changed"
		helpers.assert_eq(doc.presets[1].allowed_apps.linux[1], "lin", "the source is untouched")
	end)

	helpers.it("presets: an added preset is validated, copied and never replaces one", function()
		local doc = document()
		helpers.assert_eq(answer(Presets.add(doc, preset("x y"))), "false preset_invalid_id", "invalid")
		helpers.assert_eq(answer(Presets.add(doc, preset("one"))), "false preset_id_taken", "taken")
		local added = preset("three")
		helpers.assert_eq(answer(Presets.add(doc, added)), "true nil", "added")
		added.name = "changed"
		helpers.assert_eq(ids(doc) .. " " .. doc.presets[3].name, "one,two,three Mine", "a copy, at the end")
	end)

	helpers.it("presets: a rename replaces the translated name", function()
		local doc = document()
		helpers.assert_eq(answer(Presets.rename(doc, "no", "N")), "false preset_unknown", "unknown")
		helpers.assert_eq(answer(Presets.rename(doc, "one", "")), "false preset_invalid_name", "empty")
		helpers.assert_eq(answer(Presets.rename(doc, "one", 4)), "false preset_invalid_name", "no text")
		helpers.assert_eq(doc.presets[1].name, "Mine", "unchanged")
		helpers.assert_eq(answer(Presets.rename(doc, "one", "New")), "true nil", "renamed")
		helpers.assert_eq(doc.presets[1].name .. " " .. tostring(doc.presets[1].name_key), "New nil", "the user's")
	end)

	helpers.it("presets: removing the active preset activates the first, and the last one stays", function()
		local doc = document()
		helpers.assert_eq(answer(Presets.remove(doc, "no")), "false preset_unknown", "unknown")
		assert(Presets.add(doc, preset("three")))
		assert(Presets.set_active(doc, "two"))
		helpers.assert_eq(answer(Presets.remove(doc, "three")), "true nil", "removed")
		helpers.assert_eq(ids(doc) .. " " .. doc.active, "one,two two", "another one leaves the choice")
		helpers.assert_eq(answer(Presets.remove(doc, "two")), "true nil", "the active one")
		helpers.assert_eq(ids(doc) .. " " .. doc.active, "one one", "the first becomes active")
		helpers.assert_eq(answer(Presets.remove(doc, "one")), "false preset_last", "the last one")
		helpers.assert_eq(ids(doc), "one", "stays")
	end)
end

local function target_edits(helpers)
	helpers.it("presets: the allowed apps of one OS are replaced only by a valid list", function()
		local doc = document()
		local apps = { "a", "b" }
		helpers.assert_eq(answer(Presets.set_apps(doc, "no", "linux", apps)), "false preset_unknown", "unknown")
		helpers.assert_eq(answer(Presets.set_apps(doc, "one", "bsd", apps)), "false preset_invalid_apps", "no such OS")
		helpers.assert_eq(answer(Presets.set_apps(doc, "one", "linux", { "" })), "false preset_invalid_apps", "empty name")
		helpers.assert_eq(table.concat(doc.presets[1].allowed_apps.linux), "lin", "unchanged")
		helpers.assert_eq(answer(Presets.set_apps(doc, "one", "linux", apps)), "true nil", "replaced")
		apps[1] = "z"
		local kept = doc.presets[1].allowed_apps
		helpers.assert_eq(table.concat(kept.linux, ",") .. " " .. kept.macos[1], "a,b mac.app", "a copy, one OS only")
		helpers.assert_nil(kept.bsd, "no list added")
	end)

	helpers.it("presets: a target is added at the end or replaced where it is", function()
		local doc = document()
		helpers.assert_eq(answer(Presets.put_target(doc, "no", "images", image("a"))), "false preset_unknown", "unknown")
		helpers.assert_eq(answer(Presets.put_target(doc, "one", "name", image("a"))), "false preset_invalid_targets",
			"no such list")
		local first = image("a")
		assert(Presets.put_target(doc, "one", "images", first))
		assert(Presets.put_target(doc, "one", "images", image("b")))
		first.enabled = false
		helpers.assert_eq(doc.presets[1].images[1].enabled, true, "a copy is kept")
		assert(Presets.put_target(doc, "one", "images", image("a", { threshold = 0.5 })))
		local images = doc.presets[1].images
		helpers.assert_eq(#images .. " " .. images[1].id .. images[2].id .. " " .. tostring(images[1].threshold),
			"2 ab 0.5", "replaced in place")
		local replacement = image("a", { threshold = 0.7 })
		assert(Presets.put_target(doc, "one", "images", replacement))
		replacement.threshold = 0.9
		helpers.assert_eq(doc.presets[1].images[1].threshold, 0.7, "a copy replaces too")
		helpers.assert_eq(answer(Presets.put_target(doc, "one", "images", image("a", { file = "x" }))),
			"false preset_invalid_targets", "invalid")
		helpers.assert_eq(doc.presets[1].images[1].file, "a.png", "the preset is unchanged")
	end)

	helpers.it("presets: a target is removed by id from either list", function()
		local doc = document()
		assert(Presets.put_target(doc, "one", "images", image("a")))
		assert(Presets.put_target(doc, "one", "texts", caption("t")))
		helpers.assert_eq(answer(Presets.remove_target(doc, "no", "a")), "false preset_unknown", "unknown preset")
		helpers.assert_eq(answer(Presets.remove_target(doc, "one", "z")), "false target_unknown", "unknown target")
		helpers.assert_eq(answer(Presets.remove_target(doc, "one", "t")), "true nil", "a caption")
		helpers.assert_eq(#doc.presets[1].texts .. " " .. #doc.presets[1].images, "0 1", "only the caption")
		helpers.assert_eq(answer(Presets.remove_target(doc, "one", "a")), "true nil", "an image")
		helpers.assert_eq(#doc.presets[1].images, 0, "gone")
	end)
end

local function plans(helpers)
	helpers.it("presets: a plan holds the enabled targets and the apps of its OS", function()
		local source = preset("p", {
			auto_click = true,
			images = { image("off", { enabled = false }), image("a"), image("b", { threshold = 0.5, capture_scale = 2 }) },
			texts = { caption("mute", { enabled = false }), caption("t", { max_distance = 2 }) },
		})
		local plan = Presets.plan(source, "windows", "C:\\img", "\\", { threshold = 0.9 })
		helpers.assert_eq(tostring(plan.keep_awake) .. " " .. tostring(plan.auto_click), "true true", "switches")
		helpers.assert_eq(table.concat(plan.allowed_apps, ","), "Win.exe", "the OS's apps")
		local first, second = plan.templates[1], plan.templates[2]
		helpers.assert_eq(#plan.templates, 2, "enabled images")
		helpers.assert_eq(first.id .. " " .. first.path .. " " .. first.threshold .. " " .. tostring(first.capture_scale),
			"a C:\\img\\a.png 0.9 nil", "the default threshold")
		helpers.assert_eq(second.id .. " " .. second.threshold .. " " .. second.capture_scale, "b 0.5 2", "its own")
		helpers.assert_eq(#plan.text_targets, 1, "enabled captions")
		local text = plan.text_targets[1]
		helpers.assert_eq(text.id .. " " .. text.variants[1] .. " " .. text.max_distance, "t Allow 2", "the caption")
		text.variants[1], plan.allowed_apps[1] = "x", "x"
		helpers.assert_eq(source.texts[2].variants[1] .. " " .. source.allowed_apps.windows[1], "Allow Win.exe",
			"the plan is a copy")
	end)

	helpers.it("presets: a plan needs a valid preset and a known OS", function()
		assert_refuses(helpers, function() Presets.plan(preset("a b"), "linux", "d", "/", { threshold = 1 }) end,
			"a plan needs a valid preset", "an invalid preset")
		assert_refuses(helpers, function() Presets.plan(preset("p"), "bsd", "d", "/", { threshold = 1 }) end,
			"unknown OS bsd", "an unknown OS")
	end)

	helpers.it("presets: every list is tagged as a JSON array, on a copy", function()
		local source = preset("p", { texts = { caption("t") } })
		assert_refuses(helpers, function() Presets.encodable_preset(source) end,
			"an encodable preset needs the encoder's array tag", "no tag")
		local out = Presets.encodable_preset(source, Json.array)
		helpers.assert_eq(Json.is_array(out.images), true, "images")
		helpers.assert_eq(Json.is_array(out.texts), true, "texts")
		helpers.assert_eq(Json.is_array(out.texts[1].variants), true, "variants")
		for _, os_name in ipairs({ "macos", "windows", "linux" }) do
			helpers.assert_eq(Json.is_array(out.allowed_apps[os_name]), true, "apps of " .. os_name)
		end
		helpers.assert_eq(Json.is_array(source.images), false, "the preset itself is untouched")
		local doc = Presets.encodable_document(document(), Json.array)
		helpers.assert_eq(doc.version .. " " .. doc.active .. " " .. ids(doc), "1 one one,two", "the document")
		helpers.assert_eq(Json.is_array(doc.presets), true, "its presets")
		helpers.assert_eq(Json.is_array(doc.presets[2].images), true, "their lists")
	end)
end

--- Registers the contract.
--- @param helpers table The suite's test helpers.
function M.register(helpers)
	helpers.describe("anti-sleep presets: validation", function() validation(helpers) end)
	helpers.describe("anti-sleep presets: target validation", function() target_validation(helpers) end)
	helpers.describe("anti-sleep presets: loading", function() loading(helpers) end)
	helpers.describe("anti-sleep presets: preset edits", function() preset_edits(helpers) end)
	helpers.describe("anti-sleep presets: target edits", function() target_edits(helpers) end)
	helpers.describe("anti-sleep presets: plans", function() plans(helpers) end)
end

return M
