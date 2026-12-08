#ifndef UART_DRV_H
#define UART_DRV_H

#include <stdint.h>

#define UART_BASE 0x20000000u
#define UART_TX (*(volatile uint8_t *)(UART_BASE + 0u))
#define UART_RX (*(volatile uint8_t *)(UART_BASE + 4u))
#define UART_STATUS (*(volatile uint8_t *)(UART_BASE + 8u))
#define UART_CTRL (*(volatile uint8_t *)(UART_BASE + 12u))
#define UART_RX_EMPTY (1u << 7)
#define UART_IRQ_ENABLE (1u << 2)
#define UART_CPU_IRQ (1u << 3)

static inline void uart_putc(uint8_t value)
{
    UART_TX = value;
}

#endif
