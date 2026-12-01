#pragma once

#include <base/types.h>

#include <string_view>


namespace DB
{

/// Converts a PostgreSQL LSN (log sequence number, a WAL position) from its text form `upper/lower`,
/// two hexadecimal numbers such as `16/B374D848`, to a 64-bit number.
UInt64 parsePostgreSQLLSN(std::string_view lsn);

}
