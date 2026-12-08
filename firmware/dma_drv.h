#ifndef DMA_DRV_H
#define DMA_DRV_H
#include <stdint.h>

#define DMA_BASE 0x20001000u
#define REG32(a) (*(volatile uint32_t *)(a))
#define DMA_SRC REG32(DMA_BASE + 0u)
#define DMA_DST REG32(DMA_BASE + 4u)
#define DMA_LEN REG32(DMA_BASE + 8u)
#define DMA_CTRL REG32(DMA_BASE + 12u)
#define DMA_STATUS REG32(DMA_BASE + 16u)
#define DMA_BYTES REG32(DMA_BASE + 20u)
#define DMA_FAULT REG32(DMA_BASE + 24u)
#define DMA_TIMEOUT REG32(DMA_BASE + 28u)

enum {
    DMA_START = 1u, DMA_COPY = 8u, DMA_RX = 2u, DMA_TX = 4u,
    DMA_INC_SRC = 16u, DMA_INC_DST = 32u, DMA_IRQ_DONE = 64u, DMA_IRQ_ERR = 128u,
    DMA_BUSY = 1u, DMA_DONE = 2u, DMA_ERR = 4u, DMA_IRQ = 8u
};

#define TRACE REG32(0x102fcu)
enum { TRACE_BEGIN = 1u, TRACE_DONE = 2u, TRACE_PASS = 3u, TRACE_FAIL = 4u };
static inline void trace(unsigned tag, unsigned value)
{
    TRACE = tag << 28 | value;
}
static inline void dma_start(uintptr_t src, uintptr_t dst, unsigned n, unsigned ctrl)
{
    DMA_SRC = src;
    DMA_DST = dst;
    DMA_LEN = n;
    DMA_CTRL = ctrl | DMA_START | DMA_IRQ_DONE | DMA_IRQ_ERR;
}
static inline uint8_t payload(unsigned i)
{
    return (uint8_t)(0xa7u ^ i ^ (i << 3) ^ (i >> 3));
}
#endif
