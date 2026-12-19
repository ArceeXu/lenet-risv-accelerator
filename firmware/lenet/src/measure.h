// 单次测量小于 2^32 个周期，使用无符号差值允许计数器跨零。
static inline uint32_t ticks(void)
{
    uint32_t count;
    __asm__ volatile("csrr %0, mcycle" : "=r"(count) :: "memory");
    return count;
}

// 仅输出小于 2^31 的周期数及有符号字节，避免链接大型格式化库。
static char *append_number(char *p, int32_t value)
{
    char digits[10];
    unsigned n = 0;
    uint32_t magnitude = (uint32_t)value;
    *p++ = ' ';
    if (value < 0) {
        *p++ = '-';
        magnitude = 0u - magnitude;
    }
    do {
        digits[n++] = '0' + magnitude % 10;
        magnitude /= 10;
    } while (magnitude);
    while (n)
        *p++ = digits[--n];
    return p;
}
