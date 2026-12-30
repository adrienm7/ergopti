--- tests/unit/platform/system/vision/test_png_codec_format.lua

--- ==============================================================================
--- MODULE: PNG Files, Byte By Byte
--- DESCRIPTION:
--- Files written here chunk by chunk, so that each case breaks one thing the
--- format demands: the header's fields, the palette's reach, a chunk cut short
--- or pixels that do not fill the picture. The encoder's file is read back with
--- a reader that shares nothing with it.
--- ==============================================================================

-- The fixtures compute their checksums with LuaJIT's bit library; the driver runs on LuaJIT.
if not pcall(require, "bit") then return end

local helpers = require("tests.helpers")
local bit = require("bit")
local ffi = require("ffi")
local Base64 = require("core.lifecycle.engine.compat.base64")
local Codec = require("platform.system.vision.png_codec")

local SIGNATURE = "\137PNG\r\n\26\n"
local UNREADABLE = "template_unreadable"

--- A big-endian 32-bit integer.
local function be32(value)
	return string.char(bit.band(bit.rshift(value, 24), 255), bit.band(bit.rshift(value, 16), 255),
		bit.band(bit.rshift(value, 8), 255), bit.band(value, 255))
end

--- The CRC-32 the PNG specification asks for.
local function crc32(text)
	local crc = -1
	for index = 1, #text do
		crc = bit.bxor(crc, text:byte(index))
		for _ = 1, 8 do crc = bit.bxor(bit.rshift(crc, 1), bit.band(crc, 1) == 1 and 0xEDB88320 or 0) end
	end
	return bit.bnot(crc)
end

local function chunk(kind, body) return be32(#body) .. kind .. body .. be32(crc32(kind .. body)) end

--- A zlib stream holding the bytes as they are (one stored block).
local function stored(raw)
	local low, high = 1, 0
	for index = 1, #raw do
		low = (low + raw:byte(index)) % 65521
		high = (high + low) % 65521
	end
	local size = string.char(#raw % 256, math.floor(#raw / 256))
	return "\120\1\1" .. size .. string.char(255 - #raw % 256, 255 - math.floor(#raw / 256)) .. raw
		.. be32(bit.bor(bit.lshift(high, 16), low))
end

--- A PNG with some of its parts replaced.
--- @param parts table { width, height, depth, colour, interlace, raw, idat, ihdr, palette, tail }
local function png(parts)
	local header = parts.ihdr or (be32(parts.width or 2) .. be32(parts.height or 1)
		.. string.char(parts.depth or 8, parts.colour or 0, 0, 0, parts.interlace or 0))
	return SIGNATURE .. chunk("IHDR", header) .. (parts.palette and chunk("PLTE", parts.palette) or "")
		.. (parts.idat or chunk("IDAT", stored(parts.raw or "\0\10\20"))) .. (parts.tail or chunk("IEND", ""))
end

--- Checks the pixels a file decodes to.
local function assert_pixels(bytes, expected, promise)
	local image, reason = Codec.decode_gray(bytes, 100)
	helpers.assert_true(image ~= nil, promise .. ": " .. tostring(reason))
	helpers.assert_eq(table.concat(image.pixels, ","), expected, promise)
end

--- Checks that a file is refused as unreadable.
local function assert_unreadable(bytes, promise, bound)
	local image, reason = Codec.decode_gray(bytes, bound or 100)
	helpers.assert_nil(image, promise)
	helpers.assert_eq(reason, UNREADABLE, promise)
end

helpers.describe("png format: what is read", function()
	helpers.it("undoes the predicting filters, ties included", function()
		-- Written by a separate Python encoder over few, close values, so that the
		-- Paeth predictor meets each of its ties; the last one walks the filters backwards.
		assert_pixels(Base64.decode("iVBORw0KGgoAAAANSUhEUgAAAAcAAAAGCAAAAAAqZduqAAAAMUlEQVR42gXBARaAIAhEQZb+A7v/YUtDbIY1Zu4CzdM2ilghObRfT7yJvrg9m4OVyX/CHBA0YNaGdQAAAABJRU5ErkJggg=="),
			"250,2,251,2,255,251,255,251,251,250,0,255,3,255,1,251,0,1,0,2,3,255,1,3,250,0,250,1,0,251,1,3,2,1,255,255,3,1,255,255,0,1", "Paeth")
		assert_pixels(Base64.decode("iVBORw0KGgoAAAANSUhEUgAAAAYAAAAFCAAAAABDM8I6AAAAK0lEQVR42mP+VdvGwMjA3MTC8K+RkbmhibGJ4SdzTW0zwy925rbm/0yt/wHGogydlnDIIAAAAABJRU5ErkJggg=="),
			"250,250,3,1,1,0,255,0,1,255,1,1,255,1,2,2,1,250,251,251,1,1,251,1,3,2,0,2,3,1", "average")
		assert_pixels(Base64.decode("iVBORw0KGgoAAAANSUhEUgAAAAQAAAAFCAYAAABirU3bAAAAYElEQVR42gFVAKr/BEqHIalQeox4BLTv1QOpWvsDNdpztz2/ccAR/7IBac3nUAIjzy2qyR4u5txS2UdTUlUPAa6NL5/0DyuJqgKdKsyL2L4AebCA6ddKHBD8q2pCQ9M2VpwsJ5aVcaH0AAAAAElFTkSuQmCC"),
			"105,66,171,131,59,177,169,72,196,183,81,155,140,150,144,55,154,111,188,150", "RGBA under every filter")
	end)

	helpers.it("keeps the Paeth order when two neighbours are as near", function()
		assert_pixels(png({ height = 2, raw = "\0\10\11" .. "\4\254\0" }), "10,11,8,8", "the left one before the corner")
		assert_pixels(png({ height = 2, raw = "\0\10\8" .. "\4\1\0" }), "10,8,11,8", "the upper one before the corner")
	end)

	helpers.it("reads a picture one pixel wide and one wider than two bytes count", function()
		assert_pixels(png({ width = 1, height = 2, raw = "\0\7\0\9" }), "7,9", "one column")
		local wide = { width = 65537, height = 1, pixels = {} }
		for index = 1, wide.width do wide.pixels[index] = index % 251 end
		helpers.assert_eq(Codec.decode_gray(assert(Codec.encode_gray(wide)), wide.width).width, wide.width)
	end)

	helpers.it("joins the picture's data chunks and passes over the others", function()
		local data = stored("\0\10\20")
		local split = chunk("IDAT", data:sub(1, 5)) .. chunk("tEXt", "Comment\0a note") .. chunk("IDAT", data:sub(6))
		assert_pixels(png({ idat = split }), "10,20", "data in two chunks")
		assert_pixels(png({ tail = "" }), "10,20", "a file that ends after its last whole chunk")
		assert_pixels(png({ tail = chunk("IEND", "") .. "bytes appended by a tool" }), "10,20", "nothing is read past the end")
	end)

	helpers.it("passes over a chunk longer than three bytes count", function()
		-- Its checksum is not read, and computing one over 16 MiB would take seconds.
		local size = 2 ^ 24
		local long = be32(size) .. "zzZz" .. string.rep("\0", size) .. "\0\0\0\0"
		assert_pixels(png({ idat = long .. chunk("IDAT", stored("\0\10\20")) }), "10,20", "a long note of another program")
	end)

	helpers.it("accepts a picture that fills its pixel bound exactly", function()
		helpers.assert_true(Codec.decode_gray(png({}), 2) ~= nil)
		assert_unreadable(png({}), "one pixel over the bound", 1)
	end)
end)

helpers.describe("png format: what is refused", function()
	helpers.it("refuses a header this codec does not read", function()
		local cases = {
			["16 bits per channel"] = { depth = 16 }, ["interlaced"] = { interlace = 1 }, ["an unknown colour type"] = { colour = 1 },
			["a palette picture without its palette"] = { colour = 3, raw = "\0\0\0" },
			["no column"] = { width = 0, raw = "\0" }, ["no row"] = { height = 0, raw = "" },
			["a header cut short"] = { ihdr = be32(2) .. be32(1) .. "\8\0\0\0" },
			["a header too long"] = { ihdr = be32(2) .. be32(1) .. "\8\0\0\0\0\0" },
		}
		for promise, parts in pairs(cases) do assert_unreadable(png(parts), promise) end
		assert_unreadable(SIGNATURE .. chunk("IDAT", stored("\0\10\20")) .. chunk("IEND", ""), "no header at all")
	end)

	helpers.it("reads every byte of a size before comparing it to the bound", function()
		for _, high in ipairs({ 16777216, 65536, 256 }) do
			assert_unreadable(png({ width = high + 2 }), "a width of " .. (high + 2) .. " is not 2")
			assert_unreadable(png({ height = high + 1 }), "a height of " .. (high + 1) .. " is not 1")
		end
		assert_unreadable(png({ width = 16777217, raw = "\0" .. ("\5"):rep(257) }), "nor is the highest byte the second one", 300)
	end)

	helpers.it("refuses pixels that do not fill the picture exactly", function()
		assert_unreadable(png({ raw = "\0\10" }), "a pixel short")
		assert_unreadable(png({ raw = "\0\10\20\30" }), "a pixel too many")
		assert_unreadable(png({ idat = chunk("IDAT", "no stream") }), "no zlib stream")
		assert_unreadable(png({ raw = "\5\10\20" }), "a row filter that does not exist")
	end)

	helpers.it("refuses a colour outside the palette", function()
		local palette = "\10\10\10\20\20\20"
		assert_pixels(png({ colour = 3, palette = palette, raw = "\0\0\1" }), "10,20", "the palette's last colour")
		assert_unreadable(png({ colour = 3, palette = palette, raw = "\0\0\2" }), "one past it")
		assert_unreadable(png({ colour = 3, palette = palette .. "\30\30", raw = "\0\0\2" }), "a colour with a channel short")
	end)

	helpers.it("(png-cut-chunk) refuses a file cut anywhere inside a chunk", function()
		local whole = png({ tail = "" })
		local data = #chunk("IDAT", stored("\0\10\20"))
		for cut = 1, data - 1 do
			assert_unreadable(whole:sub(1, #whole - cut), cut .. " bytes missing")
		end
		assert_unreadable(png({ tail = "\0\0\0\0IEND\174" }), "the end marker cut in its checksum")
		assert_unreadable(png({ tail = "\0" }), "one byte of the next chunk")
	end)

	helpers.it("refuses what is no PNG and asks for a bound", function()
		assert_unreadable(nil, "no bytes")
		assert_unreadable("\137PNG\r\n\26\r" .. png({}):sub(9), "a signature a transfer changed")
		for _, bound in ipairs({ 0, -1, "100", false }) do
			local refusal = helpers.assert_throws(function() Codec.decode_gray(png({}), bound) end, "bound " .. tostring(bound))
			helpers.assert_contains(tostring(refusal), "needs a pixel bound")
		end
	end)
end)

helpers.describe("png format: what is written", function()
	helpers.it("writes a gray 8-bit file whose chunks another reader accepts", function()
		local pixels = {}
		for index = 1, 300 * 2 do pixels[index] = (index * 37) % 256 end
		local bytes = assert(Codec.encode_gray({ width = 300, height = 2, pixels = pixels }))
		helpers.assert_eq(bytes:sub(1, 8), SIGNATURE)
		helpers.assert_eq(bytes:sub(9, 33), chunk("IHDR", "\0\0\1\44\0\0\0\2\8\0\0\0\0"), "300 by 2, 8-bit gray, not interlaced")
		helpers.assert_eq(bytes:sub(-12), chunk("IEND", ""))
		local data = bytes:sub(42, -17)
		helpers.assert_eq(bytes:sub(34, -13), chunk("IDAT", data), "one data chunk with its size and checksum")
		helpers.assert_eq(data:sub(1, 2), "\120\1", "zlib's fastest level: a capture is written while the user waits")
		helpers.assert_eq(Codec.decode_gray(bytes, 600), { width = 300, height = 2, pixels = pixels })
	end)

	helpers.it("writes the checksum of any header in full", function()
		local pixels = {}
		for index = 1, 297 * 49 do pixels[index] = 0 end
		local bytes = assert(Codec.encode_gray({ width = 297, height = 49, pixels = pixels }))
		helpers.assert_eq(bytes:sub(30, 33), "\163\0\0\28", "a checksum just over a multiple of its highest byte")
	end)

	helpers.it("needs an image", function()
		for _, image in ipairs({ "pixels", {} }) do
			local refusal = helpers.assert_throws(function() Codec.encode_gray(image) end, "no image")
			helpers.assert_contains(tostring(refusal), "needs an image")
		end
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ The system's zlib ============
-- =========================================
-- =========================================

--- Runs a body over a private codec whose FFI is the given stand-in.
--- @param replacement table|nil nil for an interpreter that has no FFI.
local function with_ffi(replacement, body)
	local loaded, preload = package.loaded.ffi, package.preload.ffi
	local private = helpers.fresh_module("platform.system.vision.png_codec")
	package.loaded.ffi = replacement
	if not replacement then package.preload.ffi = function() error("no FFI in this interpreter") end end
	local ok, failure = pcall(body, private)
	package.loaded.ffi, package.preload.ffi = loaded, preload
	if not ok then error(failure, 0) end
end

--- The real FFI over a zlib some functions of which are replaced.
--- @param overrides table|false false for a machine without zlib.
--- @return table ffi, table asked The library names loaded, in order.
local function scripted_ffi(overrides)
	local asked = {}
	return setmetatable({ load = function(name)
		asked[#asked + 1] = name
		if not overrides then error("libz.so.1: cannot open shared object file") end
		return setmetatable(overrides, { __index = ffi.load(name) })
	end }, { __index = ffi }), asked
end

helpers.describe("png format: the system's zlib", function()
	local image = { width = 2, height = 1, pixels = { 10, 20 } }

	helpers.it("says that no capture is possible without it", function()
		local without_zlib = scripted_ffi(false)
		for promise, replacement in pairs({ ["no FFI"] = false, ["no zlib"] = without_zlib }) do
			with_ffi(replacement or nil, function(private)
				local decoded, reason = private.decode_gray(png({}), 100)
				helpers.assert_nil(decoded, promise)
				helpers.assert_eq(reason, "capture_unavailable", promise)
				local encoded, refusal = private.encode_gray(image)
				helpers.assert_nil(encoded, promise)
				helpers.assert_eq(refusal, "capture_unavailable", promise)
			end)
		end
	end)

	helpers.it("loads it once, by the name every distribution ships", function()
		local replacement, asked = scripted_ffi({})
		with_ffi(replacement, function(private)
			local bytes = assert(private.encode_gray(image))
			helpers.assert_eq(assert(private.decode_gray(bytes, 100)).pixels, { 10, 20 })
			helpers.assert_eq(asked, { "libz.so.1" })
		end)
	end)

	helpers.it("answers a refusal of zlib to compress as a refused capture", function()
		with_ffi((scripted_ffi({ compress2 = function() return -4 end })), function(private)
			local bytes, reason = private.encode_gray(image)
			helpers.assert_nil(bytes)
			helpers.assert_eq(reason, "capture_refused")
		end)
	end)
end)
