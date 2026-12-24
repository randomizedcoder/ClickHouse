# ClickHouse Security Review — Findings Register {#findings-register}

| | |
|---|---|
| Started | 2026-12-23 |
| Base | `39d4616658a5df991b0a4947d46ae5f54bfb1f47` (branch `security-analysis`) |
| Implementation record | `SECURITY_REVIEW_IMPLEMENTATION.md` |

Per the plan ([6.2 Findings register](SECURITY_REVIEW_PLAN.md#findings-register)) this register carries titles, locations, and status only. PoCs, payloads, and exploitation details are never committed to this public fork; they are kept in local `tmp/` and shared only through the disclosure channel (`SECURITY.md`).

Severity: Critical / High / Medium / Low / Informational. Confidence: `verified` (confirmed by reading the cited code at the recorded lines; any code-confirmed claim carries its location) / `suspected` (needs confirmation; details in local `tmp/`).

| ID | WS / task | Title | Location (base commit) | Severity | CWE | Confidence | Status |
|---|---|---|---|---|---|---|---|
| F-001 | WS-02 / `T02.5`, plan P-1 | SSH protocol server missing from the plan's attack-surface map; default port 9022, disabled by default, libssh-based, pre-auth network listener when enabled | `src/Server/SSH/` (`SSHPtyHandler.cpp`, `SSHPtyHandlerFactory.h:76–105`), `programs/server/config.xml:263` | Informational (documentation/plan gap) | — | verified | Plan corrected (P-1); review tasks `T02.9`/`T02.10` added |
| F-002 | WS-02 / `T02.3` | Chunked-HTTP declared chunk size (cap 100 GiB) is used to `resize` the scratch buffer before data arrives; allocation is memory-tracker-capped but holds up to the active limit per connection during the receive timeout | `src/IO/HTTPChunkedReadBuffer.cpp` (`nextImpl`, `readChunkHeader`), cap at `src/Server/HTTP/HTTPServerRequest.cpp:28` | Low | CWE-770 (unbounded allocation, here bounded by tracker) | verified | new |
| F-003 | WS-02 / `T02.10` | SSH `SetEnv` client-option passing forwards attacker-chosen options to the embedded `clickhouse-client`; the `pager` option executes an arbitrary server-side command. Gated by `ssh_server.enable_client_options_passing` (default off, warned as unsafe in the log) | `src/Server/SSH/SSHPtyHandler.cpp` (`envRequest`), `SSHPtyHandlerFactory.h:78–81`, `src/Server/ClientEmbedded/ClientEmbedded.cpp:200–228`, `src/Client/ClientBase.cpp:1279–1283` | Low (config-gated RCE by design, default off, warned) | CWE-78 | verified | new |
| F-004 | WS-02 / `T02.5` | Web terminal is enabled by default (`enable_webterminal = true`): an embedded `clickhouse-client` PTY over WebSocket on the main HTTP port. Auth-gated, origin-checked, no CLI-flag path (empty `envs` map); posture note for deployments exposing 8123 with weak/default users | `src/Server/WebTerminalRequestHandler.cpp` (auth ~lines 530–760; empty `envs` at ~752), `src/Core/ServerSettings.cpp:1965` | Informational | — | verified | new |
| F-005 | WS-01 / `T01.2` | Native-protocol query text wire cap is 1 GiB per `Query` packet (`DEFAULT_MAX_STRING_SIZE`), far above `max_query_size`; a user can wedge up to their own memory limit per connection. Allocation is `StringWithMemoryTracking` and thus refused by user limits | `src/Server/TCPHandler.cpp:2855` (`readStringBinary(state->query, *in)`), `src/IO/ReadHelpers.h:40`, `src/Server/QueryState.h:108` | Low | CWE-770 | verified | new |
| F-006 | WS-01 / `T01.2` | Interserver-mode native connections read the entire `Query` packet (query text up to 1 GiB, parameters, roles) before the HMAC verification, since the hash covers the payload; pre-auth memory consumption on clusters with a configured secret | `src/Server/TCPHandler.cpp:2743–2960` (hash check at ~2903–2916, reads precede it) | Low | CWE-770 | verified | new |
