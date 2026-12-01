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
        {"typical value, upper case", "16/B374D848", 0x16B374D848ULL},
        {"typical value, lower case", "16/b374d848", 0x16B374D848ULL},
        /// negative
        {"empty string", "", throws},
        {"no slash", "16", throws},
        {"nothing after the slash", "16/", throws},
        {"nothing before the slash", "/B374D848", throws},
        {"not a hex digit", "G/1", throws},
        {"text after the value", "16/B374D848 junk", throws},
        /// boundary
        {"largest value, 8 digits in each half", "FFFFFFFF/FFFFFFFF", std::numeric_limits<UInt64>::max()},
        {"9 digits in the lower half", "0/100000000", throws},
        {"9 digits in the upper half", "100000000/0", throws},
        /// corner
        {"minus sign, `sscanf` took it", "-1/0", throws},
        {"leading space, `sscanf` took it", " 16/1", throws},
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
