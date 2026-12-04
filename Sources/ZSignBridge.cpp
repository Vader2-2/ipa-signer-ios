#include "ZSignBridge.h"
#include <getopt.h>
#include <unistd.h>
#include <stdlib.h>
#include <string.h>
#include "third-party/minizip/unzip.h"

// zsign.cpp is compiled with -Dmain=zsign_main
int zsign_main(int argc, char *argv[]);

extern "C" int zsign_run(int argc, char **argv) {
    optind = 1;
    optreset = 1; // let getopt_long parse again on repeat runs
    return zsign_main(argc, argv);
}

// True for "Payload/<Name>.app/Info.plist" (the main app, not plugins/frameworks)
static bool isMainInfoPlist(const char *name) {
    const char *prefix = "Payload/";
    if (strncmp(name, prefix, 8) != 0) return false;
    const char *rest = name + 8;
    const char *slash = strchr(rest, '/');
    if (!slash || slash - rest < 5 || strncmp(slash - 4, ".app", 4) != 0) return false;
    return strcmp(slash + 1, "Info.plist") == 0;
}

extern "C" int ipa_read_info_plist(const char *ipaPath, unsigned char **outBuf, size_t *outLen) {
    *outBuf = NULL;
    *outLen = 0;
    unzFile uf = unzOpen64(ipaPath);
    if (!uf) return -1;
    int rc = -2;
    char name[1024];
    for (int r = unzGoToFirstFile(uf); r == UNZ_OK; r = unzGoToNextFile(uf)) {
        unz_file_info64 info;
        if (unzGetCurrentFileInfo64(uf, &info, name, sizeof(name), NULL, 0, NULL, 0) != UNZ_OK) continue;
        if (!isMainInfoPlist(name) || info.uncompressed_size == 0 || info.uncompressed_size > (16u << 20)) continue;
        if (unzOpenCurrentFile(uf) != UNZ_OK) break;
        unsigned char *buf = (unsigned char *)malloc((size_t)info.uncompressed_size);
        int n = buf ? unzReadCurrentFile(uf, buf, (unsigned)info.uncompressed_size) : -1;
        unzCloseCurrentFile(uf);
        if (n == (int)info.uncompressed_size) {
            *outBuf = buf;
            *outLen = (size_t)n;
            rc = 0;
        } else {
            free(buf);
            rc = -3;
        }
        break;
    }
    unzClose(uf);
    return rc;
}
