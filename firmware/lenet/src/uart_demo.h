// 协议由 tools/lenet_uart.py 和板端共同使用。通过 UART0 接收量化后的 28×28 图像。
enum { PIXELS = 784, GAP_CYCLES = SYSTEM_CLK_FREQ / 4 };

static int read_byte(int wait_forever)
{
    uint32_t start = ticks();
    do {
        uint32_t value = UART0_REG(UART_REG_RXFIFO);
        if (!(value & 0x80000000u))
            return (int)(value & 0xffu);
    } while (wait_forever || ticks() - start < GAP_CYCLES);
    return -1;
}

// CRC-16/CCITT-FALSE，初值 0xffff，多项式 0x1021，高字节先传。
static uint16_t update_crc(uint16_t crc, uint8_t value)
{
    crc ^= (uint16_t)value << 8;
    for (unsigned i = 0; i < 8; ++i)
        crc = (uint16_t)((crc << 1) ^ ((crc & 0x8000u) ? 0x1021u : 0));
    return crc;
}

static int receive_image(uint8_t *pixels)
{
    // 有效像素范围是 0 至 127。丢失同步时重新搜索帧头。
    unsigned header = 0;
    while (header != 0xa55a)
        header = ((header << 8) | (unsigned)read_byte(1)) & 0xffffu;

    uint16_t crc = 0xffff;
    int invalid = 0;
    for (unsigned i = 0; i < PIXELS; ++i) {
        int value = read_byte(0);
        if (value < 0)
            return -1;
        invalid |= value > 127;
        pixels[i] = (uint8_t)value;
        crc = update_crc(crc, pixels[i]);
    }
    int high = read_byte(0);
    if (high < 0)
        return -1;
    int low = read_byte(0);
    if (low < 0)
        return -1;
    if ((high << 8 | low) != crc)
        return -2;
    return invalid ? -3 : 0;
}

static void run_uart(void)
{
    static uint8_t pixels[PIXELS];
    puts("READY");
    for (;;) {
        int status = receive_image(pixels);
        if (status) {
            puts(status == -1 ? "ERR TIMEOUT" : status == -2 ? "ERR CRC" : "ERR PIXEL");
            continue;
        }
        // 计入数据存储器到外设的传输、七层调度、读回和分类，排除串口收发。
        uint32_t begin = ticks();
        int digit = classify(0, pixels, sizeof pixels, CONV1);
        uint32_t elapsed = ticks() - begin;
        if (digit < 0) {
            puts("ERR INFER");
            continue;
        }
        char line[80] = "RESULT ";
        char *p = line + 7;
        *p++ = '0' + digit;
        p = append_number(p, elapsed);
        for (unsigned i = 0; i < 10; ++i)
            p = append_number(p, scores[0][i]);
        *p = 0;
        puts(line);
    }
}
