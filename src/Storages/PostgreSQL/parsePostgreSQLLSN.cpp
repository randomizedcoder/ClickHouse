#include <Storages/PostgreSQL/parsePostgreSQLLSN.h>

#include <cstdio>
#include <string>


namespace DB
{

UInt64 parsePostgreSQLLSN(std::string_view lsn)
{
    const std::string lsn_str(lsn);
    UInt32 upper_half = 0;
    UInt32 lower_half = 0;
    std::sscanf(lsn_str.c_str(), "%X/%X", &upper_half, &lower_half); /// NOLINT
    return (static_cast<UInt64>(upper_half) << 32) + lower_half;
}

}
