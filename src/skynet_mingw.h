#ifndef WLUA_SKYNET_MINGW_H
#define WLUA_SKYNET_MINGW_H

#include <winsock2.h>

static inline int wlua_skynet_setsockopt(SOCKET fd, int level, int option, const char *value, int size) {
    if (level == SOL_SOCKET && option == SO_REUSEADDR) {
        int type;
        int type_size = sizeof(type);
        // Winsock address reuse allows a second listener to bind an occupied TCP port.
        if (getsockopt(fd, SOL_SOCKET, SO_TYPE, (char *)&type, &type_size) == 0 && type == SOCK_STREAM) {
            return 0;
        }
    }
    return setsockopt(fd, level, option, value, size);
}

#define setsockopt wlua_skynet_setsockopt
#endif
