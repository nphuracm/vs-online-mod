#include <windows.h>
#include <wincrypt.h>
#include <stdint.h>

/* The GameMaker binding lends a live buffer for this synchronous call. */
__declspec(dllexport) const char *replay_sha256_buffer(double address, double length)
{
    static char result[65];
    static const char hex[] = "0123456789abcdef";
    BYTE digest[32];
    DWORD size = sizeof digest;
    if (!(address >= 65536 && address < 0x1p53) || address != (uintptr_t)address ||
        !(length >= 0 && length <= 134217728) || length != (DWORD)length) return "";
    if (!CryptHashCertificate2(L"SHA256", 0, NULL, (const BYTE *)(uintptr_t)address,
                               (DWORD)length, digest, &size) || size != sizeof digest) return "";
    for (unsigned i = 0; i < size; ++i) {
        result[i * 2] = hex[digest[i] >> 4];
        result[i * 2 + 1] = hex[digest[i] & 15];
    }
    return result;
}
