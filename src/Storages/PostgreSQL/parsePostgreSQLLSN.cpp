#include <Storages/PostgreSQL/parsePostgreSQLLSN.h>

#include <Common/Exception.h>

#include <charconv>


namespace DB
{

namespace ErrorCodes
{
    extern const int CANNOT_PARSE_TEXT;
}

namespace
{

/// The same rules as `pg_lsn_in` in PostgreSQL: each half has 1 to 8 hexadecimal digits, and nothing else.
constexpr size_t MAX_DIGITS_IN_HALF = 8;

[[noreturn]] void throwBadLSN(std::string_view lsn)
{
    throw Exception(
        ErrorCodes::CANNOT_PARSE_TEXT,
        "Cannot parse PostgreSQL LSN '{}': expected two hexadecimal numbers of 1 to 8 digits separated by '/'",
        lsn);
}

UInt32 parseHalf(std::string_view half, std::string_view lsn)
{
    UInt32 value = 0;
    const char * end = half.data() + half.size();
    /// `std::from_chars` takes no sign, no `0x` prefix and no spaces. At most 8 digits always fit in `UInt32`.
    if (half.empty() || half.size() > MAX_DIGITS_IN_HALF || std::from_chars(half.data(), end, value, 16).ptr != end)
        throwBadLSN(lsn);
    return value;
}

}

UInt64 parsePostgreSQLLSN(std::string_view lsn)
{
    const size_t slash = lsn.find('/');
    if (slash == std::string_view::npos)
        throwBadLSN(lsn);

    const UInt64 upper_half = parseHalf(lsn.substr(0, slash), lsn);
    const UInt64 lower_half = parseHalf(lsn.substr(slash + 1), lsn);
    return (upper_half << 32) | lower_half;
}

}
