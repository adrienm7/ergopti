--- tests/unit/hotstrings/engine/dynamic/test_personal_info_combo_resolver.lua
---
--- ==============================================================================
--- MODULE: Regression — Linux registered only SINGLE-letter @-tags
---         (linux-multi-letter-combos-absent)
--- DESCRIPTION:
--- `manager.lua` filtered its registration loop with `if #letter == 1`, so on
--- Linux the @-family stopped at one letter. @np, @npd, @npdt expanded to
--- nothing — not because a hand-written list was short, as on Windows, but
--- because no multi-letter combo existed at all. macOS has resolved them
--- dynamically all along (`resolve_combo`), and Windows now does too
--- (`HSE_TryPersonalInfoCombo`); Linux was the driver with the feature missing.
---
--- ROOT CAUSE ENCODED: the combos cannot be pre-registered. With thirteen alias
--- letters the space is 169 combinations at length two and 28 561 at length
--- four, which is why Windows shipped a sample of thirty-one and why that sample
--- was missing the two the user reached for. Resolving at fire time is the only
--- shape that covers all of them, and it makes ORDER significant for free.
---
--- These tests drive the REAL manager against a fixture personal_info.toml, so
--- they exercise the parse, the letters map and the resolver together — the
--- three places a combo can go missing.
--- ==============================================================================

local helpers = require("tests.helpers")
local restore_family_preferences = require("tests.support.dynamic_hotstrings_fixture").install()
local dh      = helpers.load_module("hotstrings.engine.dynamic.manager")

-- Real-shaped, nobody's data. The IBAN is distinctive enough that a substring
-- search cannot match it by accident; the email carries no metacharacter because
-- Linux types through the layout planner rather than a Send parser.
local FIXTURE = [[
[info]
last_name = "Dupont"
first_name = "Marie"
date_of_birth = "01/02/1990"
phone_number = "0606060606"
email_address = "marie.tag@example.org"
iban = "FR7630006000011234567890189"

[letters]
n = "last_name"
p = "first_name"
d = "date_of_birth"
t = "phone_number"
m = "email_address"
i = "iban"
]]

--- Writes the fixture, inits the manager against it, deletes it.
--- The file has to be real: init() opens it, and a stubbed parser would test the
--- test rather than the parse.
local function with_fixture(body, injector)
	local tmp_dir = os.getenv("TMPDIR") or os.getenv("TEMP") or os.getenv("TMP") or "/tmp"
	local path = tmp_dir:gsub("\\", "/") .. "/ergopti_combo_resolver.toml"
	local saved_injector = package.loaded["hotstrings.engine.injector"]
	package.loaded["hotstrings.engine.injector"] = injector or {
		inject = function() return { ok = true } end,
		inject_fields = function() return { ok = true } end,
	}
	local fh = assert(io.open(path, "w"))
	fh:write(FIXTURE)
	fh:close()
	local ok, err = pcall(function()
		dh.init({ trigger_char = "\\", personal_info_path = path })
		assert(dh.set_enabled(true))
		body()
	end)
	package.loaded["hotstrings.engine.injector"] = saved_injector
	os.remove(path)
	if not ok then error(err, 0) end
end

--- The values a tag resolves to, joined, so an assertion reads like the row.
local function joined(tag)
	return table.concat(dh.resolve_combo_values(tag), "|")
end

helpers.describe("personal-info @-combo resolver", function()

	-- ==========================================================================
	-- 1. The lengths Linux never had
	-- ==========================================================================

	helpers.it("resolves combos of every length, not just one letter", function()
		with_fixture(function()
			helpers.assert_eq(joined("p"), "Marie",
				"one letter — the only length that worked before")
			helpers.assert_eq(joined("np"), "Dupont|Marie",
				"two letters: `if #letter == 1` refused to register these, so @np expanded to nothing")
			helpers.assert_eq(joined("npd"), "Dupont|Marie|01/02/1990",
				"three")
			helpers.assert_eq(joined("npdt"), "Dupont|Marie|01/02/1990|0606060606",
				"four — the case reported on Windows, and one Linux never had at all")
		end)
	end)

	helpers.it("letter order decides field order", function()
		with_fixture(function()
			helpers.assert_eq(joined("np"), "Dupont|Marie", "@np is surname then forename")
			helpers.assert_eq(joined("pn"), "Marie|Dupont", "@pn is the reverse")
			helpers.assert_true(joined("np") ~= joined("pn"),
				"the two must differ: a resolver treating the letters as a set would put the values in the wrong form fields")
		end)
	end)

	helpers.it("a repeated letter is a legitimate combo", function()
		with_fixture(function()
			helpers.assert_eq(joined("nn"), "Dupont|Dupont",
				"@nn is the same value twice — a valid thing to want, and not a typo to reject")
		end)
	end)

	-- ==========================================================================
	-- 2. What it must refuse
	-- ==========================================================================

	helpers.it("one unknown letter declines the whole combo", function()
		with_fixture(function()
			helpers.assert_eq(joined("npz"), "",
				"'z' aliases no field — declining whole is deliberate. macOS SKIPS what it cannot resolve, which silently drops a field and shifts every later value into the wrong box")
			helpers.assert_eq(joined("z"), "", "and a single unknown letter is not a combo")
		end)
	end)

	helpers.it("a field the user left blank declines the whole combo", function()
		local tmp_dir = os.getenv("TMPDIR") or os.getenv("TEMP") or os.getenv("TMP") or "/tmp"
		local path = tmp_dir:gsub("\\", "/") .. "/ergopti_combo_blank.toml"
		local fh = assert(io.open(path, "w"))
		fh:write('[info]\nlast_name = "Dupont"\nfirst_name = ""\n\n[letters]\nn = "last_name"\np = "first_name"\n')
		fh:close()
		local ok, err = pcall(function()
			dh.init({ trigger_char = "\\", personal_info_path = path })
			helpers.assert_eq(table.concat(dh.resolve_combo_values("np"), "|"), "",
				"a blank field must decline the combo: expanding the rest shifts every later value up one box, which is worse than nothing happening")
			helpers.assert_eq(table.concat(dh.resolve_combo_values("n"), "|"), "Dupont",
				"while the field that IS filled still resolves on its own — the guard must narrow, not close")
		end)
		os.remove(path)
		if not ok then error(err, 0) end
	end)

	-- ==========================================================================
	-- 3. Finding the tag in a buffer
	-- ==========================================================================

	helpers.it("reads the tag off the end of the buffer", function()
		with_fixture(function()
			helpers.assert_eq(dh.trailing_tag("@np"), "np", "the plain case")
			helpers.assert_eq(dh.trailing_tag("bonjour @np"), "np",
				"a tag mid-sentence is still a tag — the buffer holds everything since the last reset, so this is the ordinary case rather than the exception")
			helpers.assert_eq(dh.trailing_tag("@mutated"), "mutated", "a tag may be any word")
			helpers.assert_eq(dh.trailing_tag("@"), "", "'@' alone is not a tag yet")
			helpers.assert_eq(dh.trailing_tag(""), "", "an empty buffer resolves to nothing")
			helpers.assert_eq(dh.trailing_tag("np"), "", "no '@' at all is not a tag")
			helpers.assert_eq(dh.trailing_tag("@np dt"), "",
				"a separator AFTER the @ ends the tag: the '@' belongs to an earlier word and the letters at the end are not attached to it")
			helpers.assert_eq(dh.trailing_tag("@np2"), "",
				"a digit is not a tag character either — [letters] maps letters")
		end)
	end)

	helpers.it("an email address in the buffer is not read as a tag", function()
		with_fixture(function()
			helpers.assert_eq(dh.trailing_tag("marie.tag@example"), "example",
				"the letters after the @ do form a candidate tag — the resolver is what refuses it")
			helpers.assert_eq(joined("example"), "",
				"and it does refuse: 'x' and 'a' alias nothing, so nothing expands mid-address")
		end)
	end)

	-- ==========================================================================
	-- 4. The preview rows, which are the same answer
	-- ==========================================================================

	helpers.it("a named tag types its one field, never its letters' aliases (hcd-3-named-tags)", function()
		local field_calls = {}
		local observing_injector = {
			inject = function() return { ok = true } end,
			inject_fields = function(_count, values, is_private)
				field_calls[#field_calls + 1] = { values = values, is_private = is_private }
				return { ok = true }
			end,
		}
		with_fixture(function()
			helpers.assert_eq(joined("iban"), "FR7630006000011234567890189", "@iban types the IBAN alone")
			helpers.assert_eq(joined("IBAN"), "FR7630006000011234567890189", "case-insensitive, as on Windows")
			helpers.assert_eq(joined("rib"), "FR7630006000011234567890189")
			helpers.assert_eq(joined("tel"), "0606060606", "@tel once typed nothing")
			helpers.assert_eq(joined("tél"), "0606060606")
			helpers.assert_eq(joined("bic"), "", "a field the file does not fill types nothing")
			helpers.assert_eq(joined("np"), "Dupont|Marie", "an ordinary combo still reads its letters")
			local rows = dh.preview_candidates("@iban")
			helpers.assert_eq(#rows, 1, "the bubble offers the named tag")
			helpers.assert_eq(rows[1].fields, { "iban" }, "masked as the IBAN")
			local fired = require("tests.support.dynamic_hotstrings_fixture").trigger(dh, "@iban\\", "\\")
			helpers.assert_true(fired, "@iban fires")
		end, observing_injector)
		helpers.assert_eq(#field_calls, 1)
		helpers.assert_eq(field_calls[1].values, { "FR7630006000011234567890189" }, "one field, nothing more")
		helpers.assert_true(field_calls[1].is_private == true)
	end)

	helpers.it("offers a preview row for a resolvable multi-letter combo", function()
		with_fixture(function()
			local rows = dh.preview_candidates("@np")
			helpers.assert_eq(#rows, 1, "one row for @np — the bubble showed none at all before, for the whole @ family")
			helpers.assert_eq(rows[1].trigger, "@np\\",
				"the row names the sequence the magic key will complete")
			helpers.assert_eq(#rows[1].parts, 2, "two parts, so each can be masked against its own field")
			helpers.assert_eq(rows[1].fields[1], "last_name", "first part's field")
			helpers.assert_eq(rows[1].fields[2], "first_name", "second part's field")
			helpers.assert_eq(rows[1].group, "personal",
				"and it wears the personal color, as the same row does on the other two drivers")
		end)
	end)

	helpers.it("offers only what the resolver would deliver", function()
		with_fixture(function()
			helpers.assert_eq(#dh.preview_candidates("@npz"), 0,
				"a bubble offering an expansion the magic key will not deliver is worse than no bubble")
			local single = dh.preview_candidates("@n")
			helpers.assert_eq(#single, 1,
				"a single-letter tag is a REGISTERED rule the static matcher never holds, so this is its only row (single-field-preview)")
			helpers.assert_eq(single[1].field, "last_name", "and it names the field that masks it")
			helpers.assert_eq(#dh.preview_candidates("bonjour"), 0,
				"ordinary typing offers nothing")
		end)
	end)

	helpers.it("preview and fire resolve the same fields", function()
		with_fixture(function()
			local rows = dh.preview_candidates("@npdt")
			helpers.assert_eq(#rows, 1, "the row exists")
			-- The property that matters: one function answers both questions, so the
			-- bubble cannot promise a different expansion from the one that fires.
			local fired = dh.resolve_combo("npdt")
			helpers.assert_eq(#rows[1].fields, #fired,
				"the bubble and the expansion must agree on how many fields there are")
			for index, field in ipairs(fired) do
				helpers.assert_eq(rows[1].fields[index], field,
					"and on which field is in which position")
			end
		end)
	end)

end)





-- ===============================================================
-- ===============================================================
-- ======= 5/ Output commit boundary ==============================
-- ===============================================================
-- ===============================================================

helpers.describe("dynamic expansions publish only committed output", function()

	local failing_injector = {
		inject = function() return { ok = false, error = "wire failed" } end,
		inject_fields = function() return { ok = false, error = "wire failed" } end,
	}

	helpers.it("declines a registered dynamic rule when injection fails", function()
		with_fixture(function()
			local fired, event = require("tests.support.dynamic_hotstrings_fixture").trigger(dh, "@p\\", "\\")
			helpers.assert_true(fired == false,
				"a failed uinput transaction must not publish a dynamic expansion")
			helpers.assert_true(event == nil,
				"a failed registered rule must not expose an event for metrics")
		end, failing_injector)
	end)

	helpers.it("declines a multi-field combo when injection fails", function()
		with_fixture(function()
			local fired, event = require("tests.support.dynamic_hotstrings_fixture").trigger(dh, "@np\\", "\\")
			helpers.assert_true(fired == false,
				"a failed multi-field transaction must not publish a combo expansion")
			helpers.assert_true(event == nil,
				"a failed combo must not expose an event for metrics")
		end, failing_injector)
	end)

end)





-- ===============================================================
-- ===============================================================
-- ======= 6/ The privacy flag every sink downstream reads =======
-- ===============================================================
-- ===============================================================

--- The event `on_trigger` hands back is what the daemon forwards to
--- `keystats.record_hotstring`, whose seventh parameter decides whether the
--- per-character synthetic record keeps the text or a placeholder. The daemon
--- passed nothing there for the whole life of this driver, so every @-tag
--- expansion — the single-letter ones included — persisted its resolved value
--- one character at a time. Fixing the caller is only half of it: the event has
--- to CARRY the answer, and only the rule's section knows it.
helpers.describe("dynamic expansion events carry the privacy verdict", function()

	helpers.it("a personal_info rule reports itself private", function()
		with_fixture(function()
			local fired, event = require("tests.support.dynamic_hotstrings_fixture").trigger(dh, "@p\\", "\\")
			-- with_fixture installs a successful output transaction so this assertion
			-- isolates the event's privacy verdict from host uinput availability.
			helpers.assert_true(fired, "'@p\\\\' must fire — the fixture maps 'p' to a filled field")
			helpers.assert_true(event ~= nil, "a fired expansion returns its event")
			helpers.assert_true(event.is_private == true,
				"'@p' resolves first_name out of personal_info.toml, so the keystats must "
					.. "receive a placeholder per character rather than the value")
		end)
	end)

	helpers.it("a date rule does not, because a date is not a secret", function()
		with_fixture(function()
			local fired, event = require("tests.support.dynamic_hotstrings_fixture").trigger(dh, "dt\\", "\\", true)
			helpers.assert_true(fired, "'dt\\\\' is a registered date rule and must fire")
			helpers.assert_true(event ~= nil, "a fired expansion returns its event")
			helpers.assert_true(event.is_private ~= true,
				"marking everything private protects nothing and would blank the dates out "
					.. "of the metrics, which is a metrics bug traded for no privacy gain")
		end)
	end)

	helpers.it("passes section-derived privacy into every injector boundary", function()
		local scalar_calls = {}
		local field_calls = {}
		local observing_injector = {
			inject = function(_count, text, is_private)
				scalar_calls[#scalar_calls + 1] = { text = text, is_private = is_private }
				return { ok = true }
			end,
			inject_fields = function(_count, values, is_private)
				field_calls[#field_calls + 1] = { values = values, is_private = is_private }
				return { ok = true }
			end,
		}

		with_fixture(function()
			local personal_fired = require("tests.support.dynamic_hotstrings_fixture").trigger(dh, "@p\\", "\\")
			local date_fired = require("tests.support.dynamic_hotstrings_fixture").trigger(dh, "dt\\", "\\", true)
			local combo_fired = require("tests.support.dynamic_hotstrings_fixture").trigger(dh, "@np\\", "\\")
			helpers.assert_true(personal_fired and date_fired and combo_fired,
				"all three real output paths must reach the observing injector")
		end, observing_injector)

		helpers.assert_eq(#scalar_calls, 2, "single rules share the scalar injection boundary")
		helpers.assert_true(scalar_calls[1].is_private == true,
			"a personal_info rule must be private before its value reaches injector logging")
		helpers.assert_true(scalar_calls[2].is_private == false,
			"a public date rule must remain diagnosable rather than being blanket-redacted")
		helpers.assert_eq(#field_calls, 1, "the multi-field combo reaches its dedicated boundary")
		helpers.assert_true(field_calls[1].is_private == true,
			"every multi-field personal combo must be private before injection")
	end)

	helpers.it("hands the retained text destination to the combo output boundary (PIL-001)", function()
		local single_publication, combo_publication
		local observing_injector = {
			inject = function(_count, _text, _private, _terminator, publication)
				single_publication = publication
				return { ok = true }
			end,
			inject_fields = function(_count, _values, _private, publication)
				combo_publication = publication
				return { ok = true }
			end,
		}
		local refused_without_destination
		with_fixture(function()
			local Fixture = require("tests.support.dynamic_hotstrings_fixture")
			helpers.assert_true(Fixture.trigger(dh, "@p\\", "\\"))
			helpers.assert_true(Fixture.trigger(dh, "@np\\", "\\"))
			refused_without_destination = dh.on_trigger("@np\\", "\\", true, nil)
		end, observing_injector)
		helpers.assert_not_nil(single_publication, "the single-field output keeps its destination")
		helpers.assert_not_nil(combo_publication,
			"the multi-field output must keep the destination captured with the trigger")
		helpers.assert_eq(refused_without_destination, false,
			"a combo without a retained destination must not write into whatever is focused")
	end)

	helpers.it("the daemon forwards the flag it is given", function()
		local path = helpers.driver_root() .. "/ergopti_hotstrings.lua"
		local fh = assert(io.open(path, "r"), "cannot open ergopti_hotstrings.lua")
		local src = fh:read("*a")
		fh:close()
		helpers.assert_contains(src, "dynamic_event.backspace_count, dynamic_event.is_private",
			"record_hotstring's seventh parameter is what redacts the synthetic record. "
				.. "The static path has always passed result.is_private; the dynamic path "
				.. "passed nothing, so the @-family wrote its values in full")
	end)

end)

restore_family_preferences()
