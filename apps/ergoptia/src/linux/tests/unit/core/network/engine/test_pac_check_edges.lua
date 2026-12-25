--- tests/unit/core/network/engine/test_pac_check_edges.lua

--- ==============================================================================
--- MODULE: PAC Verdict Boundaries
--- DESCRIPTION:
--- Fixed byte sequences at every edge of the PAC verdict: the first and last
--- code point of each UTF-8 length (RFC 3629), surrogate pairs of both UTF-16
--- byte orders (RFC 2781), the byte limit before and after conversion, and the
--- exact detail each refusal shows.
--- ==============================================================================

local helpers = require("tests.helpers")
local PacCheck = require("core.network.engine.pac_check")

local MARKER = "FindProxyForURL"
local NOT_UTF8 = "PAC is not UTF-8 (the managed download refuses it)"
local BAD_UTF16 = "PAC encoding is invalid"
local NULL = "PAC contains a null character"

--- @param text string ASCII text.
--- @param big boolean
--- @return string bytes UTF-16 without a byte-order mark.
local function utf16(text, big)
	return (text:gsub(".", function(char) return big and "\0" .. char or char .. "\0" end))
end

helpers.describe("PAC verdict: UTF-8", function()
	helpers.it("accepts the first and last code point of every length", function()
		for _, bytes in ipairs({ "\1", "\127", "\194\128", "\223\191", "\224\160\128", "\225\128\128", "\236\191\191", "\237\159\191",
			"\238\128\128", "\239\191\191", "\240\144\128\128", "\241\128\128\128", "\243\191\191\191", "\244\143\191\191" }) do
			for _, body in ipairs({ MARKER .. bytes, bytes .. MARKER }) do
				helpers.assert_eq({ PacCheck.decode(body) }, { body }, "bytes " .. table.concat({ bytes:byte(1, -1) }, " "))
			end
		end
	end)

	helpers.it("refuses overlong forms, surrogates, stray bytes and cut sequences", function()
		for _, bytes in ipairs({ "\128", "\191", "\192\128", "\193\191", "\194", "\194\127", "\194\192", "\224\159\191", "\224\160",
			"\225\128\127", "\225\128\192", "\225\192\128", "\237\160\128", "\237\191\191", "\240\143\191\191", "\240\144\128", "\244\144\128\128",
			"\245\128\128\128", "\248\144\128\128", "\255", "\159\128", "\129\128\128", "\129\128\128\128" }) do
			helpers.assert_eq({ PacCheck.decode(MARKER .. bytes) }, { nil, NOT_UTF8 }, "bytes " .. table.concat({ bytes:byte(1, -1) }, " "))
		end
		helpers.assert_eq({ PacCheck.decode(MARKER .. "\194\128\128") }, { nil, NOT_UTF8 }, "one byte too many")
	end)

	helpers.it("removes a byte-order mark and names what is empty, null or no script", function()
		helpers.assert_eq({ PacCheck.decode("\239\187\191" .. MARKER) }, { MARKER })
		helpers.assert_eq({ PacCheck.decode("\239\187\191") }, { nil, "PAC is empty" })
		helpers.assert_eq({ PacCheck.decode("") }, { nil, "PAC is empty" })
		helpers.assert_eq({ PacCheck.decode(nil) }, { nil, "PAC is empty" })
		helpers.assert_eq({ PacCheck.decode(MARKER .. "\0") }, { nil, NULL })
		helpers.assert_eq({ PacCheck.decode("\0" .. MARKER) }, { nil, NULL })
		helpers.assert_eq({ PacCheck.decode("findproxyforurl") }, { nil, "PAC does not define FindProxyForURL" })
	end)

	helpers.it("bounds the downloaded bytes at one mebibyte", function()
		local body = MARKER .. string.rep(" ", 1048576 - #MARKER)
		helpers.assert_true((PacCheck.decode(body)) == body, "exactly the limit")
		helpers.assert_eq({ PacCheck.decode(body .. " ") }, { nil, "PAC is 1048577 bytes, over the 1048576 byte limit" })
	end)
end)

helpers.describe("PAC verdict: UTF-16", function()
	for _, order in ipairs({ { name = "little", mark = "\255\254" }, { name = "big", mark = "\254\255", big = true } }) do
		--- @param high number
		--- @param low number
		--- @return string
		local function unit(high, low) return order.big and string.char(high, low) or string.char(low, high) end
		local script = utf16(MARKER, order.big)

		helpers.it("converts every plane from " .. order.name .. "-endian units", function()
			for _, case in ipairs({ { unit(0, 0xE9), "\195\169" }, { unit(0x20, 0xAC), "\226\130\172" }, { unit(0xD7, 0xFF), "\237\159\191" },
				{ unit(0xE0, 0), "\238\128\128" }, { unit(0xD8, 0) .. unit(0xDC, 0), "\240\144\128\128" },
				{ unit(0xD8, 0x3D) .. unit(0xDE, 0), "\240\159\152\128" }, { unit(0xDB, 0xFF) .. unit(0xDF, 0xFF), "\244\143\191\191" } }) do
				helpers.assert_eq({ PacCheck.decode(order.mark .. case[1] .. script) }, { case[2] .. MARKER })
			end
		end)

		helpers.it("refuses unpaired " .. order.name .. "-endian surrogates", function()
			for _, bytes in ipairs({ unit(0xD8, 0), unit(0xDB, 0xFF), unit(0xDC, 0), unit(0xDF, 0xFF), unit(0xDC, 0) .. unit(0xDC, 0), unit(0xD8, 0) .. unit(0xDB, 0xFF),
				unit(0xD8, 0) .. unit(0xE0, 0) }) do
				helpers.assert_eq({ PacCheck.decode(order.mark .. script .. bytes) }, { nil, BAD_UTF16 })
			end
		end)
	end

	helpers.it("names half a unit, a null character and an empty script", function()
		helpers.assert_eq({ PacCheck.decode("\255\254" .. utf16(MARKER) .. "x") }, { nil, "PAC UTF-16 has an incomplete code unit" })
		helpers.assert_eq({ PacCheck.decode("\255\254\0\0\0\216") }, { nil, NULL }, "the first defect is the one named")
		helpers.assert_eq({ PacCheck.decode("\255\254") }, { nil, "PAC is empty" })
	end)

	helpers.it("bounds the converted script too, whose characters may grow", function()
		-- U+20AC takes two bytes in UTF-16 and three in UTF-8: 349520 of them
		-- and one space beside the 15 letters of the marker make 1048576 bytes.
		local euros = string.rep("\172\32", 349520)
		local whole = PacCheck.decode("\255\254" .. utf16(MARKER .. " ") .. euros)
		helpers.assert_eq(whole and #whole, 1048576)
		helpers.assert_eq({ PacCheck.decode("\255\254" .. utf16(MARKER .. "  ") .. euros) },
			{ nil, "PAC normalized UTF-8 is over the byte limit" })
	end)
end)

helpers.describe("PAC verdict: the answer of the download", function()
	helpers.it("names the HTTP status, or the transport's own reason", function()
		helpers.assert_eq({ PacCheck.judge(404, MARKER) }, { "error", "PAC download: HTTP 404" })
		helpers.assert_eq({ PacCheck.judge(1, MARKER, "ignored") }, { "error", "PAC download: HTTP 1" })
		helpers.assert_eq({ PacCheck.judge(0, nil, "timed out") }, { "error", "PAC download failed: timed out" })
		for _, unusable in ipairs({ false, "", 28 }) do
			helpers.assert_eq({ PacCheck.judge(nil, nil, unusable) }, { "error", "PAC download failed" })
		end
	end)

	helpers.it("describes a usable script by its downloaded size and encoding", function()
		helpers.assert_eq({ PacCheck.judge("200", MARKER) }, { "ok", "HTTP 200, 15 bytes, UTF-8, FindProxyForURL found" })
		helpers.assert_eq({ PacCheck.judge(200, "\255\254" .. utf16(MARKER)) }, { "ok", "HTTP 200, 32 bytes, UTF-16, FindProxyForURL found" })
		helpers.assert_eq({ PacCheck.judge(200, "\254\255" .. utf16(MARKER, true)) },
			{ "ok", "HTTP 200, 32 bytes, UTF-16, FindProxyForURL found" })
		helpers.assert_eq({ PacCheck.judge(200, "") }, { "error", "PAC is empty" })
	end)

	helpers.it("says what a driver that falls back does next", function()
		helpers.assert_eq(PacCheck.with_direct_fallback("PAC is empty"), "PAC is empty; downloads then try a direct connection")
	end)
end)

helpers.describe("PAC address of scutil --proxy", function()
	local URL = "http://pac.example/proxy.pac"

	helpers.it("reads the address only while automatic configuration is on", function()
		helpers.assert_eq(PacCheck.url_from_scutil("  ProxyAutoConfigEnable : 1\n  ProxyAutoConfigURLString : " .. URL .. "\n"), URL)
		helpers.assert_nil(PacCheck.url_from_scutil("  ProxyAutoConfigEnable : 0\n  ProxyAutoConfigURLString : " .. URL .. "\n"))
		helpers.assert_nil(PacCheck.url_from_scutil("  ProxyAutoConfigEnable : 1\n"))
		helpers.assert_nil(PacCheck.url_from_scutil(nil))
	end)
end)
