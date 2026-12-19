#include <stdint.h>
#include <stdio.h>
#include "platform.h"
#include "init.h"

// 用两次不同的写回检查排除旧数据。每次访问都经过易失寄存器。
static int check_register(void)
{
    if (LENET_SCRATCH != 0)
        return 0;
    LENET_SCRATCH = 0x12345678u;
    if (LENET_SCRATCH != 0x12345678u)
        return 0;
    LENET_SCRATCH = 0xA5C35A3Cu;
    return LENET_SCRATCH == 0xA5C35A3Cu;
}

#ifndef LENET_BOOT_ONLY
#include "lenet_inputs.h"

enum { POOL1, POOL2, FC1, FC2, FC3, CONV1, CONV2 };
enum { START = 1, CLEAR = 2 };
enum { BUSY = 1, DONE = 2, ERROR = 4, POLL_LIMIT = 100000 };

// 通过调试器可检查每次独立实验的得分和各层忙碌周期。
static volatile int8_t scores[2][10];
static volatile uint32_t layer_cycles[2][7];

static int run_layer(unsigned trial, unsigned op, unsigned bank)
{
    LENET_BANK = bank;
    LENET_OP = op;
    LENET_CONTROL = START;
    for (unsigned i = 0; i < POLL_LIMIT; ++i) {
        uint32_t status = LENET_STATUS;
        if (status & ERROR)
            return 0;
        if ((status & (BUSY | DONE)) == DONE) {
            layer_cycles[trial][op] = LENET_CYCLES;
            return 1;
        }
    }
    return 0;
}

#if defined(LENET_UART) || defined(LENET_BENCH_OPS)
#include "measure.h"
#endif
#if defined(LENET_BENCH)
#include "bench.h"
#elif defined(LENET_BENCH_OPS)
#include "bench_ops.h"
#else
static int classify(unsigned trial, const uint8_t *input, unsigned count, unsigned first_op)
{
    unsigned bank = 0;
    LENET_CONTROL = CLEAR;
    LENET_BANK = bank;
    LENET_DATA_ADDR = 0;
    for (unsigned i = 0; i < count; ++i)
        LENET_DATA_WRITE = input[i];

    // 首次实验读回全部输入，先确认传输和同步读取正常。
    if (first_op == FC3) {
        LENET_DATA_ADDR = 0;
        for (unsigned i = 0; i < count; ++i)
            if ((uint8_t)LENET_DATA_READ != input[i])
                return -1;
    }
    static const unsigned order[] = {CONV1, POOL1, CONV2, POOL2, FC1, FC2, FC3};
    unsigned first = 0;
    while (first < 7 && order[first] != first_op)
        ++first;
    if (first == 7)
        return -1;
    for (unsigned j = first; j < 7; ++j) {
        unsigned op = order[j];
        if (!run_layer(trial, op, bank))
            return -1;
        bank ^= 1u;
    }

    // 比较有符号分数，相同分数时保留较小的类别下标。
    LENET_BANK = bank;
    LENET_DATA_ADDR = 0;
    unsigned best = 0;
    for (unsigned i = 0; i < 10; ++i) {
        scores[trial][i] = (int8_t)LENET_DATA_READ;
        if (scores[trial][i] > scores[trial][best])
            best = i;
    }
    if ((LENET_STATUS & (BUSY | DONE | ERROR)) != DONE)
        return -1;
    LENET_CONTROL = CLEAR;
    return LENET_STATUS == 0 ? (int)best : -1;
}

#ifdef LENET_UART
#include "uart_demo.h"
#else
static void run_demo(void)
{
#ifdef LENET_FULL
    int result = classify(0, input_input, sizeof input_input, CONV1);
    char msg[] = "FULL=?";
    if (result >= 0) msg[5] = result + '0';
    puts(msg);
#else
    char single[] = "FC3=?";
    char chain[] = "CHAIN=?";
    int digit = classify(0, relu4_input, sizeof relu4_input, FC3);
    if (digit < 0) {
        puts("FC3_FAIL");
        return;
    }
    single[4] = '0' + digit;
    puts(single);

    digit = classify(1, relu2_input, sizeof relu2_input, POOL2);
    if (digit < 0) {
        puts("CHAIN_FAIL");
        return;
    }
    chain[6] = '0' + digit;
    puts(chain);
#endif
}
#endif
#endif
#endif

int main(void)
{
    _init();
    puts("LENET_BOOT_01");
    if (check_register()) {
        puts("ICB_PASS");
#ifndef LENET_BOOT_ONLY
#ifdef LENET_BENCH
        int a = measure(0), b = measure(1);
        puts(a && b ? "BENCH_OK" : "FAIL");
#elif defined(LENET_BENCH_OPS)
        puts(measure_ops() ? "BENCH_OK" : "FAIL");
#elif defined(LENET_UART)
        run_uart();
#else
        run_demo();
#endif
#endif
    } else {
        puts("ICB_FAIL");
    }
    for (;;) {
        // 保持运行，留出时间让串口发完最后一个字符。
    }
}
