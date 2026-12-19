// 每个镜像用同一层的完整输入。软件按输出神经元分块，硬件始终运行完整层。
#include "bench_tile.h"
#if OP_CODE < 2
#include "../../../software/pool_int8.c"
#else
#include "../../../software/conv_int8.c"
#include "../../../software/fc_int8.c"
#endif

static int measure_ops(void)
{
    static int8_t reference[ROWS], received[OUTPUTS];
    uint32_t begin = ticks();
#if OP_CODE < 2
    int rc = lenet_max_pool(features, CHANNELS, WIDTH, WIDTH, reference);
#else
    int rc = lenet_linear(features, weights, biases, multipliers, shifts,
                          sizeof features, ROWS, OP_CODE != FC3, NULL, reference);
#endif
    uint32_t sw = ticks() - begin;
    if (rc)
        return 0;
    begin = ticks();
    LENET_CONTROL = CLEAR;
    LENET_BANK = 0;
    LENET_DATA_ADDR = 0;
    // 单层测试使用固定长度，展开搬运循环以减少分支，仍逐字节访问同一外设。
#if OP_CODE == 4
    // FC3 输入 84 字节、输出 10 字节，完整展开后仍可装入指令存储器。
    #pragma GCC unroll 128
#else
    #pragma GCC unroll 4
#endif
    for (unsigned i = 0; i < sizeof features; ++i)
        LENET_DATA_WRITE = (uint8_t)features[i];
    uint32_t start = ticks();
    if (!run_layer(0, OP_CODE, 0))
        return 0;
    uint32_t kernel = ticks() - start;
    LENET_BANK = 1;
    LENET_DATA_ADDR = 0;
#if OP_CODE == 4
    // FC3 输入 84 字节、输出 10 字节，完整展开后仍可装入指令存储器。
    #pragma GCC unroll 128
#else
    #pragma GCC unroll 4
#endif
    for (unsigned i = 0; i < OUTPUTS; ++i)
        received[i] = (int8_t)LENET_DATA_READ;
    uint32_t total = ticks() - begin;
    if (LENET_STATUS != DONE || !sw || !kernel || !total)
        return 0;
    for (unsigned i = 0; i < ROWS; ++i)
        if (reference[i] != received[FIRST_ROW + i])
            return 0;

    char line[96] = "TIME";
    char *p = append_number(line + 4, OP_CODE);
    p = append_number(p, FIRST_ROW);
    p = append_number(p, ROWS);
    p = append_number(p, sw);
    p = append_number(p, kernel);
    p = append_number(p, total);
    p = append_number(p, layer_cycles[0][OP_CODE]);
    *p = 0;
    puts(line);
    return 1;
}
