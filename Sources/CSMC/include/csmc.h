#ifndef CSMC_H
#define CSMC_H

#include <stdint.h>

// ---- Apple System Management Controller (SMC) ----
// Open/close the AppleSMC user client. Returns 0 on success.
int smc_open(void);
void smc_close(void);

// Read a 4-char key. Fills type (4 chars + NUL), size and up to 32 bytes. Returns 0 on success.
int smc_read(const char *key, char type_out[5], uint32_t *size_out, uint8_t bytes_out[32]);

// Write raw bytes to a key (needs root). Returns 0 on success.
int smc_write(const char *key, const uint8_t *bytes, uint32_t size);

// Number of keys the SMC exposes, and the key at an index.
uint32_t smc_key_count(void);
int smc_key_at(uint32_t index, char key_out[5]);

// Decode a value of a known numeric SMC type into a double. Returns 0 on success.
int smc_decode(const char type[5], const uint8_t *bytes, uint32_t size, double *out);

// Convenience: read + decode. Returns 0 on success.
int smc_read_number(const char *key, double *out);

// ---- Apple Silicon temperature sensors via IOHIDEventSystem ----
// Fills up to `max` names (64-byte slots in one flat buffer) and values in Celsius. Returns the number found.
int hid_temperatures(char *names, double *values, int max);

#endif
