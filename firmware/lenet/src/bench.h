// Compiled only in the benchmark image.
#include "../../../software/conv_int8.c"
#include "../../../data/weights/int8/conv1_weight.h"
#include "../../../data/weights/int8/conv1_bias.h"
#include "../../../data/weights/int8/conv1_multiplier.h"
#include "../../../data/weights/int8/conv1_shift.h"
#include "../../../data/weights/int8/conv2_weight.h"
#include "../../../data/weights/int8/conv2_bias.h"
#include "../../../data/weights/int8/conv2_multiplier.h"
#include "../../../data/weights/int8/conv2_shift.h"
static int8_t ref[3456], got[3456];
static inline unsigned ticks(void) {
    unsigned n;
    __asm__ volatile("csrr %0, mcycle" : "=r"(n) :: "memory");
    return n;
}
static void number(unsigned n) {
    char buf[12];
    unsigned i=11;
    buf[i]=0;
    do { buf[--i]='0'+n%10; n/=10; } while(n);
    puts(buf+i);
}
static int measure(int second) {
    const uint8_t *x=second ? pool1_input : input_input;
    unsigned size=second ? 864 : 784, count=second ? 1024 : 3456;
    unsigned begin=ticks();
    int rc=lenet_conv_int8((const int8_t*)x, second?conv2_weight:conv1_weight,
        second?conv2_bias:conv1_bias, second?conv2_multiplier:conv1_multiplier,
        second?conv2_shift:conv1_shift, second?6:1,second?12:28,second?12:28,
        second?16:6,5,1,NULL,ref);
    unsigned sw=ticks()-begin;
    if(rc) return 0;
    begin=ticks();
    LENET_CONTROL=CLEAR;
    LENET_BANK=0;
    LENET_DATA_ADDR=0;
    for(unsigned i=0;i<size;i++) LENET_DATA_WRITE=x[i];
    unsigned start=ticks();
    if(!run_layer(0,5+second,0)) return 0;
    unsigned kernel=ticks()-start;
    LENET_BANK=1;
    LENET_DATA_ADDR=0;
    for(unsigned i=0;i<count;i++) got[i]=(int8_t)LENET_DATA_READ;
    unsigned total=ticks()-begin;
    if(LENET_STATUS!=DONE || !kernel || !total) return 0;
    for(unsigned i=0;i<count;i++) if(ref[i]!=got[i]) return 0;
    puts(second?"CONV2":"CONV1");
    number(sw); number(kernel); number(total); number(layer_cycles[0][5+second]);
    return sw/total>=10;
}
