--- tests/unit/diagnostics/engine/field_check/behaviour/test_probes_parsers_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check, Probe Parsers Behaviour
--- DESCRIPTION:
--- The pure readers of the field probes: identities, tool outputs, the XML
--- normaliser, the SQLite URI, the loopback request and the text shape, each
--- at the inputs that decide between two answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Identifiers = require("core.text._generated.identifiers")
local Probes = require("diagnostics.engine.field_check.probes")

helpers.describe("field probes: identities", function()
	helpers.it("names the declared role of a bundle identifier", function()
		local seen = 0
		for role, declared in pairs(Identifiers.bundle_ids) do
			helpers.assert_eq(Probes.classify_bundle_id(declared), role)
			seen = seen + 1
		end
		helpers.assert_true(seen > 0)
		helpers.assert_eq(Probes.classify_bundle_id("com.example.nobody"), "other")
		for _, none in ipairs({ "", 3, false }) do helpers.assert_eq(Probes.classify_bundle_id(none), "none") end
		helpers.assert_eq(Probes.classify_bundle_id(nil), "none")
	end)

	helpers.it("reads the signing identity in order of strength", function()
		for _, case in ipairs({
			{ "code object is not signed at all\nSignature=adhoc", "unsigned" },
			{ "Signature=adhoc\nTeamIdentifier=ABC", "adhoc" },
			{ "Authority=X\nTeamIdentifier=ABC123", "team:ABC123" },
			{ "Authority=Self\nTeamIdentifier=not set", "certificate" },
			{ "TeamIdentifier=not set", "adhoc" },
			{ "Authority=\n", "unknown" },
			{ "", "unknown" },
		}) do
			helpers.assert_eq(Probes.parse_signing_identity(case[1]), case[2], case[1])
		end
		helpers.assert_eq(Probes.parse_signing_identity(nil), "unknown")
	end)
end)

helpers.describe("field probes: timer and hold tokens", function()
	helpers.it("takes the first phase of the list", function()
		helpers.assert_eq(Probes.phase_token("a.b_1=12.7 ms, c=3.0 ms"), "a.b_1:12")
		for _, none in ipairs({ "", "a=", "=1", "a b=1" }) do helpers.assert_eq(Probes.phase_token(none), "none", none) end
		helpers.assert_eq(Probes.phase_token(nil), "none")
	end)

	helpers.it("names a hold site by file and line", function()
		helpers.assert_eq(Probes.hold_site_token("/Users/x/a.lua:9"), "a:9")
		for _, bad in ipairs({ "a.lua", "a.py:3", "a.lua:x" }) do
			helpers.assert_eq(Probes.hold_site_token(bad), "unknown", bad)
		end
		helpers.assert_eq(Probes.hold_site_token(nil), "unknown")
	end)
end)

helpers.describe("field probes: the XML reader", function()
	helpers.it("downgrades the 1.1 declaration and replaces only control references", function()
		helpers.assert_eq(Probes.keylayout_as_xml10('<?xml version="1.1"?>x'), '<?xml version="1.0"?>x')
		helpers.assert_eq(Probes.keylayout_as_xml10("  <?xml version='1.1'?>"), "  <?xml version='1.0'?>")
		helpers.assert_eq(Probes.keylayout_as_xml10('<a version="1.1"/>'), '<a version="1.1"/>')
		for _, control in ipairs({ "&#x1;", "&#1;", "&#31;", "&#x1F;", "&#X1f;", "&#8;", "&#11;", "&#12;", "&#14;" }) do
			helpers.assert_eq(Probes.keylayout_as_xml10(control), "&#x20;", control)
		end
		for _, kept in ipairs({ "&#0;", "&#9;", "&#10;", "&#13;", "&#32;", "&#x9;", "&#xA;", "&#xD;", "&#x20;",
			"&#65;" }) do
			helpers.assert_eq(Probes.keylayout_as_xml10(kept), kept, kept)
		end
	end)

	helpers.it("leaves UTF-16 bytes alone", function()
		for _, mark in ipairs({ "\254\255", "\255\254" }) do
			local text = mark .. "&#1;"
			helpers.assert_eq(Probes.keylayout_as_xml10(text), text)
		end
	end)

	helpers.it("names each xmllint cause", function()
		for _, case in ipairs({
			{ "xmlParseCharRef: x", "char_ref" }, { "Unsupported version '1.1'", "xml_version" },
			{ "Opening and ending tag mismatch", "tag_mismatch" }, { "Premature end of data", "truncated" },
			{ "Document is empty", "empty_input" }, { "Start tag expected", "no_root" },
			{ "Extra content at the end", "trailing_content" }, { "Entity 'x'", "entity" },
			{ "unknown encoding", "encoding" }, { "AttValue: ' expected", "attribute" },
			{ "something else", "not_well_formed" },
		}) do
			helpers.assert_eq(Probes.xml_refusal(case[1]), case[2], case[1])
		end
		helpers.assert_eq(Probes.xml_refusal("xmlParseCharRef Entity"), "char_ref")
		helpers.assert_eq(Probes.xml_refusal(nil), "not_well_formed")
	end)
end)

helpers.describe("field probes: requests and URIs", function()
	helpers.it("escapes each segment of the immutable URI and keeps the slashes", function()
		helpers.assert_eq(Probes.immutable_uri("/a b/c?d#e%"), "file:/a%20b/c%3Fd%23e%25?immutable=1")
		helpers.assert_eq(Probes.immutable_uri("/x/y.sqlite"), "file:/x/y.sqlite?immutable=1")
	end)

	helpers.it("builds the worker's loopback request", function()
		helpers.assert_eq(Json.decode(Probes.loopback_request(8123)), {
			version = 1, url = "http://127.0.0.1:8123/ergopti-field-probe", method = "GET", headers = {},
			timeout = 5, idle_timeout = 5, direct = true,
		})
		helpers.assert_eq(Probes.USAGE_EXIT, 64)
	end)

	helpers.it("reads the worker's status and refusal stage", function()
		local status, stage = Probes.parse_worker_head('{"status": 204}')
		helpers.assert_eq(status, 204)
		helpers.assert_nil(stage)
		status, stage = Probes.parse_worker_head('x{"native_refusal_stage" : "native_pac_download"}')
		helpers.assert_nil(status)
		helpers.assert_eq(stage, "native_pac_download")
		status, stage = Probes.parse_worker_head('{"native_refusal_stage":"other"}')
		helpers.assert_nil(stage)
		helpers.assert_nil(Probes.parse_worker_head(nil))
	end)

	helpers.it("keeps the first pass or fail line of each host and blob id", function()
		helpers.assert_eq(Probes.parse_host_lines(
			"step host_gh pass http_200\nstep host_gh fail late\nstep host_hf fail dns\nstep host_x info v\n"),
			{ gh = { state = "pass", value = "http_200" }, hf = { state = "fail", value = "dns" } })
		helpers.assert_eq(Probes.parse_blob_lines("step blob_manifest pass a\nstep blob_host info b\n"
			.. "step blob_range fail c\nstep blob_other pass d\nstep blob_range pass e\n"), {
			blob_manifest = { state = "pass", value = "a" }, blob_host = { state = "info", value = "b" },
			blob_range = { state = "fail", value = "c" },
		})
		helpers.assert_eq(Probes.parse_host_lines(nil), {})
		helpers.assert_eq(Probes.parse_blob_lines(nil), {})
	end)
end)

helpers.describe("field probes: process readers", function()
	helpers.it("reads resident size and CPU share with either decimal mark", function()
		local rss, cpu = Probes.parse_usage(" 2048  3,5\n")
		helpers.assert_eq(rss, 2048)
		helpers.assert_eq(cpu, 3.5)
		helpers.assert_eq(select(2, Probes.parse_usage("1 0.2")), 0.2)
		rss, cpu = Probes.parse_usage("x")
		helpers.assert_nil(rss)
		helpers.assert_nil(cpu)
	end)

	helpers.it("reads elapsed time with and without hours and days", function()
		helpers.assert_eq(Probes.parse_elapsed("01:05"), 65)
		helpers.assert_eq(Probes.parse_elapsed(" 02:01:05 \n"), 7265)
		helpers.assert_eq(Probes.parse_elapsed("3-02:01:05"), 3 * 86400 + 7265)
		for _, bad in ipairs({ "5", "1:2:3:4", "1::2", "", "a:b" }) do
			helpers.assert_nil(Probes.parse_elapsed(bad), bad)
		end
		helpers.assert_nil(Probes.parse_elapsed(nil))
	end)

	local VMMAP = table.concat({
		"Physical footprint:         1.5G",
		"Physical footprint (peak):  2G",
		"REGION TYPE   VIRTUAL RESIDENT DIRTY",
		"===========   ======= ========",
		"MALLOC_SMALL    100M    10M   1M",
		"Stack             8M    512K  0K",
		"Zero              1M     10M  0K",
		"===========   ======= ========",
		"TOTAL           200M    64M   1M",
		"MALLOC ZONE     VIRTUAL RESIDENT",
		"===========   ======= ========",
		"DefaultZone     999M    999M  0K",
		"===========   ======= ========",
		"TOTAL           999M    999M  0K",
	}, "\n")

	helpers.it("reads the footprint, its peak, the total and the first table's regions", function()
		helpers.assert_eq(Probes.parse_vmmap_summary(VMMAP), {
			footprint = 1536, peak = 2048, total = 64,
			regions = {
				{ name = "MALLOC_SMALL", resident = 10 },
				{ name = "Zero", resident = 10 },
				{ name = "Stack", resident = 0.5 },
			},
		})
	end)

	helpers.it("answers nothing without a footprint or a region", function()
		helpers.assert_nil(Probes.parse_vmmap_summary((VMMAP:gsub("Physical footprint:", "Physical:"))))
		helpers.assert_nil(Probes.parse_vmmap_summary("Physical footprint: 1M\n"))
		helpers.assert_nil(Probes.parse_vmmap_summary(nil))
	end)
end)

helpers.describe("field probes: the text shape", function()
	helpers.it("measures the shared start and end without overlap", function()
		helpers.assert_eq(Probes.text_shape("abcd", "abcd", "abcd"), "len_4:prefix_4:suffix_0")
		helpers.assert_eq(Probes.text_shape("abcd", "abd", "abcd"), "len_3:prefix_2:suffix_1")
		helpers.assert_eq(Probes.text_shape("aa", "aaa", "a"), "len_3:prefix_2:suffix_0:extra_typed")
		helpers.assert_eq(Probes.text_shape("abcd", "abXcd", "abcd"), "len_5:prefix_2:suffix_2:extra_other")
		helpers.assert_eq(Probes.text_shape("abcd", "abbcd", "abcd"), "len_5:prefix_2:suffix_2:extra_typed")
		helpers.assert_eq(Probes.text_shape("abcd", "abcbX", "abcd"), "len_5:prefix_3:suffix_0:extra_other")
		helpers.assert_eq(Probes.text_shape("ab", "xy", "ab"), "len_2:prefix_0:suffix_0")
	end)
end)
