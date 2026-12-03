#include <gtest/gtest.h>

#include <AggregateFunctions/AggregateFunctionFactory.h>
#include <AggregateFunctions/IAggregateFunction.h>
#include <Core/Defines.h>
#include <Core/Field.h>
#include <Core/Names.h>
#include <DataTypes/DataTypesNumber.h>
#include <IO/ReadBufferFromString.h>
#include <IO/VarInt.h>
#include <IO/WriteBufferFromString.h>
#include <IO/WriteHelpers.h>
#include <Interpreters/AggregateDescription.h>
#include <Parsers/NullsAction.h>
#include <Common/Exception.h>
#include <Common/tests/gtest_global_register.h>

#include <exception>
#include <string_view>
#include <vector>

using namespace DB;

namespace DB::ErrorCodes
{
    extern const int ATTEMPT_TO_READ_AFTER_EOF;
    extern const int CANNOT_READ_ALL_DATA;
    extern const int TOO_LARGE_ARRAY_SIZE;
}

/// The aggregate descriptions of a query plan come from the network.
/// Each count in them is checked before memory is allocated for it.

namespace
{

constexpr UInt64 LIMIT = DEFAULT_NATIVE_BINARY_MAX_NUM_COLUMNS;

/// No exception.
constexpr int OK = 0;
/// An exception that is not a `DB::Exception`, for example `std::length_error`.
constexpr int NOT_DB_EXCEPTION = -1;

enum class Layout : uint8_t
{
    WithArguments,     /// `deserializeAggregateDescriptions`
    WithoutArguments,  /// `deserializeAggregateDescriptionsWithoutArguments`
};

/// The count that the case sets. The stream ends right after this count.
enum class Count : uint8_t
{
    Aggregates,
    Arguments,
    Parameters,
};

struct Case
{
    std::string_view description;
    Layout layout;
    Count count;
    UInt64 value;
    int expected_error_code;
};

/// Writes a correct stream for one `count` aggregate up to the count of the case, then stops.
String makeStream(const Case & c)
{
    String data;
    WriteBufferFromString out(data);

    auto finish = [&]
    {
        out.finalize();
        return data;
    };

    if (c.count == Count::Aggregates)
    {
        writeVarUInt(c.value, out);
        return finish();
    }
    writeVarUInt(1, out);
    writeStringBinary("c", out);

    if (c.layout == Layout::WithoutArguments)
        writeStringBinary("count", out);

    if (c.count == Count::Arguments)
    {
        writeVarUInt(c.value, out);
        return finish();
    }
    writeVarUInt(0, out);

    if (c.layout == Layout::WithArguments)
        writeStringBinary("count", out);

    writeVarUInt(c.value, out);
    return finish();
}

int deserialize(Layout layout, const String & data, AggregateDescriptions & aggregates)
{
    ReadBufferFromString in(data);
    try
    {
        if (layout == Layout::WithArguments)
            deserializeAggregateDescriptions(aggregates, in, 0);
        else
            deserializeAggregateDescriptionsWithoutArguments(aggregates, in, 0);
    }
    catch (const Exception & e)
    {
        return e.code();
    }
    catch (const std::exception &)
    {
        return NOT_DB_EXCEPTION;
    }
    return OK;
}

}

TEST(AggregateDescription, DeserializeChecksCounts)
{
    tryRegisterAggregateFunctions();

    using enum Layout;
    using enum Count;

    const int too_large = ErrorCodes::TOO_LARGE_ARRAY_SIZE;
    /// The count is accepted, and then the stream ends.
    const int eof_in_var_uint = ErrorCodes::ATTEMPT_TO_READ_AFTER_EOF;
    const int eof_in_value = ErrorCodes::CANNOT_READ_ALL_DATA;

    const std::vector<Case> cases = {
        /// negative: one more than the limit
        {"aggregates, limit + 1", WithArguments, Aggregates, LIMIT + 1, too_large},
        {"arguments, limit + 1", WithArguments, Arguments, LIMIT + 1, too_large},
        {"parameters, limit + 1", WithArguments, Parameters, LIMIT + 1, too_large},
        {"no arguments layout: aggregates, limit + 1", WithoutArguments, Aggregates, LIMIT + 1, too_large},
        {"no arguments layout: argument types, limit + 1", WithoutArguments, Arguments, LIMIT + 1, too_large},
        {"no arguments layout: parameters, limit + 1", WithoutArguments, Parameters, LIMIT + 1, too_large},

        /// boundary: zero aggregates is a correct stream
        {"zero aggregates", WithArguments, Aggregates, 0, OK},
        {"no arguments layout: zero aggregates", WithoutArguments, Aggregates, 0, OK},
        /// boundary: the limit itself is accepted, the error is the end of the stream
        {"aggregates, limit", WithArguments, Aggregates, LIMIT, eof_in_var_uint},
        {"arguments, limit", WithArguments, Arguments, LIMIT, eof_in_var_uint},
        {"parameters, limit", WithArguments, Parameters, LIMIT, eof_in_value},
        {"no arguments layout: aggregates, limit", WithoutArguments, Aggregates, LIMIT, eof_in_var_uint},
        {"no arguments layout: argument types, limit", WithoutArguments, Arguments, LIMIT, eof_in_value},
        {"no arguments layout: parameters, limit", WithoutArguments, Parameters, LIMIT, eof_in_value},

        /// corner: a count that no container can hold
        {"aggregates, 2^62", WithArguments, Aggregates, 1ULL << 62, too_large},
        {"arguments, 2^62", WithArguments, Arguments, 1ULL << 62, too_large},
        {"parameters, 2^62", WithArguments, Parameters, 1ULL << 62, too_large},
        {"no arguments layout: aggregates, 2^62", WithoutArguments, Aggregates, 1ULL << 62, too_large},
        {"no arguments layout: argument types, 2^62", WithoutArguments, Arguments, 1ULL << 62, too_large},
        {"no arguments layout: parameters, 2^62", WithoutArguments, Parameters, 1ULL << 62, too_large},
    };

    for (const auto & c : cases)
    {
        SCOPED_TRACE(c.description);
        AggregateDescriptions aggregates;
        EXPECT_EQ(deserialize(c.layout, makeStream(c), aggregates), c.expected_error_code);
    }
}

/// positive: what the writer writes, the reader reads.
TEST(AggregateDescription, DeserializeReadsWhatSerializeWrites)
{
    tryRegisterAggregateFunctions();

    struct RoundTripCase
    {
        std::string_view description;
        Layout layout;
        String column_name;
        String function_name;
        Names argument_names;
        DataTypes argument_types;
        Array parameters;
        /// The layout without arguments does not write the argument names.
        Names expected_argument_names;
    };

    const DataTypes no_types;
    const DataTypes one_uint64 = {std::make_shared<DataTypeUInt64>()};
    const Array half = {Field(0.5)};

    const std::vector<RoundTripCase> cases = {
        /// boundary: no argument and no parameter
        {"count", Layout::WithArguments, "count()", "count", {}, no_types, {}, {}},
        {"no arguments layout: count", Layout::WithoutArguments, "count()", "count", {}, no_types, {}, {}},
        /// positive: one argument and one parameter
        {"quantile", Layout::WithArguments, "quantile(0.5)(x)", "quantile", {"x"}, one_uint64, half, {"x"}},
        {"no arguments layout: quantile", Layout::WithoutArguments, "quantile(0.5)(x)", "quantile", {"x"}, one_uint64, half, {}},
    };

    for (const auto & c : cases)
    {
        SCOPED_TRACE(c.description);

        AggregateFunctionProperties properties;
        AggregateDescriptions written(1);
        written[0].column_name = c.column_name;
        written[0].argument_names = c.argument_names;
        written[0].parameters = c.parameters;
        written[0].function
            = AggregateFunctionFactory::instance().get(c.function_name, NullsAction::EMPTY, c.argument_types, c.parameters, properties);

        String data;
        {
            WriteBufferFromString out(data);
            if (c.layout == Layout::WithArguments)
                serializeAggregateDescriptions(written, out, false, nullptr);
            else
                serializeAggregateDescriptionsWithoutArguments(written, out, false, nullptr);
        }

        AggregateDescriptions read;
        ASSERT_EQ(deserialize(c.layout, data, read), OK);
        ASSERT_EQ(read.size(), 1);
        EXPECT_EQ(read[0].column_name, c.column_name);
        EXPECT_EQ(read[0].function->getName(), c.function_name);
        EXPECT_EQ(read[0].argument_names, c.expected_argument_names);
        EXPECT_EQ(read[0].parameters, c.parameters);

        const auto & read_types = read[0].function->getArgumentTypes();
        ASSERT_EQ(read_types.size(), c.argument_types.size());
        for (size_t i = 0; i < read_types.size(); ++i)
            EXPECT_EQ(read_types[i]->getName(), c.argument_types[i]->getName());
    }
}
