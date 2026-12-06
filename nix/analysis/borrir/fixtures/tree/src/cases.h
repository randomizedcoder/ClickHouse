#pragma once

template <typename T>
T leak_in_header(T value)
{
    T * p = new T(value);
    return *p + 1;
}

[[gnu::always_inline]] inline int leak_always_inline(int value)
{
    int * p = new int(value);
    return *p + 1;
}
