#include "Vbench_top.h"
#include <cstdio>
#include <fstream>
#include <iterator>
#include <string>

static double t;
double sc_time_stamp() { return t; }

// 板载输入时钟 50 MHz，每个串口位占 434 个输入时钟周期。一帧含两字节同步头、784 个像素和两字节校验值。
constexpr int BIT_CYCLES = 434;
constexpr int PACKET_BYTES = 788;

int main(int argc, char **argv)
{
    Vbench_top soc;
    std::string packets, line;
    if (argc > 2) return 4;
    const bool relu = argc == 2 && std::string(argv[1]) == "--relu";
    const bool uart = argc == 2 && !relu;
    const int frame_bytes = relu ? 1 : PACKET_BYTES;
    int relu_runs = 0;
    if (uart) {
        std::ifstream file(argv[1], std::ios::binary);
        packets.assign(std::istreambuf_iterator<char>(file), {});
        if (packets.empty() || packets.size() % PACKET_BYTES) return 4;
    }
    size_t sent = 0;
    int timer = 0, bit = 0, byte = 0, send_cycle = -1;
    bool armed = false, test_crc = true;
    const long long limit = 30000000LL + 5000000LL * (packets.size() / PACKET_BYTES);
    // 冷启动时先等板级计数器完成复位，随后等待 UART 发送脚进入空闲高电平。
    constexpr int RESET_END = 65540;
    for (long long i = 0; i < limit; ++i) {
        soc.rst_n = 1;
        soc.rx = 1;
        if (send_cycle >= 0) {
            int symbol = send_cycle / BIT_CYCLES;
            int offset = symbol / 10;
            int field = symbol % 10;
            unsigned char data = relu ? 'R' : packets[sent + offset];
            if (test_crc && offset == PACKET_BYTES - 1) data ^= 1;
            if (field == 0) soc.rx = 0;
            else if (field <= 8) soc.rx = (data >> (field - 1)) & 1;
            if (++send_cycle == frame_bytes * 10 * BIT_CYCLES) send_cycle = -1;
        }
        soc.clk = 0; soc.eval(); t += 10;
        soc.clk = 1; soc.eval(); t += 10;
        if (!armed) {
            armed = soc.tx && i > RESET_END;
            continue;
        }
        if (!timer) {
            if (!soc.tx) { timer = BIT_CYCLES * 3 / 2; bit = byte = 0; }
        } else if (!--timer) {
            if (bit < 8) {
                byte |= soc.tx << bit++;
                timer = BIT_CYCLES;
                continue;
            }
            if (!soc.tx) return 2;
            if (byte == '\r') continue;
            putchar(byte);
            fflush(stdout);
            if (byte != '\n') {
                line += char(byte);
                continue;
            }
            if (line == "FAIL" || line == "ICB_FAIL" || line == "trap") return 1;
            if (!uart && line == "BENCH_OK") {
                // 独立激活固件上电自测一次，再按实板协议逐轮发送五次请求。
                if (!relu || ++relu_runs == 6) return 0;
                send_cycle = 0;
            }
            if (uart) {
                // 先故意发送一个校验错误的包，再连续发送正常图片。
                if (line == "READY") send_cycle = 0;
                else if (test_crc && line == "ERR CRC") {
                    test_crc = false;
                    send_cycle = 0;
                } else if (!test_crc && line.find("RESULT ") == 0) {
                    sent += PACKET_BYTES;
                    if (sent == packets.size()) return 0;
                    send_cycle = 0;
                } else if (line != "LENET_BOOT_01" && line != "ICB_PASS") return 5;
            }
            line.clear();
        }
    }
    fprintf(stderr, "Timeout waiting for UART output\n");
    return 3;
}
