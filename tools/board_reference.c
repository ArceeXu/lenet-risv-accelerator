#include "lenet_int8.h"
#include <stdio.h>

// 从原始图像重新计算每一类的分数，独立复核实板输出。
int main(void)
{
    static lenet_workspace workspace;
    uint8_t pixels[784];
    int8_t input[784], scores[10];
    int prediction;
    FILE *images = fopen("data/raw/MNIST/raw/t10k-images-idx3-ubyte", "rb");
    if (!images || fseek(images, 16, SEEK_SET))
        return 1;
    for (int i = 0; i < 100; i++) {
        if (fread(pixels, 1, sizeof pixels, images) != sizeof pixels)
            return 2;
        for (int k = 0; k < 784; k++)
            input[k] = (pixels[k] * 127 + 127) / 255;
        if (lenet_predict(input, &workspace, scores, &prediction, NULL, NULL))
            return 3;
        printf("%d %d", i, prediction);
        for (int k = 0; k < 10; k++)
            printf(" %d", scores[k]);
        putchar('\n');
    }
    return fclose(images) != 0;
}
