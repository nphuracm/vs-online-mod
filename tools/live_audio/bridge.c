// GameMaker owns the compressed buffer. The engine's decoder may read it
// until the native worker has finished, so GML releases it after release().
#define EXPORT __declspec(dllexport)
#define MAGIC 0x56534c31
#define MAX_OGG (12u * 1024 * 1024)
#define MAX_SECONDS 600u
#define FN(type, off) ((type)(engine + (off)))
#define VAR(type, off) (*(type *)(engine + (off)))
typedef unsigned char u8;
typedef unsigned int u32;
typedef unsigned long long u64;
typedef long long i64;
typedef short i16;

// lld emits a RIP-relative reference to the payload's nominal image base.
// build.py maps its .text at 0x47000 instead of 0x1000 in the engine image.
extern u8 __ImageBase;
const int _fltused = 0; // MSVC ABI marker; no CRT is linked.
static inline u8 *base(void) { return &__ImageBase - 0x46000; }

struct Track { void *decoder; double seconds; u32 frames, rate; };
typedef void *(*OpenMemory)(const u8 *, int, int *, const void *);
typedef u32 (*Frames)(void *);
typedef int (*ReadSamples)(void *, int, i16 *, int);
typedef void (*Action)(void *);
typedef void (*YYFunction)(void *, void *, void *, int, const void *);

EXPORT double vs_live_audio_available(void) {
    u8 *engine = base();
    return VAR(void *, 0x3e4b0) != 0;
}

// external_define supports strings/reals, not pointers. Use the hex form of
// buffer_get_address(), not an address from the network or a decimal float.
static const u8 *parse_address(const char *s) {
    if (!s) return 0;
    // The pinned Win64 runner formats pointers as bare hexadecimal.
    if (s[0] == '0' && (s[1] == 'x' || s[1] == 'X')) s += 2;
    u64 n = 0;
    unsigned count = 0;
    for (; *s; ++s) {
        unsigned ch = (unsigned char)*s, digit;
        if (ch >= '0' && ch <= '9') digit = ch - '0';
        else if ((ch | 32) >= 'a' && (ch | 32) <= 'f') digit = (ch | 32) - 'a' + 10;
        else return 0;
        if (++count > 16) return 0;
        n = (n << 4) | digit;
    }
    return n >= 65536 && n < (1ull << 47) ? (const u8 *)n : 0;
}

static struct Track open_track(u8 *engine, const char *addr, double length) {
    struct Track out = {0, 0, 0, 0};
    if (!(length >= 27 && length <= MAX_OGG)) return out;
    const u8 *data = parse_address(addr);
    if (!data || data[0] != 'O' || data[1] != 'g' || data[2] != 'g' || data[3] != 'S') return out;
    void *dec = FN(OpenMemory, 0x869b)(data, (int)length, 0, 0);
    if (!dec) return out;
    const u32 *format = (const u32 *)dec;
    u32 rate = format[0], channels = format[1];
    u32 frames = FN(Frames, 0x804e)(dec);
    if (rate < 8000 || rate > 192000 || channels < 1 || channels > 6 ||
        frames == 0 || frames > rate * MAX_SECONDS || frames > 48000 * MAX_SECONDS) {
        FN(Action, 0x440d)(dec);
        return out;
    }
    return (struct Track){dec, (double)frames / rate, frames, rate};
}

static u32 pcm_rate(struct Track t) { return t.rate <= 48000 ? t.rate : 48000; }
static u32 pcm_frames(struct Track t) { return (u64)t.frames * pcm_rate(t) / t.rate; }

// Pack the frame count and the sample rate into one exact GML real. These
// exports use the decoder only, so the Custom device need not be initialized.
EXPORT double vs_live_pcm_layout(const char *addr, double length) {
    u8 *engine = base();
    struct Track track = open_track(engine, addr, length);
    if (!track.decoder) return 0;
    double layout = (double)pcm_frames(track) * 65536 + pcm_rate(track);
    FN(Action, 0x440d)(track.decoder);
    return layout;
}

EXPORT double vs_live_pcm_decode(const char *addr, double length, const char *out_addr, double capacity) {
    u8 *engine = base();
    i16 *out = (i16 *)parse_address(out_addr);
    if (!out || ((u64)out & 1)) return 0;
    struct Track track = open_track(engine, addr, length);
    if (!track.decoder) return 0;
    u32 rate = pcm_rate(track), frames = pcm_frames(track), written = 0;
    // stb_vorbis_get_samples_short_interleaved. Unlike the Custom worker
    // one-frame call, this preserves samples across small output blocks.
    ReadSamples read = FN(ReadSamples, 0x8ed3);
    if (frames != 0 && capacity == (double)frames * 4) {
        if (rate == track.rate) {
            written = read(track.decoder, 2, out, frames * 2);
        } else {
            // Average overlapping input samples for rates above GameMaker's
            // limit. Keep the original duration to within one output sample.
            i16 block[1024];
            i64 accum_l = 0, accum_r = 0;
            u32 pending = 0;
            while (written < frames) {
                int count = read(track.decoder, 2, block, 1024);
                if (count <= 0) break;
                for (int i = 0; i < count && written < frames; i++) {
                    u32 remaining = rate;
                    while (remaining && written < frames) {
                        u32 take = track.rate - pending;
                        if (take > remaining) take = remaining;
                        accum_l += (i64)block[2 * i] * take;
                        accum_r += (i64)block[2 * i + 1] * take;
                        remaining -= take;
                        pending += take;
                        if (pending == track.rate) {
                            out[written * 2] = (i16)(accum_l / track.rate);
                            out[written * 2 + 1] = (i16)(accum_r / track.rate);
                            written++;
                            pending = 0;
                            accum_l = accum_r = 0;
                        }
                    }
                }
            }
        }
    }
    FN(Action, 0x440d)(track.decoder);
    return written == frames ? (double)written * 4 : 0;
}

EXPORT double vs_live_audio_probe(const char *addr, double length) {
    u8 *engine = base();
    if (!VAR(void *, 0x3e4b0)) return 0;
    struct Track track = open_track(engine, addr, length);
    if (track.decoder) FN(Action, 0x440d)(track.decoder);
    return track.seconds;
}

EXPORT double vs_live_audio_play(const char *addr, double length) {
    u8 *engine = base();
    if (!VAR(void *, 0x3e4b0)) return 0;
    struct Track track = open_track(engine, addr, length);
    if (!track.decoder) return 0;
    u64 ignored[2] = {0, 0};
    // The engine takes ownership of the decoder and runs its ordinary worker,
    // timing, and PCM playback. Restart joins the old decoder in this path.
    FN(YYFunction, 0x9e22)(ignored, 0, 0, MAGIC, &track);
    return track.seconds;
}

EXPORT double vs_live_audio_release(void) {
    u8 *engine = base();
    // A subsequent stock load already joins the worker for the live track.
    if (VAR(int, 0x3e008) != MAGIC) return 0;
    u64 ignored[2] = {0, 0};
    // Stop the output callback before freeing its samples. Uninit joins the
    // output worker, not the separate decode worker. GML reopens the device.
    FN(YYFunction, 0x9d99)(ignored, 0, 0, 0, 0);
    void *worker = VAR(void *, 0x3e4c0);
    if (worker) {
        VAR(volatile u8, 0x3e4b8) = 1;
        FN(Action, 0x11c3c)(worker);
        VAR(volatile u8, 0x3e4b8) = 0;
        FN(Action, 0x11c14)(worker);
        FN(Action, 0x10f85)(worker);
        VAR(void *, 0x3e4c0) = 0;
    }
    void *samples = VAR(void *, 0x3e4d0);
    if (samples) {
        // The same YY allocator/free pair used by precise_audio_load_sound.
        void **yy = VAR(void **, 0x3e3b0);
        ((Action)yy[6])(samples);
        VAR(void *, 0x3e4d0) = 0;
    }
    VAR(int, 0x3e008) = -1;
    VAR(int, 0x3e4c8) = 0;
    VAR(u32, 0x3e518) = 48000;
    VAR(double, 0x3e500) = 0;
    VAR(double, 0x3e510) = 0;
    return 1;
}

// Windows Imaging Component decodes from IWICStream::InitializeFromMemory.
// Keep the ABI declarations minimal so this payload does not need imports.
struct Guid { u32 a; unsigned short b, c; u8 d[8]; };
static const struct Guid wic_class = {0xcacaf262,0x9370,0x4615,{0xa1,0x3b,0x9f,0x55,0x39,0xda,0x4c,0x0a}};
static const struct Guid wic_factory = {0xec5ec8a9,0xc395,0x4314,{0x9c,0x77,0x54,0xd7,0xa9,0x35,0xff,0x70}};
static const struct Guid wic_rgba = {0xf5c7ad2d,0x6a8d,0x43dd,{0xa7,0xa8,0xa2,0x99,0x35,0x26,0x1a,0xe9}};
typedef long HR;
typedef void *(*LoadLibraryFn)(const char *);
typedef void *(*ProcFn)(void *, const char *);
typedef int (*FreeLibraryFn)(void *);
typedef HR (*MakeInstance)(const struct Guid *, void *, u32, const struct Guid *, void **);
typedef HR (*InitCOM)(void *, u32);
typedef void (*UninitCOM)(void);
typedef HR (*CreateWIC)(void *, void **);
typedef HR (*InitMemory)(void *, const u8 *, u32);
typedef HR (*MakeDecoder)(void *, void *, const struct Guid *, int, void **);
typedef HR (*GetFrame)(void *, u32, void **);
typedef HR (*GetSize)(void *, u32 *, u32 *);
typedef HR (*InitConverter)(void *, void *, const struct Guid *, int, void *, double, int);
typedef HR (*CopyPixels)(void *, const void *, u32, u32, u8 *);
typedef u32 (*ReleaseWIC)(void *);
#define COM(obj, slot, type) ((type)(*(void ***)(obj))[slot])

static double image_read(const char *addr, double bytes, const char *out, double capacity) {
    const u8 *input = parse_address(addr);
    u8 *pixels = (u8 *)parse_address(out);
    if (!input || !(bytes >= 8 && bytes <= 64 * 1024 * 1024) || (out && !pixels)) return 0;
    u8 *engine = base();
    LoadLibraryFn load = VAR(LoadLibraryFn, 0x390f0);
    ProcFn proc = VAR(ProcFn, 0x390d8);
    // Keep ole32 loaded for the process, without adding an import to the DLL.
    typedef void *(*GetModuleFn)(const char *);
    void *kernel = load("kernel32.dll");
    if (!kernel) return 0;
    GetModuleFn get = (GetModuleFn)proc(kernel, "GetModuleHandleA");
    FreeLibraryFn free_module = (FreeLibraryFn)proc(kernel, "FreeLibrary");
    void *ole = get ? get("ole32.dll") : 0;
    if (!ole) ole = load("ole32.dll");
    if (free_module) free_module(kernel);
    if (!ole) return 0;
    MakeInstance make = (MakeInstance)proc(ole, "CoCreateInstance");
    InitCOM init = (InitCOM)proc(ole, "CoInitializeEx");
    UninitCOM uninit = (UninitCOM)proc(ole, "CoUninitialize");
    if (!make || !init || !uninit) return 0;
    HR status = init(0, 2); // STA, or reuse the current apartment.
    if (status < 0 && (u32)status != 0x80010106) return 0;
    void *factory = 0, *stream = 0, *decoder = 0, *frame = 0, *converter = 0;
    double result = 0;
    u32 w = 0, h = 0;
    if (make(&wic_class, 0, 1, &wic_factory, &factory) < 0) goto done;
    if (COM(factory, 14, CreateWIC)(factory, &stream) < 0) goto done;
    if (COM(stream, 16, InitMemory)(stream, input, (u32)bytes) < 0) goto done;
    if (COM(factory, 4, MakeDecoder)(factory, stream, 0, 0, &decoder) < 0) goto done;
    if (COM(decoder, 13, GetFrame)(decoder, 0, &frame) < 0) goto done;
    if (COM(frame, 3, GetSize)(frame, &w, &h) < 0) goto done;
    if (!w || !h || w > 8192 || h > 8192 || w * h > 16777216) goto done;
    if (!out) { result = w + 65536.0 * h; goto done; }
    if (capacity != (double)w * h * 4) goto done;
    if (COM(factory, 10, CreateWIC)(factory, &converter) < 0) goto done;
    if (COM(converter, 8, InitConverter)(converter, frame, &wic_rgba, 0, 0, 0.0, 0) < 0) goto done;
    if (COM(converter, 7, CopyPixels)(converter, 0, w * 4, w * h * 4, pixels) < 0) goto done;
    result = 1;
done:
    if (converter) COM(converter, 2, ReleaseWIC)(converter);
    if (frame) COM(frame, 2, ReleaseWIC)(frame);
    if (decoder) COM(decoder, 2, ReleaseWIC)(decoder);
    if (stream) COM(stream, 2, ReleaseWIC)(stream);
    if (factory) COM(factory, 2, ReleaseWIC)(factory);
    if (status >= 0) uninit();
    return result;
}

EXPORT double vs_live_image_layout(const char *addr, double bytes) { return image_read(addr, bytes, 0, 0); }
EXPORT double vs_live_image_decode(const char *addr, double bytes, const char *out, double capacity) {
    return out ? image_read(addr, bytes, out, capacity) : 0;
}
