#include <gtest/gtest.h>

#include <Columns/ColumnsNumber.h>
#include <Core/ColumnsWithTypeAndName.h>
#include <Core/Range.h>
#include <DataTypes/DataTypesNumber.h>

#include <functional>
#include <string_view>
#include <utility>
#include <vector>

using namespace DB;

/// A `FieldRef` is either an explicit value or a reference to a cell of a block. A copy must keep the reference.

namespace
{

constexpr UInt64 VALUE = 7;

struct Case
{
    std::string_view description;
    /// Makes a new `FieldRef` from the source, which points to the cell (`row`, `column`) of the block.
    std::function<FieldRef(FieldRef &)> make;
    size_t row;
    size_t column;
    /// Does the new `FieldRef` point to the block.
    bool expected_points_to_block;
};

}

TEST(FieldRef, CopyKeepsReferenceToBlock)
{
    const std::vector<Case> cases = {
        /// positive
        {"copy of a const reference", [](FieldRef & source) { return FieldRef(std::as_const(source)); }, 0, 0, true},
        {"move", [](FieldRef & source) { return FieldRef(std::move(source)); }, 0, 0, true},
        {"copy of a non-const reference", [](FieldRef & source) { return FieldRef(source); }, 0, 0, true},
        /// negative
        {"from the value as a `Field`", [](FieldRef & source) { return FieldRef(static_cast<const Field &>(source)); }, 0, 0, false},
        {"from a number", [](FieldRef &) { return FieldRef(VALUE); }, 0, 0, false},
        /// boundary
        {"copy assignment of a non-const reference", [](FieldRef & source) { FieldRef res; res = source; return res; }, 0, 0, true},
        /// corner
        {"copy of a non-const reference, last row and column", [](FieldRef & source) { return FieldRef(source); }, 2, 1, true},
        {"copy of a copy", [](FieldRef & source) { FieldRef copy(source); return FieldRef(copy); }, 1, 1, true},
    };

    for (const auto & c : cases)
    {
        SCOPED_TRACE(c.description);

        ColumnsWithTypeAndName columns;
        for (const auto * name : {"a", "b"})
            columns.emplace_back(ColumnUInt64::create(3, VALUE), std::make_shared<DataTypeUInt64>(), name);

        FieldRef source(&columns, c.row, c.column);
        ASSERT_FALSE(source.isExplicit());

        const FieldRef res = c.make(source);

        EXPECT_EQ(res.safeGet<UInt64>(), VALUE);
        EXPECT_EQ(!res.isExplicit(), c.expected_points_to_block);
        if (!res.isExplicit())
        {
            EXPECT_EQ(res.columns, &columns);
            EXPECT_EQ(res.row_idx, c.row);
            EXPECT_EQ(res.column_idx, c.column);
        }
    }
}
