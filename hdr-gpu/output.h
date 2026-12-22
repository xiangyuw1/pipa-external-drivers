#pragma once

#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct output {
    bool original, unmanaged, native, pq, enabled, multiple, video;
};

static bool starts(const char *line, const char *prefix) {
    return strncmp(line, prefix, strlen(prefix)) == 0;
}

static struct output parse_output(FILE *stream) {
    struct output state = {0};
    bool primary = false, surface = false, pq = false;
    char *line = NULL;
    size_t size = 0;
    while (getline(&line, &size, stream) >= 0) {
        line[strcspn(line, "\r\n")] = 0;
        if (starts(line, "DisplayColorSetting:")) {
            state.original = !strcmp(line, "DisplayColorSetting: Unknown 258");
            state.unmanaged = !strcmp(line, "DisplayColorSetting: Unmanaged");
        } else if (starts(line, "Display ") && strstr(line, " (physical,")) {
            primary = starts(line, "Display 0 ");
            state.multiple |= !primary;
            surface = false;
        } else if (starts(line, "Display ") && strstr(line, " (virtual,")) {
            primary = false;
            surface = false;
        } else if (primary) {
            if (starts(line, "   isEnabled=true ")) state.enabled = true;
            if (starts(line, "   colorMode=")) {
                state.pq = strstr(line, "colorMode=BT2100_PQ (11)") != NULL;
                state.native = strstr(line, "colorMode=NATIVE (0)") != NULL;
            } else if (starts(line, "  - Output Layer ")) {
                surface = strstr(line, "SurfaceView[") && !strstr(line, "Background for ");
                pq = false;
            } else if (surface && starts(line, "      forceClientComposition=")) {
                pq = strstr(line, " dataspace=BT2020_ITU_PQ (") || strstr(line, " dataspace=BT2020_PQ (");
            } else if (surface && starts(line, "      hwc:")) {
                state.video |= pq && strstr(line, " composition=CLIENT ");
                surface = false;
            }
        }
    }
    free(line);
    return state;
}

static bool eligible(struct output state) {
    return state.enabled && !state.multiple && state.video;
}
