#include <gtest/gtest.h>

#include <Common/CurrentMetrics.h>
#include <Common/ThreadPool.h>
#include <Common/setThreadName.h>
#include <Common/threadPoolCallbackRunner.h>

#include <functional>
#include <future>
#include <memory>
#include <string_view>
#include <vector>

namespace CurrentMetrics
{
    extern const Metric LocalThread;
    extern const Metric LocalThreadActive;
    extern const Metric LocalThreadScheduled;
}

using namespace DB;

/// `scheduleFromThreadPoolUnsafe` takes the task by forwarding reference.
/// The pool keeps its own task: a copy of an lvalue, or the moved rvalue.

namespace
{

struct Counters
{
    size_t copies = 0;
    size_t moves = 0;
};

/// A task that counts how many times it is copied and moved.
struct CountingTask
{
    explicit CountingTask(std::shared_ptr<Counters> counters_) : counters(std::move(counters_)) {}

    CountingTask(const CountingTask & other) : counters(other.counters), moved_from(other.moved_from) { ++counters->copies; }

    CountingTask(CountingTask && other) noexcept : counters(other.counters), moved_from(other.moved_from)
    {
        ++counters->moves;
        other.moved_from = true;
    }

    CountingTask & operator=(const CountingTask &) = delete;
    CountingTask & operator=(CountingTask &&) = delete;

    int operator()() const { return 42; }

    std::shared_ptr<Counters> counters;
    bool moved_from = false;
};

enum class PassAs : uint8_t
{
    Lvalue,
    ConstLvalue,
    Rvalue,
};

struct Expected
{
    int result;
    size_t copies;
    /// Is the task of the caller moved-from after the call.
    bool caller_task_moved_from;
};

struct Case
{
    std::string_view description;
    PassAs pass_as;
    Expected expected;
};

void runCase(const Case & c, ThreadPool & pool)
{
    SCOPED_TRACE(c.description);

    auto counters = std::make_shared<Counters>();
    CountingTask task(counters);
    const CountingTask & const_task = task;

    std::future<int> future;
    switch (c.pass_as)
    {
        case PassAs::Lvalue:
            future = scheduleFromThreadPoolUnsafe<int>(task, pool, ThreadName::UNKNOWN);
            break;
        case PassAs::ConstLvalue:
            future = scheduleFromThreadPoolUnsafe<int>(const_task, pool, ThreadName::UNKNOWN);
            break;
        case PassAs::Rvalue:
            future = scheduleFromThreadPoolUnsafe<int>(std::move(task), pool, ThreadName::UNKNOWN);
            break;
    }

    EXPECT_EQ(future.get(), c.expected.result);
    pool.wait();

    EXPECT_EQ(counters->copies, c.expected.copies);
    EXPECT_EQ(task.moved_from, c.expected.caller_task_moved_from); /// NOLINT(bugprone-use-after-move,clang-analyzer-cplusplus.Move)
}

}

TEST(ScheduleFromThreadPoolUnsafe, TaskIsCopiedOrMovedByValueCategory)
{
    ThreadPool pool(
        CurrentMetrics::LocalThread, CurrentMetrics::LocalThreadActive, CurrentMetrics::LocalThreadScheduled, /* max_threads */ 1);

    const std::vector<Case> cases = {
        /// positive
        {"rvalue: the task is moved, not copied", PassAs::Rvalue, {42, 0, true}},
        /// negative
        {"lvalue: the task is copied once, the caller keeps it", PassAs::Lvalue, {42, 1, false}},
        /// corner
        {"const lvalue: the task is copied once", PassAs::ConstLvalue, {42, 1, false}},
    };

    for (const auto & c : cases)
        runCase(c, pool);
}
