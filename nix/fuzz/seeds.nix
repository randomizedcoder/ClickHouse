# Seed corpora for harnesses that have none in tests/fuzz/, as printf(1)
# format strings. The SQL fuzzers are seeded from tests/queries (see
# default.nix); the first byte of each read_helpers seed is its operation.
{ lib }:

{
  read_helpers = [
    ''\x00a\tb\nc\\d\x00e''
    ''\x01it's a "test" \\ \xd0\xbf''
    ''\x02say "hi"''
    ''\x03col`name''
    ''\x04a,"b""c",d''
    ''\x05-9223372036854775808''
    ''\x0618446744073709551615''
    ''\x071.7976931348623157e308''
    ''\x070x1.fffffffffffffp+1023''
    ''\x07-0.0000000000000000000001''
    ''\x07nan''
    ''\x0861f0c404-5cb3-11e7-907b-a6006ad3dba0''
    ''\x09255.255.255.255''
    ''\x0a2001:db8::ff00:42:8329''
    ''\x0a::ffff:192.0.2.1''
    ''\x0b2024-02-29 23:59:59''
    ''\x0c2024-02-29T23:59:59.123456+05:30''
    ''\x0cSun, 06 Nov 1994 08:49:37 GMT''
    ''\x0c1700000000''
    ''\x0d"a\\u00e9\\ud83d\\ude00\\n"''
    ''\x0e"x""y",z''
  ];
}
