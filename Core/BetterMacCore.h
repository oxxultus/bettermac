#pragma once
#include <stdint.h>

double bmc_mbps(uint64_t current, uint64_t previous, double seconds);
double bmc_fan_target(double temperature, double low, double high, int32_t minimum, int32_t maximum);
