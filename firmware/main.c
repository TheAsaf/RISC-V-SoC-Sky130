#include "uart_drv.h"

#define RX_MASK 15u

static volatile uint32_t boot_cookie = 0xd15ea5e1u;
static volatile uint32_t boot_zero;
static volatile uint8_t rx_queue[RX_MASK + 1];
static volatile unsigned rx_head, rx_tail;
volatile uint32_t irq_count;

extern void enable_uart_irq(void);
extern int probe_context(void);

void irq_handler(uint32_t pending)
{
    if (!(pending & UART_CPU_IRQ))
        return;

    while (!(UART_STATUS & UART_RX_EMPTY)) {
        uint8_t data = UART_RX;
        unsigned head = rx_head;
        unsigned next = (head + 1u) & RX_MASK;
        if (next != rx_tail) {
            rx_queue[head] = data;
            rx_head = next;
        }
        ++irq_count;
    }
}

int main(void)
{
    if (boot_cookie != 0xd15ea5e1u || boot_zero || rx_head || rx_tail || irq_count) {
        uart_putc('F');
        return 1;
    }

    UART_CTRL = UART_IRQ_ENABLE;
    enable_uart_irq();
    uart_putc('U');
    uart_putc('V');
    uart_putc(probe_context() ? 'F' : 'P');

    for (;;) {
        if (rx_head != rx_tail) {
            unsigned tail = rx_tail;
            uint8_t data = rx_queue[tail];
            rx_tail = (tail + 1u) & RX_MASK;
            uart_putc(data);
        }
    }
}
