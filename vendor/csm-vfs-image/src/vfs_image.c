#define COBJMACROS
#include <windows.h>
#include <wincodec.h>
#include <stdint.h>
#include <string.h>

#define EXPORT __declspec(dllexport)
#define MAX_BYTES (64u * 1024u * 1024u)
#define MAX_DIMENSION 8192u

/* GameMaker passes the hex form of buffer_get_address(). Only the binding
 * may make these calls. It must lend live buffers for the full call. */
static uintptr_t buffer_address(const char *text)
{
    uintptr_t address = 0;
    unsigned digits = 0;
    if (!text) return 0;
    if (text[0] == '0' && (text[1] == 'x' || text[1] == 'X')) text += 2;
    for (; *text; ++text) {
        unsigned c = (unsigned char)*text, digit;
        if (c >= '0' && c <= '9') digit = c - '0';
        else if ((c | 32u) >= 'a' && (c | 32u) <= 'f') digit = (c | 32u) - 'a' + 10u;
        else return 0;
        if (++digits > sizeof(address) * 2u) return 0;
        address = (address << 4) | digit;
    }
    return address >= 65536u ? address : 0;
}

static const GUID *image_format(const BYTE *bytes)
{
    if (!memcmp(bytes, "\x89PNG\r\n\x1a\n", 8)) return &GUID_ContainerFormatPng;
    if (!memcmp(bytes, "GIF87a", 6) || !memcmp(bytes, "GIF89a", 6)) return &GUID_ContainerFormatGif;
    if (bytes[0] == 0xff && bytes[1] == 0xd8) return &GUID_ContainerFormatJpeg;
    if (bytes[0] == 'B' && bytes[1] == 'M') return &GUID_ContainerFormatBmp;
    return NULL;
}

static double read_image(const char *input, double length, const char *output, double capacity)
{
    if (!(length >= 8 && length <= MAX_BYTES) || length != (UINT)length) return 0;
    uintptr_t src = buffer_address(input);
    UINT size = (UINT)length;
    if (!src || src > UINTPTR_MAX - size) return 0;
    uintptr_t dst = 0;
    if (output) {
        if (!(capacity >= 4 && capacity <= MAX_BYTES) || capacity != (UINT)capacity) return 0;
        dst = buffer_address(output);
        if (!dst || dst > UINTPTR_MAX - (UINT)capacity) return 0;
        if (dst < src + size && src < dst + (UINT)capacity) return 0;
    }
    const GUID *format = image_format((const BYTE *)src);
    if (!format) return 0;

    HRESULT apartment = CoInitializeEx(NULL, COINIT_MULTITHREADED);
    if (FAILED(apartment) && apartment != RPC_E_CHANGED_MODE) return 0;
    IWICImagingFactory *factory = NULL;
    IWICStream *stream = NULL;
    IWICBitmapDecoder *decoder = NULL;
    IWICBitmapFrameDecode *frame = NULL;
    IWICFormatConverter *converter = NULL;
    UINT w = 0, h = 0;
    double layout = 0;

    if (FAILED(CoCreateInstance(&CLSID_WICImagingFactory, NULL, CLSCTX_INPROC_SERVER,
                                &IID_IWICImagingFactory, (void **)&factory))) goto done;
    if (FAILED(IWICImagingFactory_CreateStream(factory, &stream))) goto done;
    if (FAILED(IWICStream_InitializeFromMemory(stream, (BYTE *)src, size))) goto done;
    if (FAILED(IWICImagingFactory_CreateDecoder(factory, format, NULL, &decoder))) goto done;
    if (FAILED(IWICBitmapDecoder_Initialize(decoder, (IStream *)stream, WICDecodeMetadataCacheOnDemand))) goto done;
    if (FAILED(IWICBitmapDecoder_GetFrame(decoder, 0, &frame))) goto done;
    if (FAILED(IWICBitmapFrameDecode_GetSize(frame, &w, &h))) goto done;
    if (!w || !h || w > MAX_DIMENSION || h > MAX_DIMENSION || w * h > MAX_BYTES / 4) goto done;
    if (output) {
        UINT bytes = w * h * 4;
        if (capacity != bytes) goto done;
        if (FAILED(IWICImagingFactory_CreateFormatConverter(factory, &converter))) goto done;
        if (FAILED(IWICFormatConverter_Initialize(converter, (IWICBitmapSource *)frame,
                    &GUID_WICPixelFormat32bppRGBA, WICBitmapDitherTypeNone, NULL, 0,
                    WICBitmapPaletteTypeCustom))) goto done;
        if (FAILED(IWICFormatConverter_CopyPixels(converter, NULL, w * 4, bytes, (BYTE *)dst))) goto done;
    }
    layout = w + 65536.0 * h;

done:
    if (converter) IWICFormatConverter_Release(converter);
    if (frame) IWICBitmapFrameDecode_Release(frame);
    if (decoder) IWICBitmapDecoder_Release(decoder);
    if (stream) IWICStream_Release(stream);
    if (factory) IWICImagingFactory_Release(factory);
    if (SUCCEEDED(apartment)) CoUninitialize();
    return layout;
}

EXPORT double csm_vfs_image_version(void) { return 1; }

EXPORT double csm_vfs_image_layout(const char *input, double length)
{
    return read_image(input, length, NULL, 0);
}

EXPORT double csm_vfs_image_decode(const char *input, double length, const char *output, double capacity)
{
    return output ? read_image(input, length, output, capacity) : 0;
}
