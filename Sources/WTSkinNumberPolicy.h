#pragma once

// Small locale-independent decimal parser shared by all numeric editors. No exponent,
// partial parse, or silent clamp: an out-of-range/off-step value leaves confirmation disabled.
static inline int WTSkinParseNumber(const char *input, double low, double high, double step, double *result) {
    if (!input || !result || !(low <= high) || !(step > 0)) return 0;
    int negative = *input == '-';
    if (*input == '+' || negative) ++input;
    double value = 0, place = 1;
    int fractional = 0, digits = 0, count = 0;
    for (; *input; ++input) {
        if (++count > 40) return 0;
        if (*input == '.' || *input == ',') {
            if (fractional) return 0;
            fractional = 1;
            continue;
        }
        if (*input < '0' || *input > '9') return 0;
        ++digits;
        int digit = *input - '0';
        if (fractional) { place /= 10; value += digit * place; }
        else value = value * 10 + digit;
    }
    if (negative) value = -value;
    if (!digits || !(value >= low && value <= high)) return 0;
    double units = (value - low) / step;
    if (!(units >= 0 && units < 10000000)) return 0;
    int nearest = (int)(units + .5);
    double delta = units - nearest;
    if (delta < -.0000001 || delta > .0000001) return 0;
    *result = low + nearest * step;
    return 1;
}
