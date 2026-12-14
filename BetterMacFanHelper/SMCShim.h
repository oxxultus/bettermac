#ifndef BETTERMAC_SMC_SHIM_H
#define BETTERMAC_SMC_SHIM_H

#include <stdint.h>

int32_t BMSMCOpen(uint32_t *connection);
void BMSMCClose(uint32_t connection);
int32_t BMSMCRead(uint32_t connection, const char key[4], uint32_t *dataType, uint32_t *dataSize, uint8_t bytes[32]);
int32_t BMSMCWrite(uint32_t connection, const char key[4], const uint8_t *bytes, uint32_t dataSize);
int32_t BMSMCKeyAt(uint32_t connection, uint32_t index, char key[4]);

#endif
