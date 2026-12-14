#include <stdlib.h>
#include <string.h>
#include "wireguard.h"

void wgSetLogger(void *context, logger_fn_t logger_fn) {}

int wgTurnOn(const char *settings, int32_t tun_fd) { return -1; }

void wgTurnOff(int handle) {}

int64_t wgSetConfig(int handle, const char *settings) { return -1; }

char *wgGetConfig(int handle) { return NULL; }

void wgBumpSockets(int handle) {}

void wgDisableSomeRoamingForBrokenMobileSemantics(int handle) {}

const char *wgVersion() { return strdup("simulator-stub"); }
