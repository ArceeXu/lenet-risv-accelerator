// 独立测速镜像专用。每种有符号字节出现四次。
#include "measure.h"
enum { RELU_SIZE = 1024 };
static int8_t inputs[RELU_SIZE], reference[RELU_SIZE], received[RELU_SIZE];

static __attribute__((noinline)) void relu_c(const int8_t *src, int8_t *dst)
{
    for (unsigned i = 0; i < RELU_SIZE; ++i)
        dst[i] = src[i] < 0 ? 0 : src[i];
}

static int measure_relu(void)
{
    for (unsigned i = 0; i < RELU_SIZE; ++i)
        inputs[i] = (int)((i * 73 + 19) & 255) - 128;
    uint32_t begin = ticks();
    relu_c(inputs, reference);
    uint32_t sw = ticks() - begin;
    begin = ticks();
    LENET_CONTROL = CLEAR;
    LENET_BANK = 0;
    LENET_DATA_ADDR = 0;
    for (unsigned i = 0; i < RELU_SIZE; ++i)
        LENET_DATA_WRITE = (uint8_t)inputs[i];
    uint32_t start = ticks();
    // 此镜像只接激活测试夹具，沿用操作码零进行启动。
    if (!run_layer(0, 0, 0))
        return 0;
    uint32_t kernel = ticks() - start;
    LENET_BANK = 1;
    LENET_DATA_ADDR = 0;
    for (unsigned i = 0; i < RELU_SIZE; ++i)
        received[i] = (int8_t)LENET_DATA_READ;
    uint32_t total = ticks() - begin;
    if (LENET_STATUS != DONE || !sw || !kernel || !total)
        return 0;
    for (unsigned i = 0; i < RELU_SIZE; ++i)
        if (reference[i] != received[i] || received[i] != (inputs[i] > 0 ? inputs[i] : 0))
            return 0;
    char line[96] = "RELU";
    char *p = append_number(line + 4, RELU_SIZE);
    p = append_number(p, sw);
    p = append_number(p, kernel);
    p = append_number(p, total);
    p = append_number(p, layer_cycles[0][0]);
    *p = 0;
    puts(line);
    return 1;
}

// 上电先跑一轮供仿真核验，此后由主机逐次请求，避免连续输出挤满串口。
static void run_relu_benchmark(void)
{
    for (;;) {
        puts(measure_relu() ? "BENCH_OK" : "FAIL");
        while (UART0_REG(UART_REG_RXFIFO) != (uint32_t)'R') {
            // 接收等待位于计时区间之外。
        }
    }
}
