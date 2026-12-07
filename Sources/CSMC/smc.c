// Talks to AppleSMC through the public IOKit user-client interface, the same
// way open-source tools (smcFanControl, Stats, iStats) do.
#include "csmc.h"
#include <IOKit/IOKitLib.h>
#include <CoreFoundation/CoreFoundation.h>
#include <string.h>

#define KERNEL_INDEX_SMC 2
#define SMC_CMD_READ_BYTES 5
#define SMC_CMD_WRITE_BYTES 6
#define SMC_CMD_READ_INDEX 8
#define SMC_CMD_READ_KEYINFO 9

typedef struct { char major, minor, build, reserved[1]; uint16_t release; } SMCVers;
typedef struct { uint16_t version, length; uint32_t cpuPLimit, gpuPLimit, memPLimit; } SMCPLimit;
typedef struct { uint32_t dataSize; uint32_t dataType; char dataAttributes; } SMCKeyInfo;
typedef struct {
    uint32_t key;
    SMCVers vers;
    SMCPLimit pLimitData;
    SMCKeyInfo keyInfo;
    char result, status, data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCKeyData;

static io_connect_t g_conn = 0;

static uint32_t str_to_key(const char *s) {
    return ((uint32_t)(uint8_t)s[0] << 24) | ((uint32_t)(uint8_t)s[1] << 16) |
           ((uint32_t)(uint8_t)s[2] << 8) | (uint32_t)(uint8_t)s[3];
}
static void key_to_str(uint32_t k, char out[5]) {
    out[0] = (char)(k >> 24); out[1] = (char)(k >> 16); out[2] = (char)(k >> 8); out[3] = (char)k; out[4] = 0;
}

int smc_open(void) {
    if (g_conn) return 0;
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!svc) return -1;
    kern_return_t r = IOServiceOpen(svc, mach_task_self(), 0, &g_conn);
    IOObjectRelease(svc);
    return r == kIOReturnSuccess ? 0 : -2;
}

void smc_close(void) {
    if (g_conn) { IOServiceClose(g_conn); g_conn = 0; }
}

static int smc_call(SMCKeyData *in, SMCKeyData *out) {
    if (!g_conn && smc_open() != 0) return -1;
    size_t outSize = sizeof(SMCKeyData);
    kern_return_t r = IOConnectCallStructMethod(g_conn, KERNEL_INDEX_SMC, in, sizeof(SMCKeyData), out, &outSize);
    if (r != kIOReturnSuccess) return -2;
    if (out->result != 0) return -3;
    return 0;
}

static int smc_key_info(uint32_t key, SMCKeyInfo *info) {
    SMCKeyData in, out;
    memset(&in, 0, sizeof in); memset(&out, 0, sizeof out);
    in.key = key; in.data8 = SMC_CMD_READ_KEYINFO;
    if (smc_call(&in, &out) != 0) return -1;
    *info = out.keyInfo;
    return 0;
}

int smc_read(const char *key, char type_out[5], uint32_t *size_out, uint8_t bytes_out[32]) {
    if (!key || strlen(key) != 4) return -1;
    SMCKeyInfo info;
    uint32_t k = str_to_key(key);
    if (smc_key_info(k, &info) != 0) return -2;
    SMCKeyData in, out;
    memset(&in, 0, sizeof in); memset(&out, 0, sizeof out);
    in.key = k; in.keyInfo.dataSize = info.dataSize; in.data8 = SMC_CMD_READ_BYTES;
    if (smc_call(&in, &out) != 0) return -3;
    if (type_out) key_to_str(info.dataType, type_out);
    if (size_out) *size_out = info.dataSize;
    if (bytes_out) memcpy(bytes_out, out.bytes, 32);
    return 0;
}

int smc_write(const char *key, const uint8_t *bytes, uint32_t size) {
    if (!key || strlen(key) != 4 || size > 32) return -1;
    SMCKeyInfo info;
    uint32_t k = str_to_key(key);
    if (smc_key_info(k, &info) != 0) return -2;
    if (info.dataSize != size) return -4;
    SMCKeyData in, out;
    memset(&in, 0, sizeof in); memset(&out, 0, sizeof out);
    in.key = k; in.data8 = SMC_CMD_WRITE_BYTES; in.keyInfo.dataSize = size;
    memcpy(in.bytes, bytes, size);
    return smc_call(&in, &out) == 0 ? 0 : -3;
}

uint32_t smc_key_count(void) {
    double v = 0;
    if (smc_read_number("#KEY", &v) != 0) return 0;
    return (uint32_t)v;
}

int smc_key_at(uint32_t index, char key_out[5]) {
    SMCKeyData in, out;
    memset(&in, 0, sizeof in); memset(&out, 0, sizeof out);
    in.data8 = SMC_CMD_READ_INDEX; in.data32 = index;
    if (smc_call(&in, &out) != 0) return -1;
    key_to_str(out.key, key_out);
    return 0;
}

static uint32_t be(const uint8_t *b, int n) {
    uint32_t v = 0;
    for (int i = 0; i < n; i++) v = (v << 8) | b[i];
    return v;
}

int smc_decode(const char type[5], const uint8_t *b, uint32_t size, double *out) {
    if (!strncmp(type, "flt ", 4) && size == 4) { float f; memcpy(&f, b, 4); *out = f; return 0; }
    if (!strncmp(type, "ui8 ", 4) && size >= 1) { *out = b[0]; return 0; }
    if (!strncmp(type, "ui16", 4) && size >= 2) { *out = be(b, 2); return 0; }
    if (!strncmp(type, "ui32", 4) && size >= 4) { *out = be(b, 4); return 0; }
    if (!strncmp(type, "si8 ", 4) && size >= 1) { *out = (int8_t)b[0]; return 0; }
    if (!strncmp(type, "si16", 4) && size >= 2) { *out = (int16_t)be(b, 2); return 0; }
    if (!strncmp(type, "flag", 4) && size >= 1) { *out = b[0]; return 0; }
    if (!strncmp(type, "fpe2", 4) && size >= 2) { *out = be(b, 2) / 4.0; return 0; }
    if (!strncmp(type, "fp88", 4) && size >= 2) { *out = be(b, 2) / 256.0; return 0; }
    if (!strncmp(type, "sp78", 4) && size >= 2) { *out = (int16_t)be(b, 2) / 256.0; return 0; }
    if (!strncmp(type, "sp87", 4) && size >= 2) { *out = (int16_t)be(b, 2) / 128.0; return 0; }
    if (!strncmp(type, "sp4b", 4) && size >= 2) { *out = (int16_t)be(b, 2) / 2048.0; return 0; }
    if (!strncmp(type, "sp5a", 4) && size >= 2) { *out = (int16_t)be(b, 2) / 1024.0; return 0; }
    if (!strncmp(type, "sp69", 4) && size >= 2) { *out = (int16_t)be(b, 2) / 512.0; return 0; }
    if (!strncmp(type, "sp96", 4) && size >= 2) { *out = (int16_t)be(b, 2) / 64.0; return 0; }
    if (!strncmp(type, "fp2e", 4) && size >= 2) { *out = be(b, 2) / 16384.0; return 0; }
    if (!strncmp(type, "fp4c", 4) && size >= 2) { *out = be(b, 2) / 4096.0; return 0; }
    if (!strncmp(type, "fp6a", 4) && size >= 2) { *out = be(b, 2) / 1024.0; return 0; }
    if (!strncmp(type, "fp79", 4) && size >= 2) { *out = be(b, 2) / 512.0; return 0; }
    return -1;
}

int smc_read_number(const char *key, double *out) {
    char type[5]; uint32_t size; uint8_t bytes[32];
    if (smc_read(key, type, &size, bytes) != 0) return -1;
    return smc_decode(type, bytes, size, out);
}

// ---- IOHIDEventSystem (private but stable since 2020; used by Stats, MFC, etc.) ----
typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef match);
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef client);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef, int64_t, int32_t, int64_t);
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef service, CFStringRef property);
extern double IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);

#define kHIDPage_AppleVendor 0xff00
#define kHIDUsage_AppleVendor_TemperatureSensor 0x0005
#define kIOHIDEventTypeTemperature 15

static IOHIDEventSystemClientRef g_hid = NULL;

int hid_temperatures(char *names, double *values, int max) {
    if (!g_hid) {
        g_hid = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
        if (!g_hid) return 0;
        int page = kHIDPage_AppleVendor, usage = kHIDUsage_AppleVendor_TemperatureSensor;
        CFNumberRef p = CFNumberCreate(NULL, kCFNumberIntType, &page);
        CFNumberRef u = CFNumberCreate(NULL, kCFNumberIntType, &usage);
        const void *keys[] = { CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage") };
        const void *vals[] = { p, u };
        CFDictionaryRef match = CFDictionaryCreate(NULL, keys, vals, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        IOHIDEventSystemClientSetMatching(g_hid, match);
        CFRelease(match); CFRelease(p); CFRelease(u);
    }
    CFArrayRef services = IOHIDEventSystemClientCopyServices(g_hid);
    if (!services) return 0;
    int n = 0;
    CFIndex count = CFArrayGetCount(services);
    for (CFIndex i = 0; i < count && n < max; i++) {
        IOHIDServiceClientRef svc = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
        CFStringRef name = (CFStringRef)IOHIDServiceClientCopyProperty(svc, CFSTR("Product"));
        IOHIDEventRef ev = IOHIDServiceClientCopyEvent(svc, kIOHIDEventTypeTemperature, 0, 0);
        if (name && ev) {
            double t = IOHIDEventGetFloatValue(ev, kIOHIDEventTypeTemperature << 16);
            if (CFStringGetCString(name, names + n * 64, 64, kCFStringEncodingUTF8)) {
                values[n] = t;
                n++;
            }
        }
        if (ev) CFRelease(ev);
        if (name) CFRelease(name);
    }
    CFRelease(services);
    return n;
}
