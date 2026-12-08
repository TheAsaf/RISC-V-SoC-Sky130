#include "dma_drv.h"
#include "uart_drv.h"

union payload_buffer { uint8_t bytes[256]; uint32_t words[64]; };
volatile union payload_buffer bench_src, bench_dst;
static volatile unsigned result, received;
volatile unsigned background_memory;
volatile uint32_t irq_count;

extern unsigned bench_background(unsigned contended);
extern void bench_cpu_work(void);

static void fail(unsigned code)
{
    trace(TRACE_FAIL, code);
    for (;;) {}
}

void irq_handler(uint32_t pending)
{
    if (pending & 16u) {
        result = DMA_STATUS;
        received = DMA_BYTES;
        DMA_STATUS = DMA_DONE | DMA_ERR;
        ++irq_count;
    }
}

static unsigned software(unsigned mode, unsigned length, unsigned load)
{
    unsigned work = 0;
    unsigned step = mode == 0 ? 4 : 1;
    for (unsigned i = 0; i < length; i += step) {
        if (mode == 0) {
            bench_dst.words[i >> 2] = bench_src.words[i >> 2];
        } else if (mode == 1) {
            while (UART_STATUS & UART_RX_EMPTY) {
                if (load) { bench_cpu_work(); ++work; }
            }
            bench_dst.bytes[i] = UART_RX;
        } else {
            while (UART_STATUS & 4u) {
                if (load) { bench_cpu_work(); ++work; }
            }
            UART_TX = bench_src.bytes[i];
        }
        if (load && i + step < length) { bench_cpu_work(); ++work; }
    }
    return work;
}

int main(void)
{
    for (unsigned i = 0; i < sizeof bench_src.bytes; ++i)
        bench_src.bytes[i] = payload(i);
    while (UART_STATUS & UART_RX_EMPTY) {}
    unsigned id = UART_RX;
    if (id >= 44) fail(id);

    unsigned n = (id >> 2) & 3u;
    unsigned mode = id >> 4;
    // IDs are 0..11 per mode, leaving a gap at 12..15.
    if (id >= 12 && id < 16) fail(id);
    if (id >= 28 && id < 32) fail(id);
    unsigned length = 16u << (n << 1);
    unsigned dma = id & 1u;
    unsigned load = (id >> 1) & 1u;
    unsigned work;
    trace(TRACE_BEGIN, id);
    if (dma) {
        if (mode == 0)
            dma_start((uintptr_t)&bench_src, (uintptr_t)&bench_dst, length,
                      DMA_COPY | DMA_INC_SRC | DMA_INC_DST);
        else if (mode == 1)
            dma_start(UART_BASE + 4, (uintptr_t)&bench_dst, length, DMA_RX | DMA_INC_DST);
        else
            dma_start((uintptr_t)&bench_src, UART_BASE, length, DMA_TX | DMA_INC_SRC);
        work = bench_background(load);
        if ((result & (DMA_BUSY | DMA_DONE | DMA_ERR | DMA_IRQ)) != (DMA_DONE | DMA_IRQ) ||
            received != length || irq_count != 1u)
            fail(id);
    } else {
        work = software(mode, length, load);
    }
    trace(TRACE_DONE, work);

    if (mode < 2) {
        for (unsigned i = 0; i < length; ++i)
            if (bench_dst.bytes[i] != payload(i)) fail(id);
    }
    trace(TRACE_PASS, id);
    for (;;) {}
}
