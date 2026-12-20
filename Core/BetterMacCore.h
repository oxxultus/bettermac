#pragma once
#include <stdint.h>
#include <stddef.h>

typedef struct { uint32_t columns, rows; } BMCGrid;
BMCGrid bmc_pack(const uint8_t *spans, uint32_t *offsets, size_t count);
double bmc_mbps(uint64_t current, uint64_t previous, double seconds);
double bmc_fan_target(double temperature, double low, double high, int32_t minimum, int32_t maximum);
