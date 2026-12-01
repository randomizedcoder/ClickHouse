#include "config.h"

#if USE_LIBPQXX

#include <gtest/gtest.h>

#include <Storages/PostgreSQL/parsePostgreSQLLSN.h>
#include <Common/Exception.h>

#include <fmt/format.h>

#include <limits>
#include <optional>
#include <string_view>
#include <vector>


using namespace DB;

namespace DB::ErrorCodes
{
    extern const int CANNOT_PARSE_TEXT;
}

namespace
{

/// One row: `expected` is the parsed value, or `throws` when parsing must throw `CANNOT_PARSE_TEXT`.
struct Case
{
    std::string_view description;
    std::string_view input;
    std::optional<UInt64> expected;
};

constexpr std::nullopt_t throws = std::nullopt;

}

/// PostgreSQL prints an LSN as `%X/%X`: two hexadecimal numbers of 1 to 8 digits, see `pg_lsn_in`.
TEST(ParsePostgreSQLLSN, Table)
{
    const std::vector<Case> cases = {
        /// positive
        {"zero", "0/0", 0},
        {"typical value", "16/B374D848", 0x16B374D848ULL},
        {"lower case digits", "16/b374d848", 0x16B374D848ULL},
        {"only the lower half", "0/1", 1},
        {"only the upper half", "1/0", 1ULL << 32},
        {"leading zeros", "00000001/00000002", (1ULL << 32) | 2},
        /// negative
        {"empty string", "", throws},
        {"not a number", "abc", throws},
        {"no slash", "16", throws},
        {"nothing after the slash", "16/", throws},
        {"nothing before the slash", "/B374D848", throws},
        {"only a slash", "/", throws},
        {"not a hex digit", "G/1", throws},
        {"two slashes", "1/2/3", throws},
        {"text after the value", "16/B374D848 junk", throws},
        /// boundary
        {"largest value", "FFFFFFFF/FFFFFFFF", std::numeric_limits<UInt64>::max()},
        {"largest signed value", "7FFFFFFF/FFFFFFFF", static_cast<UInt64>(std::numeric_limits<Int64>::max())},
        {"lower half one past 32 bits", "0/100000000", throws},
        {"upper half one past 32 bits", "100000000/0", throws},
        {"9 digits that fit in 32 bits", "000000001/0", throws},
        /// corner
        {"minus sign", "-1/0", throws},
        {"plus sign", "+1/0", throws},
        {"0x prefix", "0x16/1", throws},
        {"leading space", " 16/1", throws},
        {"space after the slash", "16/ 1", throws},
        {"trailing space", "16/1 ", throws},
        {"null byte inside", std::string_view("16/1\0" "2", 6), throws},
    };

    for (const auto & c : cases)
    {
        SCOPED_TRACE(fmt::format("{}: '{}'", c.description, c.input));
        if (c.expected)
        {
            EXPECT_EQ(parsePostgreSQLLSN(c.input), *c.expected);
            continue;
        }

        bool threw = false;
        try
        {
            const UInt64 got = parsePostgreSQLLSN(c.input);
            ADD_FAILURE() << "expected an exception, got " << got;
        }
        catch (const Exception & e)
        {
            threw = true;
            EXPECT_EQ(e.code(), ErrorCodes::CANNOT_PARSE_TEXT) << e.message();
        }
        EXPECT_TRUE(threw);
    }
}

#endif
