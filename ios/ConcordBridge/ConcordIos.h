#ifndef CONCORD_IOS_H
#define CONCORD_IOS_H

#include <resolv.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ConcordIosOptions {
    uint32_t worker_threads;
    uint64_t memory_limit;
    uint64_t memory_safety_margin;
} ConcordIosOptions;

typedef bool (*ConcordDeliverCallback)(void *context, const uint8_t *data, size_t len);
typedef void (*ConcordReleaseCallback)(void *context);

int32_t concord_start(const ConcordIosOptions *options);
void concord_memory_pressure(int32_t level);

uint64_t concord_open_callback(
    ConcordDeliverCallback deliver,
    void *context,
    ConcordReleaseCallback release
);
int32_t concord_send(uint64_t session, const uint8_t *data, size_t len);
void concord_close(uint64_t session);
uint64_t concord_adopt_fd(int32_t fd);

int32_t concord_listen(const char *path, const char *token);
void concord_listen_stop(void);

#ifdef __cplusplus
}
#endif

#endif
