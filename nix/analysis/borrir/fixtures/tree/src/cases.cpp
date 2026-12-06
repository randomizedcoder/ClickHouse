// Cases for the borrIR self-test; ../../expected.json is the table.
#include <cstdlib>
#include <cstring>
#include <new>

#include "cases.h"
#include "../contrib/library.h"

struct Node
{
    int value = 0;
    Node * next = nullptr;
};

void mayThrow();
void keep(Node *);
void use(const int *);

// Positive.

int use_after_delete()
{
    int * p = new int(1);
    delete p;
    return *p;
}

void double_delete()
{
    int * p = new int(1);
    delete p;
    delete p;
}

void double_delete_array()
{
    int * p = new int[8];
    delete[] p;
    delete[] p;
}

int leak_new()
{
    int * p = new int(1);
    return *p;
}

int leak_array()
{
    int * p = new int[8]();
    return p[3];
}

int leak_early_return(bool early)
{
    int * p = new int(1);
    if (early)
        return 0;
    int res = *p;
    delete p;
    return res;
}

int & return_local()
{
    int x = 1;
    use(&x);
    return x;
}

size_t leak_strdup(const char * s)
{
    char * d = strdup(s);
    return d ? strlen(d) : 0;
}

int use_after_conditional_delete(bool cond)
{
    int * p = new int(1);
    if (cond)
        delete p;
    return *p;
}

// Negative.

int new_delete()
{
    int * p = new int(1);
    int res = *p;
    delete p;
    return res;
}

int * return_owned()
{
    return new int(1);
}

void store_in_member(Node & node)
{
    node.next = new Node;
}

void pass_to_capturing_call()
{
    keep(new Node);
}

struct Owner
{
    explicit Owner(int * p_) : p(p_) {}
    ~Owner() { delete p; }
    int * p;
};

int raii()
{
    Owner owner(new int(1));
    mayThrow();
    return *owner.p;
}

// Boundary.

int nothrow_new_checked()
{
    int * p = new (std::nothrow) int(1);
    if (!p)
        return 0;
    int res = *p;
    delete p;
    return res;
}

void delete_null()
{
    int * p = nullptr;
    delete p;
}

void delete_then_new(int n)
{
    int * p = new int(n);
    delete p;
    p = new int(n + 1);
    delete p;
}

// Corner.

int placement_new()
{
    alignas(int) char storage[sizeof(int)];
    return *new (storage) int(1);
}

int two_mutable_references(Node & node)
{
    int & a = node.value;
    int & b = node.value;
    a = 1;
    b = 2;
    return a;
}

int calls_header_leak()
{
    return leak_in_header<int>(1) + leak_in_header<long>(1);
}

int calls_always_inline()
{
    return leak_always_inline(1);
}

int calls_contrib()
{
    return contrib_leak(1);
}

int delete_after_invoke()
{
    int * p = new int(1);
    try
    {
        mayThrow();
    }
    catch (...)
    {
        delete p;
        return 0;
    }
    delete p;
    return 1;
}
