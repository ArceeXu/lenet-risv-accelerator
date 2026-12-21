// 直接驱动真实片内总线外设，评估多样本正确率。此测试不含 E203 和串口。
#include "Vlenet_icb_reg.h"
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <stdexcept>
#include <string>

static Vlenet_icb_reg dut;

static void cycle()
{
    dut.clk = 0;
    dut.eval();
    dut.clk = 1;
    dut.eval();
}

static uint32_t transfer(unsigned offset, bool read, uint32_t value = 0)
{
    if (!dut.cmd_ready) throw std::runtime_error("unexpected busy bus");
    dut.cmd_addr = offset;
    dut.cmd_read = read;
    dut.cmd_wdata = value;
    dut.cmd_valid = 1;
    cycle();
    dut.cmd_valid = 0;
    if (!dut.rsp_valid) cycle();
    if (!dut.rsp_valid || dut.rsp_err) throw std::runtime_error("ICB response error");
    uint32_t result = dut.rsp_rdata;
    cycle();
    return result;
}

static int predict(const unsigned char *pixels)
{
    transfer(0, false, 2);
    transfer(16, false, 0);
    transfer(20, false, 0);
    for (int i = 0; i < 784; ++i)
        transfer(24, false, (pixels[i] * 127 + 127) / 255);
    unsigned bank = 0;
    for (int op : {5, 0, 6, 1, 2, 3, 4}) {
        transfer(16, false, bank);
        transfer(12, false, op);
        transfer(0, false, 1);
        for (int wait = 0; ; ++wait) {
            uint32_t status = transfer(8, true);
            if (status == 2) break;
            if (status != 1 || wait > 40000) throw std::runtime_error("invalid status or timeout");
        }
        bank ^= 1;
    }
    transfer(16, false, bank);
    transfer(20, false, 0);
    std::array<int, 10> scores;
    for (int &score : scores) {
        score = static_cast<int32_t>(transfer(28, true));
        if (score < -127 || score > 127) throw std::runtime_error("invalid score");
    }
    return std::max_element(scores.begin(), scores.end()) - scores.begin();
}

int main(int argc, char **argv)
{
    const int count = argc == 2 ? std::stoi(argv[1]) : 10000;
    if (count < 1 || count > 10000) return 2;
    std::ifstream images("../data/raw/MNIST/raw/t10k-images-idx3-ubyte", std::ios::binary);
    std::ifstream labels("../data/raw/MNIST/raw/t10k-labels-idx1-ubyte", std::ios::binary);
    std::ifstream reference("../data/c_eval/python_int8_predictions.bin", std::ios::binary);
    images.seekg(16);
    labels.seekg(8);
    dut.rst_n = 0;
    dut.cmd_valid = 0;
    dut.cmd_wmask = 15;
    dut.rsp_ready = 1;
    cycle();
    dut.rst_n = 1;
    cycle();
    int correct = 0;
    for (int i = 0; i < count; ++i) {
        unsigned char pixels[784];
        images.read(reinterpret_cast<char *>(pixels), sizeof pixels);
        int label = labels.get(), expected = reference.get();
        if (!images || label < 0 || label > 9 || expected < 0 || expected > 9) return 2;
        int digit = predict(pixels);
        if (digit != expected) {
            fprintf(stderr, "Mismatch sample=%d got=%d expected=%d\n", i, digit, expected);
            return 1;
        }
        correct += digit == label;
        if (i == 9 || i == 99 || (i + 1) % 1000 == 0 || i + 1 == count) {
            printf("ICB matched=%d correct=%d accuracy=%.2f%%\n", i + 1, correct, 100.0 * correct / (i + 1));
            fflush(stdout);
        }
    }
    dut.final();
    puts("PASS: ICB predictions");
}
