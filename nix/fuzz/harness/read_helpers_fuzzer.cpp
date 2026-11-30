/// libFuzzer harness for the text escaping and parsing helpers in
/// `src/IO/ReadHelpers.h` and `src/IO/WriteHelpers.h`, which every text
/// format (TSV, CSV, Values, JSON, the HTTP query parameters) runs over
/// untrusted bytes.
///
/// Byte 0 selects the operation; the rest is the input.
///
/// Besides ASan/UBSan, the harness checks two invariants and aborts when
/// one breaks:
///   - escaping round-trips: readXString(writeXString(s)) == s and consumes
///     everything that was written (escaped, quoted, double-quoted,
///     back-quoted, CSV);
///   - value parsing is a fixed point: once text parses to a value v,
///     parse(writeText(v)) == v (Int64, UInt64, Float64 bit-exact, UUID,
///     IPv4, IPv6).
/// Everything else (date/time, best-effort date/time, JSON strings) is
/// parse-only.

#include <Common/DateLUT.h>
#include <Common/Exception.h>
#include <Common/MemoryTracker.h>
#include <Common/CurrentThread.h>
#include <Common/ThreadStatus.h>
#include <Formats/FormatSettings.h>
#include <IO/ReadBufferFromMemory.h>
#include <IO/ReadHelpers.h>
#include <IO/WriteBufferFromString.h>
#include <IO/WriteHelpers.h>
#include <IO/parseDateTimeBestEffort.h>
#include <base/IPv4andIPv6.h>
#include <base/UUID.h>

#include <bit>
#include <cmath>
#include <cstdio>
#include <cstdlib>

using namespace DB;

namespace
{

[[noreturn]] void fail(const char * what, std::string_view input, std::string_view a, std::string_view b)
{
    fprintf(stderr, "read_helpers_fuzzer: %s invariant broken\n  input  (%zu bytes)\n  first  '%.*s'\n  second '%.*s'\n",
        what, input.size(), static_cast<int>(a.size()), a.data(), static_cast<int>(b.size()), b.data());
    abort();
}

template <typename Write, typename Read>
void roundTripString(const char * what, std::string_view input, Write && write, Read && read)
{
    WriteBufferFromOwnString out;
    write(input, out);
    out.finalize();
    const String & encoded = out.str();

    ReadBufferFromMemory in(encoded.data(), encoded.size());
    String decoded;
    read(decoded, in);
    if (decoded != input)
        fail(what, input, encoded, decoded);
    if (!in.eof())
        fail(what, input, encoded, "(not all input consumed)");
}

template <typename T, typename Equal>
void fixedPoint(const char * what, std::string_view input, Equal && equal)
{
    T first{};
    {
        ReadBufferFromMemory in(input.data(), input.size());
        readText(first, in);
    }
    WriteBufferFromOwnString out;
    writeText(first, out);
    out.finalize();
    const String & text = out.str();

    T second{};
    ReadBufferFromMemory in(text.data(), text.size());
    readText(second, in);
    if (!equal(first, second))
        fail(what, input, text, "(re-parsed value differs)");
}

}

extern "C" int LLVMFuzzerInitialize(int *, char ***);
extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size);

extern "C" int LLVMFuzzerInitialize(int *, char ***)
{
    MainThreadStatus::getInstance();
    return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    if (size < 1)
        return 0;

    total_memory_tracker.resetCounters();
    total_memory_tracker.setHardLimit(1ULL << 30);
    CurrentThread::get().memory_tracker.resetCounters();
    CurrentThread::get().memory_tracker.setHardLimit(1ULL << 30);

    const uint8_t op = data[0];
    std::string_view input(reinterpret_cast<const char *>(data + 1), size - 1);
    FormatSettings settings;

    try
    {
        switch (op % 16)
        {
            case 0:
                roundTripString("escaped", input,
                    [](std::string_view s, WriteBuffer & out) { writeEscapedString(s, out); },
                    [](String & s, ReadBuffer & in) { readEscapedString(s, in); });
                break;
            case 1:
                roundTripString("quoted", input,
                    [](std::string_view s, WriteBuffer & out) { writeQuotedString(s, out); },
                    [](String & s, ReadBuffer & in) { readQuotedString(s, in); });
                break;
            case 2:
                roundTripString("double-quoted", input,
                    [](std::string_view s, WriteBuffer & out) { writeDoubleQuotedString(s, out); },
                    [](String & s, ReadBuffer & in) { readDoubleQuotedString(s, in); });
                break;
            case 3:
                roundTripString("back-quoted", input,
                    [](std::string_view s, WriteBuffer & out) { writeBackQuotedString(s, out); },
                    [](String & s, ReadBuffer & in) { readBackQuotedString(s, in); });
                break;
            case 4:
                roundTripString("csv", input,
                    [](std::string_view s, WriteBuffer & out) { writeCSVString(s.data(), s.data() + s.size(), out); },
                    [&](String & s, ReadBuffer & in) { readCSVString(s, in, settings.csv); });
                break;
            case 5:
                fixedPoint<Int64>("Int64", input, [](Int64 a, Int64 b) { return a == b; });
                break;
            case 6:
                fixedPoint<UInt64>("UInt64", input, [](UInt64 a, UInt64 b) { return a == b; });
                break;
            case 7:
                fixedPoint<Float64>("Float64", input, [](Float64 a, Float64 b)
                    { return (std::isnan(a) && std::isnan(b)) || std::bit_cast<UInt64>(a) == std::bit_cast<UInt64>(b); });
                break;
            case 8:
                fixedPoint<UUID>("UUID", input, [](const UUID & a, const UUID & b) { return a == b; });
                break;
            case 9:
                fixedPoint<IPv4>("IPv4", input, [](IPv4 a, IPv4 b) { return a == b; });
                break;
            case 10:
                fixedPoint<IPv6>("IPv6", input, [](const IPv6 & a, const IPv6 & b) { return a == b; });
                break;
            case 11:
            {
                ReadBufferFromMemory in(input.data(), input.size());
                time_t t;
                readDateTimeText(t, in);
                break;
            }
            case 12:
            {
                ReadBufferFromMemory in(input.data(), input.size());
                time_t t;
                parseDateTimeBestEffort(t, in, DateLUT::instance(), DateLUT::instance("UTC"));
                break;
            }
            case 13:
            {
                ReadBufferFromMemory in(input.data(), input.size());
                String s;
                readJSONString(s, in, settings.json);
                break;
            }
            case 14:
            {
                ReadBufferFromMemory in(input.data(), input.size());
                String s;
                readCSVString(s, in, settings.csv);
                break;
            }
            default:
            {
                ReadBufferFromMemory in(input.data(), input.size());
                String s;
                readEscapedString(s, in);
                break;
            }
        }
    }
    catch (const Exception &)
    {
        /// Parse errors on malformed input are the expected outcome.
    }

    return 0;
}
