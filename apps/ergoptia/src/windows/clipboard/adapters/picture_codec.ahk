; clipboard/adapters/picture_codec.ahk

; ==============================================================================
; MODULE: Clipboard Picture Codec
; DESCRIPTION:
; Turns the bitmap an application puts on the clipboard (CF_DIB) into the PNG
; the clipboard history keeps, and a kept PNG back into a bitmap for the
; applications that read nothing else. Windows Imaging Component does both, in
; memory: no picture is ever written to a file in clear.
;
; FEATURES & RATIONALE:
; 1. Encoding goes band by band: a full-screen capture takes hundreds of
;    milliseconds, during which no hotkey would answer. The owner calls Next
;    from a timer until the picture is whole.
; 2. CF_DIB says nothing about transparency, so its fourth byte is not read as
;    one: a capture whose bytes are all zero there would come out empty.
; ==============================================================================

#Requires AutoHotkey v2.0

global CLIPBOARD_WIC_FACTORY := "{cacaf262-9370-4615-a13b-9f5539da4c0a}"
global CLIPBOARD_WIC_IID_FACTORY := "{ec5ec8a9-c395-4314-9c77-54d7a935ff70}"
global CLIPBOARD_WIC_PNG := "{1b7cfaf4-713f-473c-bbcd-6137425faeaf}"
global CLIPBOARD_WIC_BGR24 := "{6fddc324-4e03-4bfe-b185-3d77768dc90c}"
; WICBitmapTransformFlipVertical, WICBitmapEncoderNoCache.
global CLIPBOARD_WIC_FLIP_VERTICAL := 0x10 ; system-api: WIC
global CLIPBOARD_WIC_NO_CACHE := 2 ; system-api: WIC
; The sizes of BITMAPFILEHEADER and BITMAPINFOHEADER.
global CLIPBOARD_BMP_FILE_HEADER := 14 ; system-api: GDI
global CLIPBOARD_BMP_INFO_HEADER := 40 ; system-api: GDI





; ==========================
; ==========================
; ======= 1/ Parsing =======
; ==========================
; ==========================

; A GUID as its 16 bytes.
_ClipboardCodec_Guid(Text) {
	Guid := Buffer(16)
	if DllCall("Ole32\CLSIDFromString", "WStr", Text, "Ptr", Guid, "Int")
		throw ValueError("Not a GUID.", , Text)
	return Guid
}

/**
 * The size of a CF_DIB, read from its header.
 * @param {Integer} Pointer Its first byte.
 * @param {Integer} Size Its bytes.
 * @returns {Object|Integer} { width, height, offset: where its pixels begin }, or
 *   0 when it is no bitmap this codec reads.
 */
ClipboardCodec_DibShape(Pointer, Size) {
	global CLIPBOARD_BMP_INFO_HEADER
	static BI_BITFIELDS := 3, BI_ALPHABITFIELDS := 6
	if Size < CLIPBOARD_BMP_INFO_HEADER
		return 0
	Header := NumGet(Pointer, 0, "UInt"), Width := NumGet(Pointer, 4, "Int"), Height := Abs(NumGet(Pointer, 8, "Int"))
	Depth := NumGet(Pointer, 14, "UShort"), Compression := NumGet(Pointer, 16, "UInt"), Colors := NumGet(Pointer, 32, "UInt")
	if Header < CLIPBOARD_BMP_INFO_HEADER || Header > Size || Width <= 0 || Height <= 0
		return 0
	; The masks follow the oldest header; the later ones hold them.
	Masks := Header != CLIPBOARD_BMP_INFO_HEADER ? 0 : Compression == BI_BITFIELDS ? 12 : Compression == BI_ALPHABITFIELDS ? 16 : 0
	if !Colors && Depth <= 8
		Colors := 1 << Depth
	Offset := Header + Masks + Colors * 4
	return Offset < Size ? { width: Width, height: Height, offset: Offset } : 0
}

; The imaging factory.
_ClipboardCodec_Factory() {
	global CLIPBOARD_WIC_FACTORY, CLIPBOARD_WIC_IID_FACTORY
	return ComObject(CLIPBOARD_WIC_FACTORY, CLIPBOARD_WIC_IID_FACTORY)
}

; Calls a method that hands an interface out.
_ClipboardCodec_Get(Method, Owner, Args*) {
	Args.Push("Ptr*", &Pointer := 0)
	ComCall(Method, Owner, Args*)
	return ComValue(13, Pointer)
}

; The first picture of an encoded file held in memory, as 24-bit pixels. The
; bytes must outlive what is returned.
_ClipboardCodec_Pixels(Factory, Bytes) {
	global CLIPBOARD_WIC_BGR24
	; IWICImagingFactory::CreateStream, IWICStream::InitializeFromMemory.
	Stream := _ClipboardCodec_Get(14, Factory)
	ComCall(16, Stream, "Ptr", Bytes, "UInt", Bytes.Size)
	; CreateDecoderFromStream, IWICBitmapDecoder::GetFrame.
	Decoder := _ClipboardCodec_Get(4, Factory, "Ptr", Stream, "Ptr", 0, "UInt", 0)
	Frame := _ClipboardCodec_Get(13, Decoder, "UInt", 0)
	; CreateFormatConverter, IWICFormatConverter::Initialize.
	Converter := _ClipboardCodec_Get(10, Factory)
	ComCall(8, Converter, "Ptr", Frame, "Ptr", _ClipboardCodec_Guid(CLIPBOARD_WIC_BGR24), "UInt", 0, "Ptr", 0, "Double", 0,
		"UInt", 0)
	return Converter
}





; ===========================
; ===========================
; ======= 2/ To a PNG =======
; ===========================
; ===========================

/**
 * One CF_DIB being turned into a PNG.
 */
class ClipboardPngEncoder {
	/**
	 * @param {Buffer} File A BMP file in memory: 14 free bytes, then the CF_DIB.
	 * @throws {Error} When it is not a bitmap Windows reads.
	 */
	__New(File) {
		global CLIPBOARD_BMP_FILE_HEADER, CLIPBOARD_WIC_PNG, CLIPBOARD_WIC_BGR24, CLIPBOARD_WIC_NO_CACHE
		Shape := ClipboardCodec_DibShape(File.Ptr + CLIPBOARD_BMP_FILE_HEADER, File.Size - CLIPBOARD_BMP_FILE_HEADER)
		if !Shape
			throw ValueError("The copied bitmap has no readable header.")
		; BITMAPFILEHEADER: « BM », the size, two reserved words, where the pixels begin.
		NumPut("UShort", 0x4D42, "UInt", File.Size, "UInt", 0, "UInt", CLIPBOARD_BMP_FILE_HEADER + Shape.offset, File)
		this.File := File, this.Width := Shape.width, this.Height := Shape.height, this.Line := 0
		Factory := _ClipboardCodec_Factory()
		this.Pixels := _ClipboardCodec_Pixels(Factory, File)
		DllCall("Ole32\CreateStreamOnHGlobal", "Ptr", 0, "Int", true, "Ptr*", &Pointer := 0, "HRESULT")
		this.Stream := ComValue(13, Pointer)
		; CreateEncoder, IWICBitmapEncoder::Initialize and CreateNewFrame.
		this.Encoder := _ClipboardCodec_Get(8, Factory, "Ptr", _ClipboardCodec_Guid(CLIPBOARD_WIC_PNG), "Ptr", 0)
		ComCall(3, this.Encoder, "Ptr", this.Stream, "UInt", CLIPBOARD_WIC_NO_CACHE)
		ComCall(10, this.Encoder, "Ptr*", &Pointer := 0, "Ptr", 0)
		this.Frame := ComValue(13, Pointer)
		; IWICBitmapFrameEncode::Initialize, SetSize, SetPixelFormat.
		ComCall(3, this.Frame, "Ptr", 0)
		ComCall(4, this.Frame, "UInt", this.Width, "UInt", this.Height)
		ComCall(6, this.Frame, "Ptr", _ClipboardCodec_Guid(CLIPBOARD_WIC_BGR24))
	}

	/**
	 * Encodes the next lines.
	 * @returns {Buffer|Integer} The PNG once it is whole, 0 before.
	 */
	Next() {
		Pixels := TimingsGet("adapters", "clipboard_history_band_pixels")
		Stride := (this.Width * 3 + 3) & ~3
		Lines := Min(Max(1, Pixels // this.Width), this.Height - this.Line)
		; IWICBitmapSource::CopyPixels, IWICBitmapFrameEncode::WritePixels.
		Band := Buffer(Stride * Lines), Rect := Buffer(16)
		NumPut("Int", 0, "Int", this.Line, "Int", this.Width, "Int", Lines, Rect)
		ComCall(7, this.Pixels, "Ptr", Rect, "UInt", Stride, "UInt", Band.Size, "Ptr", Band)
		ComCall(10, this.Frame, "UInt", Lines, "UInt", Stride, "UInt", Band.Size, "Ptr", Band)
		this.Line += Lines
		if this.Line < this.Height
			return 0
		ComCall(12, this.Frame), ComCall(11, this.Encoder)
		; IStream::Seek to its end tells the size: the memory behind it is larger.
		ComCall(5, this.Stream, "Int64", 0, "UInt", 2, "Int64*", &Size := 0)
		DllCall("Ole32\GetHGlobalFromStream", "Ptr", this.Stream, "Ptr*", &Memory := 0, "HRESULT")
		Png := Buffer(Size), Pointer := DllCall("Kernel32\GlobalLock", "Ptr", Memory, "Ptr")
		DllCall("RtlMoveMemory", "Ptr", Png, "Ptr", Pointer, "UPtr", Size)
		DllCall("Kernel32\GlobalUnlock", "Ptr", Memory)
		return Png
	}
}





; ==============================
; ==============================
; ======= 3/ To a bitmap =======
; ==============================
; ==============================

/**
 * A picture as the CF_DIB older applications paste: 24-bit pixels, bottom up.
 * @param {Buffer} Bytes A PNG, or another picture Windows reads.
 * @returns {Buffer}
 * @throws {Error} When Windows does not read it.
 */
ClipboardCodec_Dib(Bytes) {
	global CLIPBOARD_WIC_FLIP_VERTICAL, CLIPBOARD_BMP_INFO_HEADER
	Factory := _ClipboardCodec_Factory()
	Pixels := _ClipboardCodec_Pixels(Factory, Bytes)
	; CreateBitmapFlipRotator, IWICBitmapFlipRotator::Initialize, GetSize.
	Flipped := _ClipboardCodec_Get(13, Factory)
	ComCall(8, Flipped, "Ptr", Pixels, "UInt", CLIPBOARD_WIC_FLIP_VERTICAL)
	ComCall(3, Flipped, "UInt*", &Width := 0, "UInt*", &Height := 0)
	Stride := (Width * 3 + 3) & ~3
	Dib := Buffer(CLIPBOARD_BMP_INFO_HEADER + Stride * Height, 0)
	NumPut("UInt", CLIPBOARD_BMP_INFO_HEADER, "Int", Width, "Int", Height, "UShort", 1, "UShort", 24, "UInt", 0,
		"UInt", Stride * Height, Dib)
	ComCall(7, Flipped, "Ptr", 0, "UInt", Stride, "UInt", Stride * Height, "Ptr", Dib.Ptr + CLIPBOARD_BMP_INFO_HEADER)
	return Dib
}
