#ifndef ZSignBridge_h
#define ZSignBridge_h
#ifdef __cplusplus
extern "C" {
#endif
#include <stddef.h>
int zsign_run(int argc, char **argv);
/// Extracts the main app's Info.plist from an IPA. Caller frees *outBuf. Returns 0 on success.
int ipa_read_info_plist(const char *ipaPath, unsigned char **outBuf, size_t *outLen);
#ifdef __cplusplus
}
#endif
#endif
