#include "Vbench_top.h"
#include <cstdio>
#include <string>
static double t;
double sc_time_stamp() { return t; }
int main(){
    Vbench_top soc;
    bool armed=false;
    int timer=0, bit=0, byte=0;
    std::string line;
    // Warm up the slow clock so the reset pulse reaches both clock domains.
    for(int i=0;i<30000000;i++){
        soc.rst_n=(i<40000 || i>=56000);
        soc.clk=0; soc.eval(); t+=10;
        soc.clk=1; soc.eval(); t+=10;
        if(!armed){ armed=soc.tx && i>56000; continue; }
        if(!timer){
            if(!soc.tx){timer=651; bit=byte=0;}
        } else if(!--timer){
            if(bit<8){byte|=soc.tx<<bit++; timer=434;}
            else {
                if(!soc.tx) return 2;
                putchar(byte); fflush(stdout);
                if(byte==10){
                    if(line=="BENCH_OK") return 0;
                    if(line=="FAIL") return 1;
                    line.clear();
                } else if(byte!=13) line+=char(byte);
            }
        }
    }
    return 3;
}
