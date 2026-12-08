#include "dma_drv.h"
#include "uart_drv.h"

#define UART_LINK_READY (1u << 7)
#define UART_RX_ARMED (1u << 6)
#define DMA_UART_RESET 7u

static volatile uint8_t input[256] __attribute__((aligned(4)));
static volatile uint8_t output[256] __attribute__((aligned(4)));
static volatile unsigned result, committed, fault;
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
        committed = DMA_BYTES;
        fault = DMA_FAULT;
        DMA_STATUS = DMA_DONE | DMA_ERR;
        ++irq_count;
    }
}

static void transfer(unsigned phase, uintptr_t src, uintptr_t dst, unsigned length,
                     unsigned ctrl, unsigned expected, unsigned error_addr)
{
    result = 0;
    trace(TRACE_BEGIN, phase);
    dma_start(src, dst, length, ctrl);
    while (!result) {}
    unsigned expected_response = DMA_IRQ | (error_addr ? DMA_ERR | (DMA_UART_RESET << 4) : DMA_DONE);
    if (result != expected_response || committed != expected || fault != error_addr ||
        (DMA_STATUS & (DMA_IRQ | DMA_DONE | DMA_ERR)))
        fail(phase);
    trace(TRACE_DONE, phase);
}

static void wait_for_uart(void)
{
    unsigned ready = UART_LINK_READY | UART_RX_ARMED;
    while ((UART_CTRL & ready) != ready) {}
    if (!(UART_STATUS & UART_RX_EMPTY) || (UART_STATUS & 0x71u))
        fail(5);
}

int main(void)
{
    enable_dma_irq();
    for (unsigned i = 0; i < sizeof input; ++i)
        input[i] = payload(i);

    transfer(0, (uintptr_t)input, (uintptr_t)output, sizeof input,
             DMA_COPY | DMA_INC_SRC | DMA_INC_DST, sizeof input, 0);
    for (unsigned i = 0; i < sizeof input; ++i) {
        if (output[i] != payload(i)) fail(8);
        output[i] = 0;
    }
    wait_for_uart();
    transfer(1, UART_BASE + 4u, (uintptr_t)output, 8, DMA_RX | DMA_INC_DST, 3, UART_BASE + 4u);
    for (unsigned i = 0; i < 3; ++i)
        if (output[i] != payload(i)) fail(9);
    if (output[3]) fail(10);

    wait_for_uart();
    transfer(2, (uintptr_t)input, UART_BASE, 32, DMA_TX | DMA_INC_SRC, 9, UART_BASE);
    wait_for_uart();

    transfer(3, UART_BASE + 4u, (uintptr_t)output, 2, DMA_RX | DMA_INC_DST, 2, 0);
    if (output[0] != 0x71 || output[1] != 0x8c) fail(11);
    transfer(4, (uintptr_t)output, UART_BASE, 2, DMA_TX | DMA_INC_SRC, 2, 0);
    while (!(UART_STATUS & 2u) || (UART_STATUS & 1u)) {}
    if (irq_count != 5) fail(12);
    trace(TRACE_PASS, 0);
    for (;;) {}
}
