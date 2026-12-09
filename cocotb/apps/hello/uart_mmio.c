#include <stdint.h>

#define UART_DATA (*(volatile uint32_t *)0x00400008u)
#define UART_CTRL (*(volatile uint32_t *)0x00400010u)

#define UART_TX_WR   (1u << 3)
#define UART_TX_BUSY (1u << 9)

int putchar(int c)
{
    // Esperar UART disponible
    while (UART_CTRL & UART_TX_BUSY)
        ;

    // Cargar byte
    UART_DATA = (uint8_t)c;

    // Solicitar transmision
    UART_CTRL = UART_TX_WR;

    // Esperar inicio de transmision
    while (!(UART_CTRL & UART_TX_BUSY))
        ;

    // Retirar solicitud
    UART_CTRL = 0;

    // Esperar fin de transmision
    while (UART_CTRL & UART_TX_BUSY)
        ;

    return (uint8_t)c;
}
