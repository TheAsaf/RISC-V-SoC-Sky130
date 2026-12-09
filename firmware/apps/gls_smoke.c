#include "dma_drv.h"
#include "uart_drv.h"

static volatile uint32_t boot_cookie = 0xd15ea5e1u;
static volatile uint32_t boot_zero;
static volatile uint32_t source[2], target[2];
static volatile unsigned uart_byte, dma_status, dma_bytes, dma_irqs;
volatile uint32_t irq_count;

extern void enable_uart_irq(void);
extern void enable_dma_irq(void);
extern int probe_context(void);

static void fail(unsigned code)
{
    uart_putc('!');
    uart_putc((uint8_t)('0' + code));
    for (;;) {}
}

void irq_handler(uint32_t pending)
{
    if (pending & UART_CPU_IRQ) {
        uart_byte = UART_RX;
        ++irq_count;
    }
    if (pending & 16u) {
        dma_status = DMA_STATUS;
        dma_bytes = DMA_BYTES;
        DMA_STATUS = DMA_DONE | DMA_ERR;
        ++dma_irqs;
    }
}

static void transfer(uintptr_t src, uintptr_t dst, unsigned ctrl)
{
    dma_status = 0;
    dma_start(src, dst, sizeof target, ctrl);
    while (!dma_status) {}
    if ((dma_status & (DMA_BUSY | DMA_DONE | DMA_ERR | DMA_IRQ)) != (DMA_DONE | DMA_IRQ) ||
        dma_bytes != sizeof target || (DMA_STATUS & (DMA_DONE | DMA_ERR | DMA_IRQ)))
        fail(2);
}

int main(void)
{
    if (boot_cookie != 0xd15ea5e1u || boot_zero || irq_count || dma_irqs)
        fail(0);

    UART_CTRL = UART_IRQ_ENABLE;
    enable_uart_irq();
    uart_putc('U');
    uart_putc('V');
    if (probe_context() || uart_byte != 0xa5 || irq_count != 1)
        fail(1);
    UART_CTRL = 0;
    enable_dma_irq();
    uart_putc('P');

    source[0] = 0x12345678;
    source[1] = 0xdeadbeef;
    transfer((uintptr_t)source, (uintptr_t)target, DMA_COPY | DMA_INC_SRC | DMA_INC_DST);
    if (target[0] != source[0] || target[1] != source[1])
        fail(3);
    uart_putc('C');

    uart_putc('R');
    transfer(UART_BASE + 4u, (uintptr_t)target, DMA_RX | DMA_INC_DST);
    if (target[0] != 0x81a500deu || target[1] != 0x42ff137eu)
        fail(4);

    transfer((uintptr_t)target, UART_BASE, DMA_TX | DMA_INC_SRC);
    if (dma_irqs != 3)
        fail(5);
    uart_putc('D');
    uart_putc('O');
    uart_putc('N');
    uart_putc('E');
    for (;;) {}
}
