#include <stdlib.h>

int c_leak(void)
{
    int * p = malloc(sizeof(int));
    if (!p)
        return 0;
    *p = 1;
    return *p;
}

void c_safe(void)
{
    int * p = malloc(sizeof(int));
    free(p);
}
