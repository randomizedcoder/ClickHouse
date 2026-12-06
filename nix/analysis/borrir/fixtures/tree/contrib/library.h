#pragma once

inline int contrib_leak(int value)
{
    int * p = new int(value);
    return *p + 1;
}
