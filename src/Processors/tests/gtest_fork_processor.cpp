#include <gtest/gtest.h>

#include <Columns/ColumnsNumber.h>
#include <Common/assert_cast.h>
#include <DataTypes/DataTypesNumber.h>
#include <Processors/ForkProcessor.h>
#include <Processors/Port.h>

#include <fmt/format.h>
#include <fmt/ranges.h>

#include <string_view>
#include <vector>

using namespace DB;

/// `ForkProcessor` copies each chunk to every output that is not finished. The last such output gets the chunk itself
/// (moved), the others get a clone. Every output must get the full chunk, never a moved-from one.

namespace
{

constexpr UInt8 VALUE = 42;

SharedHeader makeHeader()
{
    return std::make_shared<Block>(
        Block{ColumnWithTypeAndName(ColumnUInt8::create(), std::make_shared<DataTypeUInt8>(), "x")});
}

Chunk makeChunk(size_t rows)
{
    Columns columns;
    columns.emplace_back(ColumnUInt8::create(rows, VALUE));
    return Chunk(std::move(columns), rows);
}

/// Owns the ports the tested processor is connected to; the test drives the ports directly.
class PortOwner final : public IProcessor
{
public:
    PortOwner(SharedHeader header, size_t num_inputs, size_t num_outputs)
        : IProcessor(InputPorts(num_inputs, header), OutputPorts(num_outputs, header))
    {
    }

    String getName() const override { return "PortOwner"; }
    Status prepare() override { return Status::Finished; }
};

struct Case
{
    std::string_view description;
    size_t num_outputs;
    /// Outputs whose reader is closed before the chunk arrives.
    std::vector<size_t> closed_outputs;
    size_t rows;
    /// The input is finished instead of getting a chunk.
    bool input_finished;
    IProcessor::Status expected_status;
    /// For each output: does it get the chunk.
    std::vector<bool> expected_received;
};

void runCase(const Case & c)
{
    SCOPED_TRACE(fmt::format("{}: {} outputs, closed [{}], {} rows", c.description, c.num_outputs, fmt::join(c.closed_outputs, ", "), c.rows));
    ASSERT_EQ(c.expected_received.size(), c.num_outputs);

    SharedHeader header = makeHeader();
    PortOwner upstream{header, 0, 1};
    PortOwner downstream{header, c.num_outputs, 0};
    ForkProcessor fork{*header, c.num_outputs};

    OutputPort & source = upstream.getOutputs().front();
    connect(source, fork.getInputPort());
    auto sink = downstream.getInputs().begin();
    for (auto & output : fork.getOutputs())
        connect(output, *sink++);

    std::vector<InputPort *> sinks;
    for (auto & port : downstream.getInputs())
        sinks.push_back(&port);

    std::vector<bool> closed(c.num_outputs, false);
    for (size_t i : c.closed_outputs)
        closed.at(i) = true;
    for (size_t i = 0; i < c.num_outputs; ++i)
    {
        if (closed[i])
            sinks[i]->close();
        else
            sinks[i]->setNeeded();
    }

    if (c.input_finished)
        source.finish();

    auto status = fork.prepare();
    if (status == IProcessor::Status::NeedData)
    {
        source.push(makeChunk(c.rows));
        status = fork.prepare();
    }
    EXPECT_EQ(status, c.expected_status);

    for (size_t i = 0; i < c.num_outputs; ++i)
    {
        SCOPED_TRACE(fmt::format("output {}", i));
        const bool received = !closed[i] && sinks[i]->hasData();
        EXPECT_EQ(received, c.expected_received[i]);
        if (!received)
            continue;

        Chunk chunk = sinks[i]->pull();
        ASSERT_EQ(chunk.getNumRows(), c.rows);
        ASSERT_EQ(chunk.getNumColumns(), 1);
        const auto & column = assert_cast<const ColumnUInt8 &>(*chunk.getColumns().front());
        for (size_t row = 0; row < c.rows; ++row)
            EXPECT_EQ(column.getElement(row), VALUE);
    }
}

using Status = IProcessor::Status;

}

TEST(ForkProcessor, CopiesChunkToEveryOutputThatIsNotFinished)
{
    const std::vector<Case> cases = {
        /// positive
        {"one output", 1, {}, 3, false, Status::NeedData, {true}},
        {"three outputs, all open", 3, {}, 3, false, Status::NeedData, {true, true, true}},
        {"first output closed", 3, {0}, 3, false, Status::NeedData, {false, true, true}},
        /// negative
        {"all outputs closed", 3, {0, 1, 2}, 3, false, Status::Finished, {false, false, false}},
        {"input finished, no chunk", 3, {}, 3, true, Status::Finished, {false, false, false}},
        /// boundary
        {"last output closed, the chunk is moved to the middle one", 3, {2}, 3, false, Status::NeedData, {true, true, false}},
        {"only the first output open", 3, {1, 2}, 3, false, Status::NeedData, {true, false, false}},
        {"only the middle output open", 3, {0, 2}, 3, false, Status::NeedData, {false, true, false}},
        {"only the last output open", 3, {0, 1}, 3, false, Status::NeedData, {false, false, true}},
        /// corner
        {"empty chunk", 3, {}, 0, false, Status::NeedData, {true, true, true}},
        {"many outputs, every other closed", 6, {1, 3, 5}, 3, false, Status::NeedData, {true, false, true, false, true, false}},
        {"many outputs, the tail closed", 6, {3, 4, 5}, 1000, false, Status::NeedData, {true, true, true, false, false, false}},
    };

    for (const auto & c : cases)
        runCase(c);
}
