#include "dma_drv.h"
#include "uart_drv.h"

static volatile uint8_t input[64] __attribute__((aligned(4)));
static volatile uint8_t output[64] __attribute__((aligned(4)));
static volatile unsigned result, received;
volatile uint32_t irq_count;

extern void enable_dma_irq(void);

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

static void transfer(unsigned mode, uintptr_t src, uintptr_t dst, unsigned ctrl)
{
    result = 0;
    trace(TRACE_BEGIN, mode);
    dma_start(src, dst, sizeof input, ctrl);
    if (mode != 0) {
        volatile uint32_t * const bus_fault = (volatile uint32_t *)0x20000100u;
        (void)UART_STATUS;
        if (*bus_fault) fail(32u + mode);
        if (mode == 1) {
            if (UART_RX != 0) fail(36u + mode);
        } else {
            UART_TX = 0xee;
        }
        if (*bus_fault != 1) fail(40u + mode);
        *bus_fault = 1;
        if (*bus_fault) fail(44u + mode);
    }
    while (!result) {}
    if ((result & (DMA_BUSY | DMA_DONE | DMA_ERR | DMA_IRQ)) != (DMA_DONE | DMA_IRQ) ||
        received != sizeof input || (DMA_STATUS & (DMA_DONE | DMA_ERR | DMA_IRQ)))
        fail(16u + mode);
    trace(TRACE_DONE, mode);
}

int main(void)
{
    enable_dma_irq();
    for (unsigned i = 0; i < sizeof input; ++i)
        input[i] = payload(i);

    transfer(0, (uintptr_t)input, (uintptr_t)output, DMA_COPY | DMA_INC_SRC | DMA_INC_DST);
    for (unsigned i = 0; i < sizeof input; ++i) {
        if (output[i] != input[i])
            fail(0);
        output[i] = 0;
    }
    transfer(1, UART_BASE + 4u, (uintptr_t)output, DMA_RX | DMA_INC_DST);
    for (unsigned i = 0; i < sizeof output; ++i)
        if (output[i] != payload(i))
            fail(1);
    transfer(2, (uintptr_t)output, UART_BASE, DMA_TX | DMA_INC_SRC);
    if (irq_count != 3)
        fail(3);
    trace(TRACE_PASS, 0);
    for (;;) {}
}
