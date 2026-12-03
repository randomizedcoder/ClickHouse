#include <gtest/gtest.h>

#include <Core/Block.h>
#include <Core/Defines.h>
#include <Core/Field.h>
#include <Core/ProtocolDefines.h>
#include <DataTypes/DataTypesNumber.h>
#include <IO/ReadBufferFromString.h>
#include <IO/VarInt.h>
#include <IO/WriteBufferFromString.h>
#include <IO/WriteHelpers.h>
#include <Interpreters/Aggregator.h>
#include <Interpreters/Context.h>
#include <Interpreters/SetSerialization.h>
#include <Processors/QueryPlan/AggregatingStep.h>
#include <Processors/QueryPlan/QueryPlanSerializationSettings.h>
#include <Processors/QueryPlan/Serialization.h>
#include <Processors/QueryPlan/WindowStep.h>
#include <Common/Exception.h>
#include <Common/tests/gtest_global_context.h>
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

/// The steps of a query plan come from the network.
/// Each count in them is checked before memory is allocated for it.

namespace
{

constexpr UInt64 LIMIT = DEFAULT_NATIVE_BINARY_MAX_NUM_COLUMNS;

/// No exception.
constexpr int OK = 0;
/// An exception that is not a `DB::Exception`, for example `std::length_error`.
constexpr int NOT_DB_EXCEPTION = -1;

enum class Step : uint8_t
{
    Aggregating,
    Window,
};

/// The count that the case sets. The stream ends right after this count.
enum class Count : uint8_t
{
    /// A complete correct stream, no count is changed.
    None,
    /// `AggregatingStep`
    Keys,
    GroupingSets,
    UsedKeys,
    SortColumns,
    /// `WindowStep`
    PartitionByColumns,
    Functions,
    ArgumentNames,
    Parameters,
};

struct Case
{
    std::string_view description;
    Step step;
    Count count;
    UInt64 value;
    int expected_error_code;
};

SharedHeader makeHeader()
{
    auto type = std::make_shared<DataTypeUInt64>();
    return std::make_shared<const Block>(Block({ColumnWithTypeAndName(type->createColumn(), type, "k")}));
}

/// What the real writer writes for an `AggregatingStep` with the key `k` and no aggregate.
String makeCompleteAggregatingStream()
{
    Aggregator::Params params(
        Names{"k"},
        AggregateDescriptions{},
        /*overflow_row=*/false,
        /*max_threads=*/1,
        /*max_block_size=*/65536,
        /*min_hit_rate_to_use_consecutive_keys_optimization=*/0.5f,
        /*serialize_string_with_zero_byte=*/true,
        /*enable_packed_string_keys=*/true,
        /*enable_fixed_and_packed_string_keys=*/true);

    AggregatingStep step(
        makeHeader(),
        std::move(params),
        GroupingSetsParamsList{},
        /*final=*/true,
        /*max_block_size=*/65536,
        /*aggregation_in_order_max_block_bytes=*/0,
        /*merge_threads=*/1,
        /*temporary_data_merge_threads=*/1,
        /*storage_has_evenly_distributed_read=*/false,
        /*group_by_use_nulls=*/false,
        /*sort_description_for_merging=*/SortDescription{},
        /*group_by_sort_description=*/SortDescription{},
        /*should_produce_results_in_order_of_bucket_number=*/false,
        /*memory_bound_merging_of_aggregation_results_enabled=*/false,
        /*explicit_sorting_required_for_aggregation_in_order=*/false);

    WriteBufferFromOwnString out;
    SerializedSetsRegistry registry;
    IQueryPlanStep::Serialization ctx{out, registry};
    ctx.version = DBMS_QUERY_PLAN_SERIALIZATION_VERSION;
    step.serialize(ctx);
    return out.str();
}

/// Writes a correct stream up to the count of the case, then stops.
String makeAggregatingStream(const Case & c)
{
    if (c.count == Count::None)
        return makeCompleteAggregatingStream();

    constexpr UInt8 has_grouping_sets = 8;
    constexpr UInt8 has_in_order = 32;

    WriteBufferFromOwnString out;
    switch (c.count)
    {
        case Count::Keys:
            writeIntBinary(UInt8(0), out);
            break;
        case Count::SortColumns:
            writeIntBinary(has_in_order, out);
            break;
        case Count::GroupingSets:
            writeIntBinary(has_grouping_sets, out);
            writeVarUInt(1, out);
            writeStringBinary("k", out);
            break;
        case Count::UsedKeys:
            writeIntBinary(has_grouping_sets, out);
            writeVarUInt(1, out);
            writeStringBinary("k", out);
            writeVarUInt(1, out);
            break;
        default:
            break;
    }
    writeVarUInt(c.value, out);
    return out.str();
}

/// Writes a correct stream up to the count of the case, then stops.
String makeWindowStream(const Case & c)
{
    WriteBufferFromOwnString out;
    auto finish = [&]
    {
        writeVarUInt(c.value, out);
        return out.str();
    };

    writeIntBinary(UInt8(0), out);
    writeStringBinary("w", out);

    if (c.count == Count::PartitionByColumns)
        return finish();
    /// PARTITION BY and ORDER BY: no columns.
    writeVarUInt(0, out);
    writeVarUInt(0, out);

    /// The default frame.
    writeIntBinary(UInt8(1), out);
    writeIntBinary(UInt8(0), out);
    writeIntBinary(UInt8(0), out);
    writeIntBinary(UInt8(0), out);
    writeFieldBinary(Field(), out);
    writeFieldBinary(Field(), out);

    if (c.count == Count::None)
    {
        /// No window function.
        writeVarUInt(0, out);
        return out.str();
    }
    if (c.count == Count::Functions)
        return finish();
    writeVarUInt(1, out);
    writeStringBinary("c", out);

    if (c.count == Count::ArgumentNames)
        return finish();
    writeVarUInt(0, out);
    writeStringBinary("count", out);

    return finish();
}

int deserialize(const Case & c)
{
    const String data = c.step == Step::Aggregating ? makeAggregatingStream(c) : makeWindowStream(c);

    ReadBufferFromString in(data);
    DeserializedSetsRegistry registry;
    auto header = makeHeader();
    SharedHeaders input_headers{header};
    QueryPlanSerializationSettings settings;
    IQueryPlanStep::Deserialization ctx{
        in, registry, {}, getContext().context, input_headers, header, settings, 0, DBMS_QUERY_PLAN_SERIALIZATION_VERSION, 0, false};

    try
    {
        if (c.step == Step::Aggregating)
            AggregatingStep::deserialize(ctx);
        else
            WindowStep::deserialize(ctx);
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

TEST(QueryPlanStepDeserialize, ChecksCounts)
{
    tryRegisterFunctions();
    tryRegisterAggregateFunctions();

    using enum Step;
    using enum Count;

    const int too_large = ErrorCodes::TOO_LARGE_ARRAY_SIZE;
    /// The count is accepted, and then the stream ends.
    const int eof_in_var_uint = ErrorCodes::ATTEMPT_TO_READ_AFTER_EOF;
    const int eof_in_value = ErrorCodes::CANNOT_READ_ALL_DATA;

    const std::vector<Case> cases = {
        /// positive: a complete correct stream
        {"aggregating: the stream of the real writer", Aggregating, None, 0, OK},
        {"window: no window function", Window, None, 0, OK},

        /// negative: one more than the limit
        {"aggregating: keys, limit + 1", Aggregating, Keys, LIMIT + 1, too_large},
        {"aggregating: grouping sets, limit + 1", Aggregating, GroupingSets, LIMIT + 1, too_large},
        {"aggregating: used keys, limit + 1", Aggregating, UsedKeys, LIMIT + 1, too_large},
        {"aggregating: sort columns, limit + 1", Aggregating, SortColumns, LIMIT + 1, too_large},
        {"window: partition by columns, limit + 1", Window, PartitionByColumns, LIMIT + 1, too_large},
        {"window: functions, limit + 1", Window, Functions, LIMIT + 1, too_large},
        {"window: argument names, limit + 1", Window, ArgumentNames, LIMIT + 1, too_large},
        {"window: parameters, limit + 1", Window, Parameters, LIMIT + 1, too_large},

        /// boundary: the limit itself is accepted, the error is the end of the stream
        {"aggregating: keys, limit", Aggregating, Keys, LIMIT, eof_in_var_uint},
        {"aggregating: grouping sets, limit", Aggregating, GroupingSets, LIMIT, eof_in_var_uint},
        {"aggregating: used keys, limit", Aggregating, UsedKeys, LIMIT, eof_in_var_uint},
        {"aggregating: sort columns, limit", Aggregating, SortColumns, LIMIT, eof_in_var_uint},
        {"window: partition by columns, limit", Window, PartitionByColumns, LIMIT, eof_in_var_uint},
        {"window: functions, limit", Window, Functions, LIMIT, eof_in_var_uint},
        {"window: argument names, limit", Window, ArgumentNames, LIMIT, eof_in_var_uint},
        {"window: parameters, limit", Window, Parameters, LIMIT, eof_in_value},

        /// corner: a count that no container can hold
        {"aggregating: keys, 2^62", Aggregating, Keys, 1ULL << 62, too_large},
        {"aggregating: grouping sets, 2^62", Aggregating, GroupingSets, 1ULL << 62, too_large},
        {"aggregating: used keys, 2^62", Aggregating, UsedKeys, 1ULL << 62, too_large},
        {"aggregating: sort columns, 2^62", Aggregating, SortColumns, 1ULL << 62, too_large},
        {"window: partition by columns, 2^62", Window, PartitionByColumns, 1ULL << 62, too_large},
        {"window: functions, 2^62", Window, Functions, 1ULL << 62, too_large},
        {"window: argument names, 2^62", Window, ArgumentNames, 1ULL << 62, too_large},
        {"window: parameters, 2^62", Window, Parameters, 1ULL << 62, too_large},
    };

    for (const auto & c : cases)
    {
        SCOPED_TRACE(c.description);
        EXPECT_EQ(deserialize(c), c.expected_error_code);
    }
}
