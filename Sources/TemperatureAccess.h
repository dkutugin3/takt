#pragma once
#include <IOKit/IOKitLib.h>
#include <stddef.h>
#include <stdbool.h>
#include <string.h>
#include <math.h>

// AppleSMC's private 80-byte message. Leave all unused fields zero.
// The only commands issued here are get-key-info (9) and read-bytes (5).
typedef struct {
    uint32_t key;
    uint8_t reserved[24];
    uint32_t length, format;
    uint8_t attributes, padding[3], result, status, command, unused;
    uint32_t index;
    uint8_t payload[32];
} TaktSMCFrame;

_Static_assert(sizeof(TaktSMCFrame) == 80 && offsetof(TaktSMCFrame, payload) == 48,
               "Unexpected SMC message layout");

static inline bool takt_is_thermal_key(uint32_t key) {
    uint32_t prefix = key >> 16;
    return prefix == 0x5470 || prefix == 0x5465 || prefix == 0x5467; // Tp, Te, Tg
}

static inline bool takt_temperature_available(io_connect_t connection, uint32_t key) {
    if (!takt_is_thermal_key(key)) return false;
    TaktSMCFrame request = {.key = key, .command = 9};
    TaktSMCFrame reply = {0};
    size_t size = sizeof(reply);
    kern_return_t rc = IOConnectCallStructMethod(connection, 2, &request, sizeof(request), &reply, &size);
    return rc == KERN_SUCCESS && size == sizeof(reply) && !reply.result &&
           reply.length == 4 && reply.format == 0x666c7420; // "flt "
}

static inline float takt_temperature_read(io_connect_t connection, uint32_t key) {
    if (!takt_is_thermal_key(key)) return NAN;
    TaktSMCFrame request = {.key = key, .length = 4, .command = 5};
    TaktSMCFrame reply = {0};
    size_t size = sizeof(reply);
    kern_return_t rc = IOConnectCallStructMethod(connection, 2, &request, sizeof(request), &reply, &size);
    if (rc != KERN_SUCCESS || size != sizeof(reply) || reply.result) return NAN;
    float value;
    memcpy(&value, reply.payload, sizeof(value));
    return value;
}
