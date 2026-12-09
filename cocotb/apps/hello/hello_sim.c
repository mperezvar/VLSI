#include <femtorv32.h>

#define LED_CTRL (*(volatile uint32_t *)0x00400010u)

// Retardo corto para simulacion funcional
static void delay_sim(void)
{
    for (unsigned int i = 0; i < 64; i++) {
        __asm__ volatile ("nop");
    }
}

int main(void)
{
    for (unsigned int k = 1; k <= 10; k++) {

        print_hex(k);

        printf("\n\r");
    }

    printf("\n\rHello C World!\n\r");

    while (1) {

        LED_CTRL = 4;

        delay_sim();

        LED_CTRL = 0;

        delay_sim();
    }

    return 0;
}
