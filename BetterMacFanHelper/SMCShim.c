#include "SMCShim.h"
#include <IOKit/IOKitLib.h>
#include <string.h>

typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } BMSMCVersion;
typedef struct { uint16_t version, length; uint32_t cpu, gpu, memory; } BMSMCLimits;
typedef struct { uint32_t dataSize, dataType; uint8_t attributes; } BMSMCKeyInfo;
typedef struct {
    uint32_t key;
    BMSMCVersion version;
    BMSMCLimits limits;
    BMSMCKeyInfo keyInfo;
    uint8_t result, status, data8;
    uint32_t data32;
    uint8_t bytes[32];
} BMSMCParam;

_Static_assert(sizeof(BMSMCParam) == 80, "AppleSMC parameter ABI must be 80 bytes");

static uint32_t bm_fourcc(const char key[4]) {
    return ((uint32_t)(uint8_t)key[0] << 24) | ((uint32_t)(uint8_t)key[1] << 16) |
           ((uint32_t)(uint8_t)key[2] << 8) | (uint32_t)(uint8_t)key[3];
}

static int32_t bm_call(io_connect_t connection, BMSMCParam *input, BMSMCParam *output) {
    size_t outputSize = sizeof(*output);
    kern_return_t status = IOConnectCallStructMethod(connection, 2, input, sizeof(*input), output, &outputSize);
    if (status != KERN_SUCCESS) return status;
    return output->result == 0 ? 0 : (int32_t)(0x10000 | output->result);
}

int32_t BMSMCOpen(uint32_t *connection) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service) service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching("AppleSMC"));
    if (!service) return kIOReturnNotFound;
    kern_return_t status = IOServiceOpen(service, mach_task_self_, 0, connection);
    IOObjectRelease(service);
    return status;
}

void BMSMCClose(uint32_t connection) { if (connection) IOServiceClose(connection); }

int32_t BMSMCRead(uint32_t connection, const char key[4], uint32_t *dataType, uint32_t *dataSize, uint8_t bytes[32]) {
    BMSMCParam input = {0}, output = {0};
    input.key = bm_fourcc(key); input.data8 = 9;
    int32_t status = bm_call(connection, &input, &output);
    if (status) return status;
    if (output.keyInfo.dataSize == 0 || output.keyInfo.dataSize > 32) return kIOReturnBadArgument;
    uint32_t size = output.keyInfo.dataSize;
    uint32_t type = output.keyInfo.dataType;
    memset(&input, 0, sizeof(input)); memset(&output, 0, sizeof(output));
    input.key = bm_fourcc(key); input.keyInfo.dataSize = size; input.data8 = 5;
    status = bm_call(connection, &input, &output);
    if (status) return status;
    *dataType = type; *dataSize = size; memcpy(bytes, output.bytes, size);
    return 0;
}

int32_t BMSMCWrite(uint32_t connection, const char key[4], const uint8_t *bytes, uint32_t dataSize) {
    if (!bytes || dataSize == 0 || dataSize > 32) return kIOReturnBadArgument;
    BMSMCParam input = {0}, output = {0};
    input.key = bm_fourcc(key); input.keyInfo.dataSize = dataSize; input.data8 = 6;
    memcpy(input.bytes, bytes, dataSize);
    return bm_call(connection, &input, &output);
}

int32_t BMSMCKeyAt(uint32_t connection, uint32_t index, char key[4]) {
    BMSMCParam input = {0}, output = {0};
    input.data32 = index; input.data8 = 8;
    int32_t status = bm_call(connection, &input, &output);
    if (status) return status;
    key[0] = (char)(output.key >> 24); key[1] = (char)(output.key >> 16);
    key[2] = (char)(output.key >> 8); key[3] = (char)output.key;
    return 0;
}
