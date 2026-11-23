#include "ZSignBridge.h"
#include <getopt.h>
#include <unistd.h>

// zsign.cpp is compiled with -Dmain=zsign_main
int zsign_main(int argc, char *argv[]);

extern "C" int zsign_run(int argc, char **argv) {
    optind = 1;
    optreset = 1; // let getopt_long parse again on repeat runs
    return zsign_main(argc, argv);
}
