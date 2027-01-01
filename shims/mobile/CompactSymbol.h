#pragma once
#include <ctype.h>
#include <math.h>
#include <stdbool.h>
#include <stdlib.h>

// Compact symbol exporters fit the envelope of the coordinates (including
// Bezier control points) to the viewBox. Measure that envelope across paths.
typedef struct { double left, top, right, bottom; } EncoreSymbolBounds;

static bool encoreMeasureSymbolPath(const char *p, EncoreSymbolBounds *b) {
    if (!p || *p != 'M') return false;
    int stride = 0, count = 0;
    while (*p) {
        if (isspace((unsigned char)*p) || *p == ',') { ++p; continue; }
        if (isalpha((unsigned char)*p)) {
            if (stride && (!count || count % stride)) return false;
            switch (*p++) {
                case 'M': case 'L': stride = 2; break;
                case 'Q': stride = 4; break;
                case 'C': stride = 6; break;
                case 'Z': if (!stride) return false; stride = 0; break;
                default: return false;
            }
            count = 0;
            continue;
        }
        if (!stride) return false;
        char *end;
        double v = strtod(p, &end);
        if (end == p || !isfinite(v)) return false;
        if (count % 2) { b->top = fmin(b->top, v); b->bottom = fmax(b->bottom, v); }
        else { b->left = fmin(b->left, v); b->right = fmax(b->right, v); }
        ++count;
        p = end;
    }
    return !stride || (count && count % stride == 0);
}

static bool encoreNeedsSymbolTransform(EncoreSymbolBounds b, const double m[6], double w, double h) {
    // Require both evidence of clipping without the transform and a tight
    // match after it. Allow for rounding in the serialized matrix and paths.
    double dx = w * 1e-4, dy = h * 1e-4;
    if (b.left >= -dx && b.top >= -dy && b.right <= w + dx && b.bottom <= h + dy) return false;
    return fabs(b.left * m[0] + m[4]) <= dx && fabs(b.right * m[0] + m[4] - w) <= dx &&
           fabs(b.top * m[3] + m[5]) <= dy && fabs(b.bottom * m[3] + m[5] - h) <= dy;
}
