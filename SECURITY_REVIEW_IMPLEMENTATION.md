# ClickHouse Security Review — Implementation Record {#implementation-record}

| | |
|---|---|
| Status | In progress |
| Started | 2026-12-23 |
| Base | `39d4616658a5df991b0a4947d46ae5f54bfb1f47` (branch `security-analysis`) |
| Plan | `SECURITY_REVIEW_PLAN.md` (source of truth for task IDs, priorities, methods) |
| Register | `SECURITY_REVIEW_FINDINGS.md` |

This document records the execution of the plan: per-task status, evidence inspected, observations, and references to findings by ID (`F-NNN`). Per the plan's disclosure rules it contains no PoCs, payloads, or exploit details; those live only in local `tmp/` artifacts.

Every entry below records work actually performed. "Verified" means the claim was confirmed by reading the cited code (or running the cited command) at the recorded location; anything not yet verified is marked explicitly and tracked as open.

Status legend: `todo` / `in progress` / `done` / `blocked` / `partial` (with follow-up noted).

---

## Session log {#session-log}

| # | Date | Scope |
|---|---|---|
| 1 | 2026-12-23 | Phase 0; WS-02 `T02.1`, `T02.3` (partial), `T02.5` (+ web-terminal/SSH interface discovery); plan correction P-1 |
| 2 | 2026-12-23 | WS-01 `T01.1`, `T01.2`, `T01.3`, `T01.6` (partial) |
| 3 | 2026-12-23 | WS-01 `T01.4` done; WS-07 `T07.1` spot-checks (`String`, `Array` decoders) |
| 4 | 2026-12-23 | WS-03 `T03.1`–`T03.3`, `T03.5`, `T03.6` done; `T03.4` partial |
| 5 | 2026-12-23 | WS-02 `T02.2`, `T02.4`, `T02.6`, `T02.8`, `T02.9` done; `T02.7` partial |
| 6 | 2026-12-23 | WS-07 `T07.6` done (JSON family); `T07.9` partial (fuzzer matrix) |
| 7 | 2026-12-23 | WS-07 `T07.2` partial (aggregate state spot-checks), `T07.3` done (codec dispatch) |
| 8 | 2026-12-23 | WS-07 `T07.4` done (Cap'n Proto / Protobuf schemas) |
| 9 | 2026-12-23 | WS-07 `T07.7` partial (`Values`, CSV state machines) |
| 10 | 2026-12-23 | WS-07 `T07.5` done (BSON / Avro / ORC / ArrowIPC), F-008 |
| 11 | 2026-12-23 | WS-07 `T07.10` done (format-level `max_` settings audit) |
| 12 | 2026-12-23 | WS-07 `T07.8` done (Excel/GeoJSON/DWARF/Form/Freeform), 2 hardening nits |
| 13 | 2026-12-23 | WS-07 `T07.7` completed (TSV escapes, TSKV/Quoted bracket fields) |
| 14 | 2026-12-23 | WS-01 `T01.5` done (exception, cancel, error paths) |
| 15 | 2026-12-23 | WS-01 `T01.7` done (TLS, `tcp_port_secure`, protocol stacks) |
| 16 | 2026-12-23 | WS-01 `T01.6` completed (`ClientInfo::read` audit); WS-01 fully done |
| 17 | 2026-12-24 | WS-02 `T02.3` completed (`LimitReadBuffer` truncation semantics, multipart limits); F-009 |
| 18 | 2026-12-24 | Session-17 record reconstructed after a provider output-truncation failure ended that session; WS-02 `T02.5` completed (SQL-defined and config-defined handlers), `T02.7` completed (error-path message sweep) — WS-02 fully done; WS-07 `T07.1` (remaining `Native` serializations), `T07.2` (hot-spot spot-checks), `T07.9` (nightly-run confirmation) — WS-07 fully done |
| 19 | 2026-12-24 | WS-04 complete (7/7): `T04.1` local password schemes; `T04.2` LDAP; `T04.3` Kerberos; `T04.4` HTTP authenticator; `T04.5` HTTP auth + JWT (Cloud-only); `T04.6` interserver/URL credentials; `T04.7` unauthenticated cost and enumeration. WS-05 started: `T05.1` `AccessRights` matcher semantics; `T05.2` `ContextAccess` per-statement enforcement (readonly matrix, implicit system grants, statement sweep); `T05.3` definer semantics for views/UDFs; `T05.4` named collections and engine-credential reuse; `T05.5` row policies; `T05.6` quotas and settings profiles; `T05.7` access-entity persistence and `DiskAccessStorage`; `T05.8` settings that bypass authorization (query/table `SETTINGS`, `additional_table_filters`, query result cache) — WS-05 fully done |

---

## Status dashboard {#status-dashboard}

| WS | Workstream | Priority | Tasks | Done | State |
|---|---|---|---|---|---|
| 01 | Native TCP protocol server | P0 | 7 | 7 | all done |
| 02 | HTTP interface | P0 | 10 | 10 | done |
| 03 | Wire-compatible and additional servers | P0 | 6 | 5 | `T03.4` partial (fuzzing deferred) |
| 04 | Authentication and session management | P1 | 7 | 7 | done |
| 05 | Authorization and multi-tenancy | P1 | 8 | 8 | `T05.1`–`T05.8` done |
| 06 | SQL parsing, analysis, execution | P1 | 6 | 0 | todo |
| 07 | Input formats, codecs, aggregate states | P0 | 10 | 10 | done |
| 08 | Filesystem, object storage, table engines | P1 | 8 | 0 | todo |
| 09 | External systems and SSRF surfaces | P1 | 8 | 0 | todo |
| 10 | Server-side code execution features | P1 | 8 | 0 | todo |
| 11 | Cluster internals, replication, distributed queries | P1 | 7 | 0 | todo |
| 12 | Keeper security | P1 | 8 | 0 | todo |
| 13 | Secrets, keys, encryption at rest and in flight | P1 | 8 | 0 | todo |
| 14 | Backups, restore, and data movement | P2 | 5 | 0 | todo |
| 15 | Resource exhaustion and availability | P1 | 8 | 0 | todo |
| 16 | Client tools and local surface | P2 | 8 | 0 | todo |
| 17 | Supply chain, build, packaging | P2 | 7 | 0 | todo |
| 18 | Observability and information disclosure | P2 | 6 | 0 | todo |

126 tasks planned; 40 done, 7 partial, 79 todo (after session 19).

### Plan corrections {#plan-corrections}

- **P-1 (session 1).** The plan's entry-point map ([3.2](SECURITY_REVIEW_PLAN.md#trust-boundaries)) omits the **SSH protocol server**: `src/Server/SSH/` (`SSHPtyHandler`, `SSHBind`), default port 9022 (`tcp_ssh_port`), disabled by default in `programs/server/config.xml` (line ~263, commented out), requires configured host keys. When enabled it is a fully unauthenticated pre-auth network listener (libssh). Auth methods (verified in `SSHPtyHandler.cpp`): public key mapped to a ClickHouse user with `SSH_KEY` authentication, password, and `none` (succeeds only if an empty password authenticates the user). Post-auth it spawns an embedded `clickhouse-client` (PTY or exec). Added review tasks: `T02.9` (SSH server framing/handshake), `T02.10` (SSH `SetEnv`/client-option passing, see `F-003`). Also related: the web terminal (`/webterminal`, `WebTerminalRequestHandler`) serves the same embedded client over WebSocket — see `T02.5` record.

---

## Phase 0 — Setup {#phase-0}

- [x] `build/` present (regular build, `ENABLE_FUZZING=OFF`), `build/programs/clickhouse` binary exists from prior work. Used for behavioral spot checks.
- [ ] `build_asan` sanitizer build: deferred. A full ASan build from scratch is a multi-hour job; scheduled to start alongside Phase 2 (see `T07.9`). Manual source review proceeds first, per plan [5.3](SECURITY_REVIEW_PLAN.md#sanitizers).
- [ ] Fuzzer builds with `ENABLE_FUZZING=ON` / `FUZZERS_SINGLE_BINARY`: deferred with `build_asan`.
- [x] `tmp/` scratch directory present (gitignored).
- [x] Implementation record and findings register created.

---

## WS-01 — Native TCP protocol server {#ws-01-record}

| Task | Status | Evidence | Findings |
|---|---|---|---|
| `T01.1` handshake and pre-auth states | done | session 2 | — (hardened) |
| `T01.2` post-auth query and data packet handling | done | session 2 | F-005, F-006 |
| `T01.3` compression negotiation and codec calls | done | session 2 | — (hardened) |
| `T01.4` `Native` block/column decoders reachable from `Data` packets | done | session 3 | — (hardened) |
| `T01.5` exception, cancel, and error paths | done | session 14 | — (hardened, attack-aware comments) |
| `T01.6` protocol revision and client-info fields | done | session 2 + 16 | — |
| `T01.7` TLS and `tcp_port_secure` configuration paths | done | session 15 | — |

### `T01.1` — Handshake and pre-auth states (done, session 2)

Read: `src/Server/TCPHandler.cpp` (`runImpl` lines 361–540, `receiveHello` lines 2310–2530), `src/Core/NativeProtocolHandshake.cpp` (full) and `.h`, `src/IO/ReadHelpers.h` (`readStringBinary`), `src/Compression/CompressedReadBufferBase.cpp` (size checks), `src/Compression/CompressionInfo.h`.

Verified facts:

1. **Authentication completes inside `receiveHello`, before any `Query` packet is read.** Methods (verified in order, lines 2441–2521): SSL client-certificate auth (falls back to password on `AUTHENTICATION_FAILED`), SSH-key challenge auth (32-byte `RAND_bytes` challenge, signature capped by `MAX_HELLO_STRING_SIZE`), then user/password. An empty user name maps to `default_session_user` (which can be set empty to reject anonymous connections; failure recorded in `system.session_log`).
2. **Handshake strings are capped.** `NativeProtocolHandshake::readClientHello` reads client name, database, user and password with `readStringBinary(..., MAX_STRING_SIZE)` where `MAX_STRING_SIZE = 64 * 1024` (`NativeProtocolHandshake.h:23`); `readStringBinary` throws `TOO_LARGE_STRING_SIZE` **before** allocating. The interserver salt is capped by `MAX_INTERSERVER_SALT_SIZE`, the quota key by `MAX_STRING_SIZE`.
3. **Slow-loris protection**: `handshake_timeout_milliseconds` server setting enforced as a total deadline (`in->setHandshakeTimeout`, `runImpl` line ~392); cleared after the addendum.
4. **Early memory check**: after `receiveHello` the server runs `CurrentMemoryTracker::check()` against the server-global memory limit (with an opt-out list `users_to_ignore_early_memory_limit_check`).
5. **Interserver marker mode on the native protocol**: a client using the `EncodedUserInfo::USER_INTERSERVER_MARKER` user with empty password enters interserver mode — rejected unless the named cluster is configured **with a secret** (verified lines 2382–2400); unauthenticated interserver peers that fail get no exception echoed (connection closed silently — deliberate anti-enumeration, lines 501–506). `Data`/`Scalar` packets received before interserver authentication are deliberately **not deserialized** (comment at lines 1367–1373).
6. **Compression negotiation** (in `processQuery`): the compression byte must be 0 or 1, else `INCORRECT_DATA` (verified lines 2847–2852).

No finding for `T01.1` — this surface is well hardened.

### `T01.2` — Post-auth query and data packet handling (done, session 2)

Read: `runImpl` main loop (lines 531–620), `receivePacketsExpectQuery` (lines 1350–1394), `processQuery` (lines 2743–2960), `receivePacketsExpectData` (lines 1398–1470).

Verified facts:

1. **Query text cap is 1 GiB.** `readStringBinary(state->query, *in)` (line ~2855) uses the default cap `DEFAULT_MAX_STRING_SIZE = 1_GiB` (`ReadHelpers.h:40`), not `MAX_STRING_SIZE`. `QueryState::query` is a `StringWithMemoryTracking` (`QueryState.h:108`), so the allocation **is** subject to per-user memory limits (`MEMORY_LIMIT_EXCEEDED` refusal) — not the unrefused `std::string` path. Recorded as **F-005** (Low): the wire allows a 1 GiB query packet per query, so a single user can wedge up to their own `max_memory_usage` per connection; `max_query_size` applies at parse time, not read time. (Correction from the session draft: an earlier draft of this note claimed `std::string` semantics — wrong, the field is memory-tracked and refused.)
2. **Interserver mode reads the `Query` packet before authentication.** In interserver mode the HMAC covers the query text (`calculateInterserverQueryHash` over `state->query`, salt, nonce, secret — verified lines 2885–2958), so the full packet — 32-byte hash, stage, compression, query text (1 GiB cap), `readQueryParameters`, extra-roles vector (bounded by `MAX_EXTRA_ROLES`/`MAX_EXTRA_ROLE_NAME_SIZE`) — is read **before** the hash check. An unauthenticated peer that knows a cluster name (on a cluster with a secret configured) can therefore cause these allocations per connection, with the hash failing only afterwards. The design is inherent (the hash must cover the payload) and the developers explicitly chose not to deserialize `Data` packets pre-auth, but query-text reading is pre-auth. Recorded as **F-006** (Low): pre-auth memory consumption on interserver-mode connections, bounded by the 1 GiB wire cap, the string caps, and connection limits; see also `T15.1`.
3. Interserver roles are deserialized from a bounded vector read (`MAX_EXTRA_ROLES`, `MAX_EXTRA_ROLE_NAME_SIZE`) — capped. `TablesStatusRequest` is post-auth on ordinary connections. The `QueryPlan` packet handler (`receiveQueryPlan`, line 3104) is deferred to `T01.4` follow-up.
4. `client_info` from the wire is not trusted for interface classification: a claimed `TCP_INTERSERVER` interface is rewritten to `TCP` unless the connection is secret-authenticated interserver (verified lines 2966–2970).

### `T01.3` — Compression and codec calls (done, session 2)

Read: `src/Compression/CompressedReadBufferBase.cpp` (lines 30–120, `readCompressedData`, `decompressTo`), `src/Compression/CompressionInfo.h`.

Verified facts:

1. **Both wire sizes are hard-capped**: `size_compressed_without_checksum > DBMS_MAX_COMPRESSED_SIZE` (512 MiB) and `size_decompressed > DBMS_MAX_DECOMPRESSED_SIZE` (256 MiB) both throw `TOO_LARGE_SIZE_COMPRESSED` (verified lines 233–240).
2. **No allocate-from-declared-size**: the comment and code (`readCompressedBlockIntoBuffer`, lines 55–73) explicitly grow the buffer *as the bytes arrive* (pre-allocation limited to `2 * DBMS_DEFAULT_BUFFER_SIZE`, then doubling as data lands) — the declared size is never used to reserve the full buffer up front. This is a deliberate hardening against exactly the decompression-bomb class this review came looking for; **no finding**.
3. Checksum validation (CityHash128) is applied before decompression output is used; single-bit-mismatch telemetry exists for corruption detection.

### `T01.6` — Protocol revision and client-info fields (done, session 2 + 16)

- Revision-gated reads verified in `NativeProtocolHandshake.cpp` (`readClientAddendumQuotaKey`, `readClientAddendumAfterQuotaKey`): quota key, chunked-protocol strings (64 KiB caps), parallel-replicas version, query-plan capabilities — all read conditionally on the client-claimed revision, all capped. No bypass found: older revisions skip fields rather than misparse. The chunked-protocol negotiation in `runImpl` (lines 444–473) validates both directions against server config.

`ClientInfo::read` audit (session 16). Read: `src/Interpreters/ClientInfo.cpp` (`read` 376–518, `write` 225–370, address parsing 50–60), `src/IO/ReadHelpers.cpp` (`readStringBinaryGrowing` 2184–2200), `src/Server/TCPHandler.cpp` (query-kind validation 2770–2781, `initial_address`/interface rewrite 2955–2958), `src/Interpreters/Session.cpp` (session-stamped interface 333, initiator-roles check 853), `src/Access/ContextAccess.cpp:1020`, `src/Formats/FormatFactory.cpp:538`, `src/Interpreters/InterpreterInsertQuery.cpp:206,1140`, `src/Interpreters/InterpreterSetQuery.cpp:99`, `src/Interpreters/executeQuery.cpp:4283,5372`, `src/Storages/StorageFile.cpp:3696`, `src/Storages/System/StorageSystemUserQueryLog.cpp:297`.

Verified facts:

1. **Every string field uses `readStringBinaryGrowing`** (default cap 1 GiB, `ReadHelpers.cpp:2184`): the cap is checked **before** any allocation and the string grows only as bytes arrive (`append` bounded by `buf.available()`, EOF-checked). Roles are a `readVectorBinary` with hard caps `MAX_CLIENT_INFO_ROLES = 65536` / `MAX_CLIENT_INFO_ROLE_NAME_SIZE = 64 KiB` (`ClientInfo.cpp:373–374`).
2. **`initial_address` never reaches a DNS resolver** — an explicit comment explains the resolver trap (`getaddrinfo` trapped to SIGILL): a `SECONDARY_QUERY` must be a numeric IP literal with a numeric port, otherwise `INCORRECT_DATA`; for an `INITIAL_QUERY` the wire value is **discarded** (`Session::makeQueryContextImpl` overwrites it with the real peer address), so lenient parsing is only tolerated there.
3. **`query_kind` is validated to exactly `INITIAL_QUERY`/`SECONDARY_QUERY`** in the `Query` packet handler (`TCPHandler.cpp:2770–2781`) with an explicit comment about what unchecked values would bypass (the `INITIAL_QUERY` check in settings-constraint enforcement falling into the lenient clamp path; `NO_QUERY` also leaves the remaining fields uninitialized).
4. **The `interface` byte is claimed-not-trusted with all consumers checked.** Only a `TCP_INTERSERVER` claim is rewritten (to `TCP`, unless the connection itself is secret-authenticated interserver, `TCPHandler.cpp:2955–2958`). All ten consumers of the query-context `client_info.interface` were inspected: readonly-mode error wording (`ContextAccess.cpp:1020`, `StorageFile.cpp:3696`), HTTP-GET-on-readonly, `INTO OUTFILE` format inference, framed-exception handling, response-header application, JSON/XML valid-output-on-exception, insert `RETURNING` support gate, user-query-log `LOCAL` identity (gated on `ApplicationType::LOCAL`, a server property, not the wire field) — none is a privilege boundary; the value can only change cosmetic output behavior or *add* restrictions for the connecting client itself. The session-level interface (role application `Session.cpp:853`, interserver authentication) is stamped from the actual listener in the `Session` constructor, never from the packet.
5. **The `jwt` field is a capped, uncraimed passthrough**: read with `readStringBinaryGrowing` and forwarded, but no server code path consumes it for authentication (reserved for in-development interserver JWT authentication).
6. `with_trailing_fields = false` (the `ClientInfo` embedded in persisted async `Distributed` insert headers) skips exactly the fields added in later revisions, keeping the legacy layout for mixed-version queues (documented in both `write` and `read`).

No finding — the previously open `ClientInfo` trust question is resolved: the wire fields are either validated (`query_kind`, `initial_address` for secondary queries), structurally self-inflicted (string growth), or cosmetic (the `interface` byte's consumers).

### `T01.5` — Exception, cancel, and error paths (done, session 14)

Read: `src/Server/TCPHandler.cpp` — `runImpl` (361–1322), `throwUnexpectedPacket` (224–231), `cancelExecutorOnException` (285–298), `receivePacketsExpectCancel` (934–990), `processCancel` (3370–3385), `killQueryIfStoppedByClient` (3386–3402), the per-query exception handler (1142–1318), the `fatal_error_callback` weak-capture (630–657).

Verified facts:

1. **Unexpected packets are rejected without reading the payload** (`throwUnexpectedPacket`, 224–231) — explicitly reasoned in a comment: deserializing a `Data` packet's contents (types, serializations, aggregate states) would expose a large code surface to an unauthenticated interserver peer; the connection is not reused for that error code.
2. **Interserver exception discipline** (`receiveHello` handler 496–521, query-loop handler 1156–1195): an exception while `is_interserver_mode && !is_interserver_authenticated` closes the connection *without* serializing error details (which would disclose whether the cluster exists); handshake-time `AUTHENTICATION_FAILED` throws without detail, recorded only in `session_log`. `throwUnexpectedPacket` keeps a mid-packet input from being skipped as if it were a packet boundary.
3. **Half-read packet safety** (1196–1204): an exception before `query_context` exists means the input buffer is in an unknown state — the exception is sent and the connection closed; trailing `Data` packets are skipped only from a packet boundary and never after `UNEXPECTED_PACKET_FROM_CLIENT` (1286–1299).
4. **Client cancel paths**: `processCancel` either switches to partial-result mode (`stop_read_return_partial_result`, guarded by `TurnOffBoolSettingTemporary` for the initiator-side setting flip) or throws `QUERY_WAS_CANCELLED_BY_CLIENT`, which suppresses the client-facing exception in favor of `EndOfStream` (1262–1266) and calls `io.onException(false)` (1154–1157). `cancelExecutorOnException` (285–298) preserves the original exception over `QUERY_WAS_CANCELLED` (the cancel executor's own exception is logged, not propagated).
5. **Race handling**: `receivePacketsExpectCancel`'s catch marks the query stopped so pipeline workers waiting on `callback_mutex` observe the cancellation via `checkIfQueryCanceled` instead of reading a canceled `ReadBuffer` (documented race fix); the `fatal_error_callback` captures `protocol version`, `out`, `query_state`, and the mutex as value/`weak_ptr` so a callback after `TCPHandler` destruction is a no-op (comment documents the invariant). Output state is always under `callback_mutex` (logs/exception/end-of-stream/cancelOut paths at 1214–1295).
6. **Output-failure containment**: failures to send logs or the exception call `cancelOut` (auto-cancels the output) and close; `MEMORY_LIMIT_EXCEEDED` during log send is tolerated so the original exception still reaches the client.

No finding — these paths show deliberate, comment-documented threat reasoning (payload non-deserialization for unauthenticated peers, non-reuse of half-packet connections, weak-capture lifetime discipline).

### `T01.4` — `Native` block/column decoders (done, session 3)

Read: `src/Formats/NativeReader.cpp` (full), `src/DataTypes/DataTypeFactory.cpp` (`getImpl`), `src/DataTypes/Serializations/SerializationString.cpp` (`deserializeBinaryImpl`, `deserializeBinaryFiltered`, bulk paths), `src/DataTypes/Serializations/SerializationArray.cpp`, `src/Core/Defines.h` (caps), `src/DataTypes/DataTypeFactory.h`.

Verified facts:

1. **Block dimensions are capped before any allocation**: `columns > DEFAULT_NATIVE_BINARY_MAX_NUM_COLUMNS` (1 000 000) and `rows > DEFAULT_NATIVE_BINARY_MAX_NUM_ROWS` (1 000 000 000) both throw `TOO_LARGE_ARRAY_SIZE` (`NativeReader::read`, verified `src/Core/Defines.h:184,193`).
2. **No reserve-from-declared-rows**: an explicit code comment and `rows_to_reserve = min(rows, DEFAULT_INSERT_BLOCK_SIZE)` bound pre-allocation regardless of the declared row count; columns grow as data arrives. The defaults mask (`readDefaultsMask`) likewise grows only as its bytes arrive.
3. **Attacker-chosen type names are parse-depth-capped**: a `Data` packet column carries a type string resolved through `DataTypeFactory::getImpl` → `parseQuery(..., data_type_max_parse_depth = 150/300, ...)` (`DataTypeFactory.cpp:123–136`, `DataTypeFactory.h:39–41`); nested-type recursion bombs are bounded.
4. **Per-value string size capped at 16 GiB** (`SerializationString::MAX_STRING_SIZE`), checked **before** allocation with `TOO_LARGE_STRING_SIZE`; buffer growth is doubling (`roundUpToPowerOfTwoOrZero(max(offset, size*2))`), not from-declared-size; exception paths roll the column back to a consistent state (`data.resize_exact(offsets.back())`).
5. **Array sizes capped** (`SerializationArray`: `format_binary_max_array_size` for value-wise, `MAX_ARRAY_SIZE = 1 GiB` for bulk path) with `TOO_LARGE_ARRAY_SIZE`; nested-column consistency restored on exception.
6. End-of-block consistency checks: `res.rows() != rows` → `INCORRECT_DATA`; `ColumnString` size vs offsets; unknown columns rejected (unless `skip_unknown_fields`); index-mode cross-checks (`INCORRECT_INDEX`).

No finding — the `Native` decoding path implements the size-cap-then-allocate discipline consistently. (`receiveQueryPlan` and the `Native`-format *file* reader share these primitives; the file path also has the same caps.) Aggregate-state deserialization (`T07.7`) remains a separate follow-up.

### `T01.7` — TLS and `tcp_port_secure` configuration paths (done, session 15)

Read: `programs/server/Server.cpp` (`buildProtocolStackFromConfig` 4636–4797, legacy secure path 5038–5060, `createServers` 4813–4880), `src/Server/TLSHandler.cpp` (full), `src/Server/TLSHandler.h`, `src/Server/TLSHandlerFactory.h`, `src/Server/TCPProtocolStackFactory.h`, `src/Server/TCPProtocolStackData.h`, `src/Server/TCPHandler.cpp` (certificate authentication 2440–2472), `src/Server/CertificateReloader.cpp` (238–460), `src/Access/Authentication.cpp` (`checkSSLCertificateAuthentication` 328–363, dispatch 471–478), `src/Access/Credentials.h`, the ClickHouse-patched Poco under `base/poco/` (`SSLManager.cpp`, `SSLManager.h`, `Context.cpp`, `Utility.cpp`, `VerificationErrorArgs.cpp`, `Context.h`), `src/Core/ServerSettings.cpp` (2363–2364), `src/Server/MySQLHandler.cpp` (678–681), `docs/concepts/features/security/ssl-user-auth.mdx`.

Verified facts:

1. **Two TLS wiring paths.** Legacy: `tcp_port_secure` → `SecureServerSocket` bound with Poco's default server context (`openSSL.server.*` config) and `TCPHandlerFactory(secure=true)` (`Server.cpp:5038–5060`). New: `Server::buildProtocolStackFromConfig` composes layered protocol stacks — `tls` and `proxy1` wrapping `tcp`/`mysql`/`postgres`/`http`/`prometheus`/`interserver` — from `<protocols>` config; a `tls` layer creates a `TLSHandlerFactory` whose handler reads layer-local TLS options (`privateKeyFile`, `certificateFile` — defaulting to the key file — `caLocation`, `verificationMode`, `verificationDepth`, `loadDefaultCAFile`, `cipherList`/`cypherList`, `cipherSuites`, `requireTLSv1`/`1_1`/`1_2`, `dhParamsFile`, `ecdhCurve`, `disableProtocols`, `extendedVerification`, `preferServerCiphers`, `TLSHandler.cpp:26–94`), falling back to the default context when no key/cert is configured. After the handshake the upgraded `SecureStreamSocket` and the configured certificate path are handed to the inner layers via `TCPProtocolStackData` (`socket`, `certificate`).
2. **Stack validation.** Startup rejects: more than one `tls` layer in a stack; `impl` reference loops; an introspection protocol with a non-`tcp` leaf; `cipherSuites` on a `tls`/`postgres` layer without a layer-local key pair (with an ACME-specific message). This prevents ambiguous TLS configurations (e.g., two nested TLS layers with divergent trust anchors) from being accepted.
3. **Verification semantics** (patched Poco). `verificationMode` accepts only `none`/`relaxed`/`strict`/`once`; anything else throws when the context is first built (`Utility::convertVerificationMode`). The default is `relaxed` (`SSLManager.cpp:37`) = server-side `SSL_VERIFY_PEER` (`Context.h:72`): a presented client certificate is chain-verified (depth 9, `caLocation` CA paths + default CAs by default) and a verification failure aborts the handshake — the default invalid-certificate handler is `RejectCertificateHandler` (`SSLManager.cpp:50`) and `VerificationErrorArgs` ignores errors only if a handler says so (none registered for server contexts). The ClickHouse-patched `SSLManager::verifyCallback` additionally rejects distrusted certificates at any chain depth. `strict` adds `SSL_VERIFY_FAIL_IF_NO_PEER_CERT` — for the certificate-authentication path the difference is only whether a certificate must be presented at all.
4. **Certificate-based user authentication** (`TCPHandler.cpp:2446–2471`): a `SecureStreamSocket` connection with a peer certificate first tries `SSLCertificateCredentials` (subject/CN/SAN matching against the user's `ssl_certificate` authentication, incl. single-label wildcards and `EMAIL:` SAN case rules, `Authentication.cpp:328–363`), then falls back to password authentication on `AUTHENTICATION_FAILED` (deliberate; logged at information level), and retains the presented certificate for `session_log` regardless. The authentication layer matches subjects only — chain validity is the TLS layer's job. Cross-checked in OpenSSL: under `verificationMode: none` the server never sends `CertificateRequest` (`cert_request` set only there), and a client sending a `Certificate` message anyway is an unexpected message → handshake failure (`statem_srvr.c:219–240`), so an unverified certificate cannot be smuggled in; under `relaxed`/`strict`/`once` a presented certificate is chain-verified with failure fatal. The docs (`ssl-user-auth.mdx`) recommend `strict` and call `relaxed` a testing mode.
5. **Live certificate reload.** `TLSHandler::run` builds one context per layer prefix, cached in the Poco `SSLManager` custom server contexts, and passes it to `CertificateReloader::tryLoad` (no restart needed). ACME is supported; static keys + ACME in the same section are rejected (`CertificateReloader.cpp:365–370`). The reloader installs `SSL_CTX_set_cert_verify_callback` on managed contexts so the reloadable CA store participates in verification; before the store is loaded the callback behaves exactly like OpenSSL's default (`findOrInsert`, `CertificateReloader.cpp:257–283`).
6. **Require-secure-transport enforcement** (MySQL/PostgreSQL ports): `mysql_require_secure_transport` / `postgresql_require_secure_transport` check the *actual transport state*, not the client-advertised capability bit — a plaintext `HandshakeResponse` with `CLIENT_SSL` set cannot fake encryption (`MySQLHandler.cpp:678–681`, explicit comment). In-place TLS upgrade via `SecureStreamSocket::attach`. There is no equivalent setting for the native TCP port — which ports are exposed is the operator's decision (`tcp_port` vs `tcp_port_secure`), and `protocols.*` stacks make the TLS wrapping explicit.
7. **Network-level access control.** `TCPProtocolStackFactory` applies `<protocol>.networks` entries (`ip*`, `host*`, `host_regexp*`; an unknown pattern key is a config error) via `AllowedClientHosts` and rejects disallowed peers before any handler in the stack runs (`TCPProtocolStackFactory.h:47–75`).

No finding — chain validation is enforced by the TLS layer with fatal failure, the authentication layer does not claim to re-validate it, the docs state the requirement, and ambiguous or weakening configurations are rejected at startup.

---

## WS-03 — Wire-compatible and additional servers {#ws-03-record}

| Task | Status | Evidence | Findings |
|---|---|---|---|
| `T03.1` MySQL handshake and auth exchange | done | session 4 | — (hardened) |
| `T03.2` MySQL command packet handling and result encoding | done | session 4 | — (hardened) |
| `T03.3` PostgreSQL startup, auth, and query paths | done | session 4 | — (hardened) |
| `T03.4` PostgreSQL wire quoting/escaping | partial | session 4 | — (fuzzing deferred) |
| `T03.5` gRPC server setup, limits, and endpoints | done | session 4 | F-007 |
| `T03.6` ArrowFlight ticket parsing and auth | done | session 4 | F-007 (shared) |

### `T03.1` / `T03.2` — MySQL wire protocol (done, session 4)

Read: `src/Server/MySQLHandler.cpp` (full), `src/IO/MySQLPacketPayloadReadBuffer.cpp` (full), `src/Core/MySQL/PacketEndpoint.cpp` (spot).

Verified facts:

1. **Pre-auth bound**: the handshake response is capped at `MAX_HANDSHAKE_RESPONSE_PAYLOAD_SIZE = 64 KiB` with an explicit comment that the chain-of-16-MiB-packets pattern would otherwise be unbounded (`MySQLHandler.cpp:127–133`); `handshake_timeout_milliseconds` enforced on the socket read buffer (slow-loris guard).
2. **Transport-state TLS check**: required SSL is checked against the actual transport state, not the client's capability bit — a client cannot fake `CLIENT_SSL` in a plaintext response (`MySQLHandler.cpp:676–680`); charset and `CLIENT_PROTOCOL_41` validated.
3. **Auth uniformity**: failures reply identically regardless of whether the user exists; `auth_response` is cleared after use; SSL-request vs handshake-response disambiguation reads at most 36 bytes from the socket with an underflow guard (`finishHandshake`, `pos > packet_size` check at line 883).
4. **Command loop** (`run`, lines 745–810): commands executed without a MemoryTracker (`COM_INIT_DB`, `COM_FIELD_LIST`) are wrapped in `LimitReadBuffer(1000)`; packet chains validated (payload length ≤ 16 MiB, sequence-id checked in `MySQLPacketPayloadReadBuffer::nextImpl`); unknown commands rejected; per-connection errors don't leak user existence.
5. **Prepared statements** (server-side map): capped at 10 000 entries (`MAX_PREPARED_STATEMENTS`); `comStmtExecute` re-runs the stored statement text — no client-supplied parameter injection point; per-connection (mutex-guarded) map, monotonic 32-bit ids. Minor note (not a finding): exceeding the cap clears the *whole* map — self-inflicted only.
6. `comQuery` reads the query from the already-received payload buffer (bounded by packet/frame content); the federated-server setup path applies `max_query_size` via `LimitReadBuffer`.

No finding.

### `T03.3` — PostgreSQL startup and auth (done, session 4)

Read: `src/Server/PostgreSQLHandler.cpp` (`run`, `startup`, `establishSecureConnection`, message loop, COPY staging at lines 114–285), `src/Core/PostgreSQLProtocol.h` (`AuthenticationManager`, message classes, `max_unauthenticated_message_size`).

Verified facts:

1. **Pre-auth bound**: every unauthenticated message deserializes through `deserializePayload(..., max_unauthenticated_message_size = 10000)` (`PostgreSQLProtocol.h:67`); the startup message length is validated to 9–10000 bytes before allocation (`PostgreSQLHandler.cpp:1265–1270`); initial-message length ≥ 8 enforced; `handshake_timeout_milliseconds` set with a comment acknowledging the silent-peer risk.
2. **Auth**: SASL (SCRAM) message reads bounded by the same 10 000-byte cap; auth failures reply `28P01 Invalid user or password` uniformly (no user/enumeration oracle); output-canceled clients rethrow instead of leaking further errors. MD5/cleartext per user config handled by `AuthenticationManager` via the standard `Session` stack.
3. **Cancellation**: `BackendKeyData` secret is a fresh random per-connection key registered in the process list; query IDs deliberately **exclude** the secret (comment at `queryIdFor` — `system.processes`/`query_log` expose query ids, so a predictable or secret-derived id would either leak or be squattable).
4. **COPY FROM STDIN staging**: `CopyData` frames are chained as one stream with poll-interval cancellation checks (100 ms), payload staged in bounded frames — an explicit comment documents the memory-bound reasoning (no whole-advertised-payload reserve, cancellable mid-frame).
5. Client encoding normalized and restricted to UTF-8; `database` from the startup message goes through `checkSettingsConstraints` like any setting.

No finding.

### `T03.4` — PostgreSQL quoting/escaping (partial, session 4)

Read: `src/Server/PostgreSQLQuoting.cpp` (structure, `appendQuoted`, `readDoubledQuoteToken`, escape-string decoder), `src/Core/PostgreSQLProtocol.h` (`skipOpaqueSQLToken`, `PreparedStatemetsManager`).

Verified facts: `appendQuoted` is cross-dialect-correct by construction (quote doubling, backslash doubling, all control bytes incl. `\r`/`\n`/`\t` hex-escaped, DEL escaped) with comments explaining the PostgreSQL-vs-ClickHouse scanner agreement; the escape-string decoder implements the full PostgreSQL escape set (octal/hex/Unicode with surrogate pairs); `skipOpaqueSQLToken` handles nested block comments and dollar-quoted strings for parameter scanning; prepared statements are capped (`limit_statements`).

Open: literalization-injection freedom of `convertPostgreSQLQuoting` is a property best established by differential fuzzing (plan [5.2](SECURITY_REVIEW_PLAN.md#fuzzers)); the fuzzer build does not currently include a `PostgreSQLQuoting` target (candidate for a new fuzzer — noted in `T07.9` follow-up). Status `partial`.

### `T03.5` / `T03.6` — gRPC and ArrowFlight (done, session 4)

Read: `src/Server/GRPCServer.cpp` (auth at `executeQuery` lines 1066–1102, builder setup at 2411–2420), `src/Server/ArrowFlight/ArrowFlightServer.cpp` (builder at 774–778, `handleCall` at 842), `src/Server/ArrowFlight/AuthMiddleware.h`, `programs/server/config.xml` (both ports disabled by default).

Verified facts:

1. **gRPC**: authentication (`session->authenticate(user, password, ...)`) runs inside `Call::executeQuery`, i.e. **after** gRPC has received and buffered the complete `QueryInfo` message; `builder.SetMaxReceiveMessageSize(config.getInt("grpc.max_receive_message_size", -1))` — default **-1 = unlimited**. Recorded as **F-007** (Low): on deployments that enable the gRPC port, a pre-auth peer can make the server buffer an arbitrarily large message; gRPC allocations are outside the server MemoryTracker. Mitigations: port disabled by default (`<grpc_port>` commented out, `config.xml:355`), documented setting.
2. **ArrowFlight**: same `SetMaxReceiveMessageSize(-1)` with the explicit comment "As Arrow Flight servers do: a message is not limited in size" (deliberate protocol-convention choice); every call authenticates through `AuthMiddlewareFactory::startCall` before the handler (bearer token with expiry, or password), `DoExchange`/`ListFlights` not implemented; port not present in default config. Shares F-007.
3. gRPC credentials default to `InsecureServerCredentials` when `grpc.enable_ssl` is off (passwords then travel in cleartext inside the protobuf, same as the native protocol without TLS); TLS config paths mirror the main server's.

---

## WS-02 — HTTP interface {#ws-02-record}

| Task | Status | Evidence | Findings |
|---|---|---|---|
| `T02.1` header parsing limits and edge cases | done | session 1 | — (hardened; details below) |
| `T02.2` auth header/token handling in `authenticateUserByHTTP` | done | session 5 | — (hardened) |
| `T02.3` body/chunking/`Content-Length` semantics | done | sessions 1, 17 | F-002, F-009 |
| `T02.4` parameter and URL parsing, smuggling vectors | done | sessions 1, 5 | — (hardened) |
| `T02.5` endpoint inventory and per-endpoint auth matrix | done | sessions 1, 18 | F-001, F-004 |
| `T02.6` CORS and response header injection | done | session 5 | — (hardened) |
| `T02.7` error-path information disclosure | done | sessions 5, 18 | — |
| `T02.8` HTTP-path upload tables and path hints | done | session 5 | — (hardened) |
| `T02.9` SSH protocol server framing/handshake (added, see P-1) | done | sessions 1, 5 | — (delegated to libssh) |
| `T02.10` SSH `SetEnv` client-option passing (added, see P-1) | done | session 1 | F-003 |

### `T02.1` — Header parsing limits (done, session 1)

Read in full: `src/Server/HTTP/ReadHeaders.cpp` (259 lines), `src/Server/HTTP/HTTPServerRequest.cpp`, `src/Server/HTTP/HTTPContext.h`, wiring in `programs/server/Server.cpp` (`Server::httpContext`, line ~4800), defaults in `src/Core/Settings.cpp` (lines ~3861–3905).

Verified facts:

1. **All request-line and header sizes are capped** in `readHTTPRequestHead` and `readHeaders` (`ReadHeaders.cpp`): method ≤ 32 bytes, version ≤ 8, URI ≤ `http_max_uri_size` (default 1048576), field count ≤ `http_max_fields` (default 1000), field name ≤ `http_max_field_name_size` (4096), field value ≤ `http_max_field_value_size` (131072), total ≤ `http_max_request_header_size` (10485760). Oversized input throws `Poco::Net::MessageException` → 400.
2. **Slow-loris protection**: `http_headers_read_timeout` (default 30 s, `Settings.cpp:3892`) is enforced as a total deadline for the header phase in `HTTPServerRequest` (via `setHandshakeTimeout`), with comments referencing the attack explicitly.
3. **Request framing is strict** (`checkBodyFraming`, `ReadHeaders.cpp`): at most one `Content-Length` (decimal only, `Poco::NumberParser::tryParse64`), rejects `Content-Length` + `Transfer-Encoding` together, rejects non-chunked `Transfer-Encoding`, rejects chunked in HTTP/1.0. Values of framing fields are kept raw (not RFC 2047-decoded) so a fronting proxy judges the same framing. This is a deliberately conservative anti-smuggling posture.
4. **Header-injection hardening**: RFC 2047 `decodeWord` output is scanned for CR/LF/NUL and rejected; field names reject control characters; folded (obs-fold) values rejected; a post-parse pass rejects any field line starting with whitespace.
5. **Limits come from the server's global context** (`Server::httpContext()` → `HTTPContext(context())`), so pre-auth parsing limits are operator-controlled, not request-controlled.
6. The limit defaults were tightened in 26.1 specifically "to limit pre-authentication memory usage by HTTP connections" (settings-changelog entries in `Settings.cpp` for `http_max_fields`, `http_max_field_name_size`, `http_max_request_header_size`) — the surface was consciously hardened recently; good calibration point. Worst-case pre-auth header memory per connection ≈ 10 MiB (the total cap), bounded further by connection limits (see `T15.3`, open).

No finding: this component is hardened; nothing to report beyond the observation that an operator raising `http_max_request_header_size` re-opens the pre-auth memory surface (documented behavior).

### `T02.3` — Body/chunking (done, sessions 1 + 17)

Read: `src/IO/HTTPChunkedReadBuffer.cpp` (full), `HTTPServerRequest.cpp` body-stream setup, `HTTPHandler::handleRequest` ordering.

1. **Auth ordering verified**: `HTTPHandler::processQuery` calls `authenticateUser` (line ~315) before any body read; the pre-auth `HTMLForm(settings, request)` constructor parses only the URI query string (`HTMLForm.cpp:73`). Body reads (query data, `param_` form fields, multipart) happen post-auth. The pre-auth phase is therefore headers-only.
2. **Chunk size parsing** (`HTTPChunkedReadBuffer::readChunkHeader`): hex digits only, multiplication/addition overflow-checked (`mulOverflow`/`addOverflow`), capped at `max_chunk_size` = `HTTP_MAX_CHUNK_SIZE` = 100 GiB hardcoded (`HTTPServerRequest.cpp:28`). No allocation happens from the declared size alone in the fast path (zero-copy when the chunk fits the read buffer).
3. **Allocation on declared size** (`nextImpl`): when the declared chunk exceeds buffered bytes, `memory.resize(chunk_size)` runs before data arrives. The `Memory` struct uses `Allocator` → `CurrentMemoryTracker::alloc` (throwing path, `Allocator.cpp:78`), so the allocation is capped by the current memory tracker — which is the query/user context while an INSERT pipeline reads the body, and the server-global context for `param_`-style body reads that happen outside query execution. Recorded as F-002 (Low): an authenticated user can make the server hold up to the then-current memory limit per connection during the receive window (`http_receive_timeout`, default 30 s, `DEFAULT_HTTP_READ_BUFFER_TIMEOUT`, `Core/Defines.h:75`); a tighter scratch-buffer cap (e.g. read `min(chunk_size, 1 MiB)` pieces) would remove the wedge. No memory-safety issue: `readStrict` + bounds are exception-safe.
4. Bare-LF chunk headers are rejected explicitly (`skipChunkExtension`) — deliberate anti-smuggling note about a fronting proxy reading the line differently.
5. `Expect: 100-continue` is deferred until the handler first reads the body (`shouldDeferHTTP100Continue`); when not deferred, `sendContinue()` may fire before auth (protocol-legal); the server then discards the body on auth failure. Informational only.

Completion (session 17): both open items closed. Read: `src/IO/LimitReadBuffer.cpp` (full), `src/Server/HTTP/HTTPServerRequest.cpp:93–130`, `src/Server/HTTP/ReadHeaders.cpp` (`checkBodyFraming` re-verified), `src/Server/HTTP/HTMLForm.cpp` (`load` 84–121, `readQuery` 129–188, `readMultipart` 190–254, `MultipartReadBuffer` 257–358), `src/Core/ExternalTable.cpp:211–305`, `src/Core/Settings.cpp:5673`, `src/Server/TCPServer.cpp:232–247`, `src/Common/ThreadStatus.cpp:168–177`, `src/Server/HTTPHandler.cpp` (context creation 507–515 vs multipart load 2083, 2267–2270).

6. **Truncated `Content-Length` bodies — explicit exception, never a silent short read.** `HTTPServerRequest.cpp:108–112` wraps the body in `LimitReadBuffer` with `read_no_less = read_no_more = content_length` and no `expect_eof` (“`Content-Length` already defines where the body ends, and with keep-alive the socket legitimately holds the bytes of the next request”). A short body (EOF before `content_length` bytes) ends in `CANNOT_READ_ALL_DATA` — “Unexpected EOF, got N of M bytes” (`LimitReadBuffer.cpp:36`). The preceding comment (`HTTPServerRequest.cpp:93–99`) documents the deduplication rationale: a partial INSERT that happens to parse as valid TSV at EOF could be retried as the same increment id. `checkBodyFraming` re-verified end-to-end: single decimal `Content-Length` only, `CL`+`TE` together rejected, non-chunked `Transfer-Encoding` rejected, chunked in HTTP/1.0 rejected (consistent with `T02.1`/`T02.4`).
7. **Multipart parsing limits — capped at the consumer, uncapped underneath (F-009).** `load` requires a non-empty client-supplied `boundary` (`BAD_ARGUMENTS`, `HTMLForm.cpp:107–110`; the comment explains that without it “every line starting with `--` would be taken for a boundary line”); a body whose lines contain no boundary at all is rejected (“No boundary line found”, 198–199). Part headers go through the shared `readHeaders` (208) with the same caps as request headers (1000 fields / 4 KiB names / 128 KiB values / 10 MiB total); form field count is re-capped (205). The no-filename value branch caps accumulation per character at `max_field_value_size` (230–236; the `>` comparison lets the value reach the cap + 1 byte before throwing — cosmetic; the query-string variant at 164–168 is exact). Filename parts (external tables) are capped cumulatively by `http_max_multipart_form_data_size` (per-user setting, default 1 GiB, `Settings.cpp:5673`) via `LimitReadBuffer` with `expect_eof = true` and cumulative `form_data_bytes_read` accounting (`ExternalTable.cpp:218–227, 304`); setting it to `0` disables the wrapper. Schema confusion between successive parts is explicitly handled (`isCompatibleHeader` with the documented type-confusion rationale, `ExternalTable.cpp:279`). Truncated-multipart defense: a “fake” EOF (connection dropped mid-part) without the closing boundary throws `CANNOT_READ_ALL_DATA` (“did not find the last boundary”, 251–253) — the multipart analog of item 6.

   Recorded as F-009 (Low, CWE-770): all those caps are enforced by the *consumers* of `MultipartReadBuffer`, but `nextImpl` first accumulates each line — part-header lines, part-data lines, and boundary-scan lines alike — into a `std::string` via `readLine`, with no length cap (289–318; whole line read at 341, exposed via `BufferBase::set` at 354). A single line longer than any cap is fully accumulated before the consumer throws. On `Content-Length` bodies the line is bounded by the body length; on chunked or lengthless-EOF bodies (the no-`CL`/no-`TE` case that `HTTPServerRequest.cpp:115–121` only logs, frequency-limited) the only bounds are the bytes actually sent and the connection thread's memory tracker: the per-connection `ThreadStatus` tracker parented to `total_memory_tracker` (`TCPServer.cpp:237`, `ThreadStatus.cpp:174–177`). No user-level memory limit is attached on the HTTP connection thread during `params.load`: it runs after `makeQueryContext` (`HTTPHandler.cpp:507/515 → 2083`), but neither `HTTPHandler.cpp` nor `Session::makeQueryContext` contains `MemoryTracker` wiring; user-level tracking starts with query execution. Auth-gated (post-`authenticateUser`); each occurrence requires actually sending the line bytes. Same CWE-770 family as F-002, but text-driven accumulation as bytes arrive, not a declared-size pre-allocation; a `max_line_size` bound inside `readLine` (or capping the accumulation at `max_request_header_size`) would close it.

`T02.3` done: items 1–5 (session 1) + 6–7 (session 17).

### `T02.5` — Endpoint inventory (done, sessions 1 + 18)

Read: `src/Server/HTTPHandlerFactory.cpp` (`addCommonDefaultHandlersFactory`, `addDefaultHandlersFactory`, `createHandlerFactory`, `createHTTPHandlerFactory`), `src/Server/WebUIRequestHandler.cpp`, `src/Server/WebTerminalRequestHandler.cpp`, `src/Core/ServerSettings.cpp` (`enable_webterminal`, `default_session_user`).

Default HTTP port endpoints (verified registrations, `HTTPHandlerFactory.cpp:476–600`):

| Path | Handler | Auth | Notes |
|---|---|---|---|
| `/` | `IndexRequestHandler` or config-driven static | none (static landing) | `http_server_default_response` can replace |
| `/ping` | `PingHandler` | none | fixed response |
| `/replicas_status` | `ReplicasStatusHandler` | none | readiness JSON |
| `/play`, `/dashboard`, `/binary`, `/merges`, `/jemalloc`, `/schema`, `/processors-profile`, `/docs`, `/clickstack`, `/ui`, `/js/*` | WebUI handlers | none (static embedded HTML only — verified `WebUIRequestHandler.cpp`) | `/jemalloc` serves a static page, not heap data |
| `/webterminal` | `WebTerminalRequestHandler` | WebSocket in-band auth (see below) | embedded client |
| `/metrics` (9363 server or main port per config) | Prometheus | none by default | `T18.5` |
| main query handler (catch-all POST/GET) | `HTTPHandler` | `authenticateUserByHTTP` | the SQL surface |
| `/.well-known/acme-challenge/...` | `ACMERequestHandler` | none | only with `acme` config; challenge-value writes (see `T13.6`, open) |

Verified observations:

1. **Web terminal is enabled by default** (`enable_webterminal` = `true`, `ServerSettings.cpp:1965`): `/webterminal` upgrades to WebSocket and serves an **embedded `clickhouse-client` in a PTY** (`WebTerminalRequestHandler.cpp:744+`). The implementation is defensively written: strict same-origin `Origin` enforcement (or explicit `webterminal_allowed_origins` allowlist, verified both branches), 4 KiB cap + 5 s deadline on the pre-auth auth frame, 16 MiB cap on later frames, field-length limits (user ≤ 256, password ≤ 1024), authentication via the standard `Session::authenticate(BasicCredentials)` with the same `default_session_user` fallback as HTTP, and — importantly — the `envs` map passed to the embedded client is **forced empty** (`WebTerminalRequestHandler.cpp:752–756`) precisely to prevent CLI-flag injection. Recorded as F-004 (Informational posture note): a default-on interactive client on the SQL-facing port is a wide surface for misconfigured deployments (e.g. exposed 8123 + passwordless `default` user converts directly into an interactive terminal), though no privilege escalation exists for correctly configured users.
2. **SSH protocol server exists** — see plan correction P-1. `SSHPtyHandler::envRequest` accepts `SetEnv`-carried variables and forwards them to the embedded client as **command-line options** (`ClientEmbedded::run`, `SSHPtyHandler.cpp:225–232`), gated by `ssh_server.enable_client_options_passing` (default **false**; when enabled the server logs "considered unsafe and shouldn't be used in production", `SSHPtyHandlerFactory.h:78–81`). With the flag on, the `pager` option executes an arbitrary command server-side (`ClientBase.cpp:1279` `ShellCommand::execute(pager)`) — RCE as the server user by design. Recorded as F-003 (Low, configuration-gated; default-off; documented-unsafe).
3. `/replicas_status`, `/ping`: verified static/fixed content, no hostnames or paths echoed.

Completion (session 18): both deferred families audited. Read: `src/Server/HTTPHandlerFactory.cpp` (`SQLDefinedHTTPHandlerFactory` 74–131, `createHandlersFactoryFromConfig` 207–406), `src/Server/HTTPHandlerFactory.h` (`HandlingRuleHTTPHandlerFactory`), `src/Server/HTTPHandlerRequestFilter.cpp` (full, 395 lines), `src/Server/StaticRequestHandler.h`, `src/Server/HTTPHandler.cpp` (`HTTPHandlerConnectionConfig` 265–272, `PredefinedQueryHandler::getQuery`/`customizeQueryParam`, SQL-security request filtering 464–481, `rejectRequestInput` 1690, `makeSQLSecurityQueryContext` 1699), `src/Interpreters/InterpreterCreateHandlerQuery.cpp` (`validateHandlerQuery` 297–415), `src/Common/SQLDefinedHandlers/SQLDefinedHandler.cpp` (`matchesURL`/`matchesMethod`/`matchesProtocol`), `src/Server/HTTP/authenticateUserByHTTP.cpp:194–330` (config-credentials interaction).

4. **Config-defined handlers** (`createHandlersFactoryFromConfig`, dispatch 245–395): unknown `handler.type` values and unknown rule/filter elements are hard config errors (`INVALID_CONFIG_PARAMETER` / `UNKNOWN_ELEMENT_IN_CONFIG`) — fail-close on typos. `static` serves a fixed configured string (no file I/O, no path handling); `redirect` redirects to a configured URL with parsed header overrides (an open redirect only by the operator's own choice); `dynamic_query_handler` and `predefined_query_handler` are SQL surfaces through the standard `HTTPHandler` authentication path. Handler filters (`HTTPHandlerRequestFilter.cpp`): URL matching ignores the query string, prefix matching is on path-segment boundaries ("/api/v1" does not match "/api/v1beta"), regexes are RE2 (linear-time — no catastrophic backtracking from operator-supplied patterns) compiled at startup with `CANNOT_COMPILE_REGEXP` on bad patterns, `host` filters reject ports and wildcards at config time with explanatory errors, and the obsolete `regex:` marker in `url` values still works. A rule may pin `handler.user` (`HTTPHandlerConnectionConfig` 265–272): the endpoint then authenticates every request as that user via `AlwaysAllowCredentials` — a documented composable-protocols feature; `handler.password` is hard-rejected ("will be ignored. Please remove it from config") so no plaintext password lands in config, but the endpoint itself performs no request-side authentication: reaching the port equals acting as that user (operator trust decision, same family as F-004's posture note). Credential mixing is rejected for `X-ClickHouse-*` headers, client certificates, SPNEGO and the `Authorization` header (194–308); request query-parameter credentials are silently *overridden* by the configured user (the documented precedence for the browser workaround path) — an asymmetry worth knowing, not a defect.
5. **SQL-defined handlers** (`CREATE HANDLER`):
   - Registry (`SQLDefinedHandlersFactory`): in-memory, lazily loaded, Keeper-replicated when configured; matched after all config-defined handlers (config wins), in lexicographic name order; matching uses the URL path only (query string and fragment excluded, `find_first_symbols<'?', '#'>`), `HEAD` reuses the `GET` handler, and every path/method match answers `OPTIONS` so the generic CORS branch can respond; `ParserCreateHandlerQuery` never stores `HEAD`/`OPTIONS`, so they cannot be matched directly.
   - Creation (`InterpreterCreateHandlerQuery`): requires `CREATE_HANDLER`/`ALTER_HANDLER`; the stored query is validated like a view — an INVOKER handler stored without full access may contain only parameterless, SETTINGS-less SELECTs, checked against the storer's privileges *without a current database* (names resolved in the request's current database are refused with an explanatory error); DEFINER/NONE handlers may store only SELECT and INSERT-into-table statements, may not change `readonly` or the settings profile, and are refused from sessions with temporary tables; a non-self definer requires `SET_DEFINER`; SQL SECURITY NONE requires `ALLOW_SQL_SECURITY_NONE`.
   - Serving: authentication is unchanged — the request still authenticates a real user (`authenticateUserByHTTP`). For DEFINER the query context is a copy of the **global** context with the definer's user ID and user names ("so the remote parts of the query authenticate as the definer as well"), for NONE the user names are cleared; `readonly` is the stricter of the caller's and the definer's. The request's influence on the stored query is minimized: every request-supplied setting except `default_format`/`output_format` is rejected (464–471), as are `filter` parameters, unrecognized parameters, `role`, and `query_id`/`quota_key` with their headers (they would choose the definer's running query to replace and its quota key); multipart external tables are rejected (`RejectingPartHandler`); request values bind only to `receive_params`-declared names (duplicates rejected, `_request_body` bindable only from the body or a URL-REGEXP capture); a stored-INSERT handler that feeds the body to the query sets `parse_query_from_initial_buffer` so the body is never parsed as SQL (blocks extending a bodyless INSERT with `UNION ALL SELECT`); the stored text is pinned to the ClickHouse SQL parser regardless of the request's `dialect`, while request-controlled construction snippets keep the caller's parser limits.

No new finding: both families are fail-close and narrowly scoped. Posture notes: config `handler.user` endpoints authenticate nothing by themselves (documented feature), and SQL SECURITY DEFINER/NONE endpoints run stored queries as another principal — their documented purpose, with the request's influence reduced to the output format and declared parameters.

### `T02.2` — `authenticateUserByHTTP` (done, session 5)

Read: `src/Server/HTTP/authenticateUserByHTTP.cpp` (full).

Verified facts:

1. **Scheme mixing is uniformly rejected**: every pair of {config credentials, `X-ClickHouse-SSL-Certificate-Auth`, `X-ClickHouse-User`/`X-ClickHouse-Key` headers, `Authorization` header, query-parameter credentials} throws `AUTHENTICATION_FAILED` with a clear message before any authentication state is established — no downgrade or confusion vector.
2. Query-parameter credentials take precedence over a remembered Basic `Authorization` header (documented browser behavior workaround); the `Authorization: never` sentinel suppresses the header for scripted requests.
3. `Basic` scheme: `Poco::Net::HTTPBasicCredentials` parse failures → `BAD_ARGUMENTS` (no echo of the malformed value); empty user resolves to `default_session_user`, whose emptiness is a hard reject (recorded in `system.session_log` as `LoginFailure`).
4. `Negotiate` (SPNEGO): token is strict-base64-decoded (`Poco::tryBase64Decode(..., BASE64_STRICT)`) before entering `GSSAcceptorContext::processToken`; multi-round SPNEGO state is kept per-connection in `request_credentials` (no cross-user state mixing — a scheme change mid-connection produces the "unexpected scheme" reject). The GSS library surface itself is `T04.6` follow-up.
5. Early server-memory check before authentication, per-user ignore list (`users_to_ignore_early_memory_limit_check`), anonymous rejections ordered before the memory check for auditability — consistent with the native protocol.
6. `X-Forwarded-For` is only honored for the authenticating address when `auth_use_forwarded_address` is enabled (default off), and must parse as an IP literal (strict `INCORRECT_DATA` otherwise); `setHTTPClientInfo` records the rest untrusted.
7. TLS client certificate captured for `session_log` regardless of the auth method actually used (mirrors `TCPHandler::receiveHello`).

No finding.

### `T02.4` — URL/parameter parsing and smuggling (done, sessions 1 + 5)

Read: `src/Server/HTTPHandler.cpp` (parameter collection at lines 355–445, filter assembly at 1029–1090), `src/Server/HTTPQueryConstructor.cpp` (`parseHTTPPath`, `splitPathComponents`), plus session 1's `ReadHeaders`/`checkBodyFraming` record.

Verified facts:

1. Request smuggling: handled by `checkBodyFraming` (session 1) — single `Content-Length`, `CL+TE` rejected, bare-LF lines rejected, obs-fold rejected.
2. URL path parsing (`parseHTTPPath`): percent-decoding happens **after** splitting on `/`, so `%2F` remains data inside a component; fully back-quoted components are literal table names (dots not split); format/compression suffixes are parsed from the right and matched case-insensitively against the registered format list — no string concatenation into SQL identifiers anywhere.
3. Parameters: reserved names (`user`, `password`, `session_id`, `stacktrace`, …) are consumed by the handler, never propagated as settings; settings are applied only for names allowed by `access_control.isSettingNameAllowed` (the settings-constraints feature — a profile can prohibit names); unrecognized parameters are deferred and only become filter expressions when `http_allow_filters_as_unrecognized_url_parameters` is enabled (default off).
4. Filter assembly: path filters, repeated `?filter=` and unrecognized-param filters are combined with `AND` into the `filter` **setting**, whose value is enforced through `checkSettingsConstraints` (a `const`-constrained `filter` blocks additions) and applied by the engine **on the parsed AST** (`applyQueryConstructionSettings`) — not by string interpolation into the query. `param_`/`{name:Type}` substitution is typed (analyzer), so parameter values cannot break out into SQL.
5. `?stacktrace=1` (opt-in) controls stack-trace inclusion in error responses — a documented debug affordance; `X-ClickHouse-Exception-Tag` carries the exception code (see `T02.7`).

No finding.

### `T02.6` — CORS and response-header injection (done, session 5)

Read: `src/Server/HTTP/HTTPServerResponse.cpp` (`writeStatus`/`writeHeaders`), `src/Server/HTTP/WriteBufferFromHTTPServerResponse.cpp` (CORS at line 109), `src/Server/HTTPHandler.cpp` (`Content-Disposition` at 1484), `src/Server/HTTPHandlerFactory.cpp` (`addHTTPOptionHeadersFromConfig`).

Verified facts:

1. CORS: `Access-Control-Allow-Origin` is always the literal `*` (setting `add_http_cors_header`); no request-controlled value is reflected into any CORS header. Credentials-mode CORS exposure is therefore not applicable.
2. `Content-Disposition` filenames are sanitized: control/delete bytes, `"`, `\\` and `/` are stripped (explicit anti-header-injection and anti-path-hint comment, `HTTPHandler.cpp:1473–1483`).
3. Config-driven response headers (`http_options_response`, handler `headers`) exclude framing headers (`isHTTPFramingHeader`); the `WWW-Authenticate` realm comes from user configuration only.
4. Serialization itself (`MessageHeader::write`) does not CRLF-sanitize values — noted as a latent constraint, but no path from request-controlled bytes into a response header value was found (the findings above close each candidate).

No finding.

### `T02.7` — Error-path information disclosure (done, sessions 5 + 18)

Session 5 established: error responses carry `X-ClickHouse-Exception-Tag` with the exception code and the message without stack traces by default (`getCurrentExceptionMessage(false)`); `?stacktrace=1` is opt-in (documented). Server display name (`X-ClickHouse-Server-Display-Name`) is config-controlled. `session_log` records authentication failures with addresses.

Completion (session 18) — message-content sweep. Read: `src/Server/HTTPHandler.cpp` (catch handler 1933–2008, `stacktrace` param 1577/1934), `src/Server/HTTP/WriteBufferFromHTTPServerResponse.cpp` (`cancelWithException` 255–318), `src/Common/Exception.cpp` (`getExtraExceptionInfo` 458–484, `getCurrentExceptionMessage` 503–509, `formatStackTraceSection` 494–500), `src/Common/Exception.cpp:783` (`ExecutionStatus::fromCurrentException`), `src/Server/HTTP/HTTPServerConnection.cpp:44, 106–107` (Server header), `src/Access/AccessControl.cpp` (`authenticate` 951–1013, uniform catch-all 986–1012), `src/Access/MultipleAccessStorage.cpp` (`authenticateImpl` 518–580, `throw_name_collision` 527–532), `programs/server/Server.cpp` (HTTPServerParams wiring), `base/poco/Net/src/HTTPServerParams.cpp` (default software version), representative `throw` sites in `src/Storages/MergeTree/MergeTreeData.cpp`, `src/Databases/DatabaseOrdinary.cpp`.

Verified:

1. **Stack traces**: `?stacktrace=1` is AND-gated with the `enable_http_stacktrace` server config (default `true`, so an operator can disable the affordance server-wide) — `HTTPHandler.cpp:1577/1934`. Remote-server exceptions arrive with embedded traces and are reformatted (`check_embedded_stacktrace`), server-to-server, consistent with the same opt-in policy on the originating server.
2. **Pre-auth error surface**: authentication failures are uniform by design — `AccessControl::authenticate`'s catch-all replaces every storage-level failure (unknown user, wrong password, name collision across user directories, quota) with the same message, with an explanatory comment ("We use the same message for all authentication failures because we don't want to give away any unnecessary information for security reasons"); the exact reason goes to the server log at information level. Verified that even `MultipleAccessStorage`'s name-collision message (which names the user directories) and the `throwNotFound` path cannot escape: both are re-wrapped by the catch-all. No user-enumeration oracle via HTTP error text.
3. **No `Server` header**: Poco's `HTTPServerParams` never initializes `_softwareVersion` and ClickHouse never sets it, so the header is empty-skipped (`if (!server.empty())`) — no server software/version disclosure in response headers.
4. **Version in error bodies**: appended only when `session->sessionContext()` exists (`include_version`), and the session context is created **after** successful authentication (`authenticateUser` at `HTTPHandler.cpp:315` precedes `makeSessionContext` at 340/346) — unauthenticated errors carry no version. Post-auth, the version is public information (`system.versions`).
5. **Path/host echoes in authenticated errors**: storage-engine errors echo full data paths (e.g. `MergeTreeData.cpp:802, 6772, 9303` — part paths) and distributed errors echo `host:port`, but both audiences can read the same from `system.parts.path`, `system.disks.path` and `system.clusters` (all readable without privileges). The `getExtraExceptionInfo` ENOSPC extension appends the filled filesystem's path — likewise `system.disks`-visible. Framing/parse errors pre-auth are fixed text (411 Length Required, "Malformed HTTP request URI", `CANNOT_READ_ALL_DATA` byte counts). No message class found that discloses data an authenticated requester cannot obtain another way.

No finding. `/metrics` content remains deferred to `T18.5` as planned.

### `T02.8` — HTTP-path uploads (done, session 5)

Read: `src/Server/HTTP/createTableForHTTPPathUpload.cpp` (full), `src/Server/HTTPHandler.cpp` (`validateHTTPPathUpload` at 166, upload flow at 1202+).

Verified facts:

1. `PUT /db/table.CSV` style uploads: `validateHTTPPathUpload` requires a known format suffix and rejects path filters; the table path goes through `parseHTTPPath` (same hardened parser as `T02.4`).
2. Auto-created tables (`http_put_create_table_with_inferred_schema_if_not_exists`): access checked (`CREATE_TABLE`) **before** reading the body; the generated `CREATE TABLE` is built as an AST (not string-concatenated) and executed as the user (not marked internal — "the access rights of the user and the other checks of a `CREATE TABLE` query apply"); schema inference is bounded by `input_format_max_rows/bytes_to_read_for_schema_inference`; `INSERT` right checked before data ingestion; `if_not_exists` for concurrency.
3. Buffer ownership handled explicitly (`OwningPeekableReadBuffer` with documented base-class ordering for `PeekableReadBuffer`'s destructor requirement).

No finding.

### `T02.9` — SSH server framing (done, sessions 1 + 5)

The SSH wire protocol itself is delegated to **libssh** (`contrib/libssh`): framing, key exchange, cipher negotiation, and channel multiplexing are not ClickHouse code; the handler maps libssh callbacks onto ClickHouse sessions (`SSHPtyHandler::authPublicKey`/`authPassword`/`authNone`, verified session 1 — `none` only succeeds for empty-password users). ClickHouse-side auth: user resolution through the standard `Session` stack, with `system.session_log` failure records; PTY request handling bounds window/terminal strings. Follow-up: libssh version pinning/cves are `T17.2` (supply chain). No ClickHouse-side finding.

---

---

## WS-07 — Input formats, codecs, aggregate states {#ws-07-record}

| Task | Status | Evidence | Findings |
|---|---|---|---|
| `T07.1` `Native` column encoders/decoders audit | done | sessions 3, 18 | — (hardened) |
| `T07.2` aggregate state deserialization | done | sessions 7, 18 | — (spot-checks clean) |
| `T07.3` compression codec dispatch and parameters | done | sessions 3, 7 | — (hardened) |
| `T07.4` `CapnProto`/`Protobuf` schema loading and decoding | done | session 8 | — (hardened) |
| `T07.5` binary formats: Avro/BSON/MsgPack/ORC/Arrow | done | session 10 | **F-008** (BSON declared-size resize) |
| `T07.6` JSON family | done | session 6 | — (no finding; one fragility note) |
| `T07.7` CSV/TSV/Values/HiveText/text family | done | sessions 9, 13 | — |
| `T07.8` Excel/GeoJSON/DWARF/Form/Freeform | done | session 12 | — (2 hardening nits recorded) |
| `T07.9` fuzzer coverage matrix and gaps | done | sessions 6, 18 | — |
| `T07.10` format-level `max_` settings audit | done | session 11 | cross-family caps map; only gap is F-008 |

### `T07.6` — JSON family (done, session 6)

Read: `src/Functions/FunctionSQLJSON.h` (path parsing at 185–230, parser setup at 498–559), `src/Common/JSONParsers/SimdJSONParser.h` (full), `src/Functions/JSONPath/Generator/GeneratorJSONPath.h` (`getNextItem`), all four visitors (`Root`, `MemberAccess`, `Range`, `Star`), `src/Functions/JSONPath/Parsers/ParserJSONPathRange.cpp`.

Verified facts:

1. **JSONPath expressions are parse-depth- and backtrack-capped**: `ParserJSONPath` runs under `max_parser_depth`/`max_parser_backtracks` (default 1500 / 1 000 000; a user can only affect their own query's limits). Range indices are `UInt32`, capped at `std::numeric_limits<UInt32>::max()` at parse time — no negative or huge index types.
2. **simdjson streaming contract is honored**: `SimdJSONParser::parse(json, readable_bytes_after, ...)` passes `realloc_if_needed = (readable_bytes_after < SIMDJSON_PADDING)` — in-place parsing happens only when at least `SIMDJSON_PADDING` initialized bytes follow the document in memory (verified `ColumnString`-adjacent usage comment; the constructor forces `number_as_string(true)` so >64-bit integers stay strings instead of erroring the document).
3. **The JSONPath generator replay invariant**: `GeneratorJSONPath::getNextItem` calls `visitor.apply(current)` for the visitor prefix `[0, current_visitor)` outside the `visit()` guards. This is sound because the prefix chain is a deterministic replay: each prefix visitor's `apply` was previously validated by its own `visit` (type checks `isArray()`/`isObject()`, bounds checks `current_index < size()`) against the identical element the replay reproduces. All `value_unsafe()` dereferences (`Array::operator[]`, `getArray()`, `getObject()`) are covered by this invariant plus explicit type checks in `apply` where reachable. **No finding**; fragility note: a future visitor whose `visit` returns `Ok` for a type its `apply` mishandles would break the invariant silently — the pattern relies on cross-visitor discipline rather than local guards.
4. `Array::operator[]` uses `chassert(index < size())` + simdjson's bounds-checked `at()` — safe under the invariant; `MemberAccess::apply`'s `getObject()` dereference is guarded by the invariant (`visit` checked `isObject()` for the same element).
5. `Object::operator[]` (index access) walks with an iterator, `chassert`-guarded, used only by `Tuple`-extraction helpers.
6. All JSON output escaping (`SimdJSONBasicFormatter::string`) escapes control bytes, quotes and backslashes — no output-side injection into embedded HTML/XML contexts from JSON strings.

### `T07.1` — `Native` column encoders/decoders (done, sessions 3 + 18)

Session 3 (recorded under `T01.4`) verified the block/column framing: dimensions capped before allocation, no reserve-from-declared-rows (`rows_to_reserve = min(rows, DEFAULT_INSERT_BLOCK_SIZE)`), type-name parse depth capped, `String` and `Array` size caps with exception-path rollback, end-of-block consistency checks.

Completion (session 18) — the remaining serializations reachable from `NativeReader::read`. Read: `src/DataTypes/Serializations/SerializationLowCardinality.cpp` (full), `src/Columns/ColumnLowCardinality.cpp` (`checkIndexesAreLimited` 403–420, `insertRangeFromDictionaryEncodedColumn` 437–444), `src/DataTypes/Serializations/SerializationNullable.cpp` (228–330), `src/DataTypes/Serializations/SerializationFixedString.cpp` (108–142), `src/DataTypes/Serializations/SerializationMap.cpp` (`deserializeBinaryBulkStatePrefix` 951–996, `deserializeBucketsInfoStatePrefix` 892–935, `deserializeBinaryBulkWithMultipleStreams` 1425–1500), `src/DataTypes/DataTypeMap.cpp` (`doGetSerialization` 122–143), `src/Storages/MergeTree/MergeTreeSettings.cpp` (534–570), `src/DataTypes/Serializations/SerializationVariant.cpp` (`checkDiscriminatorValue` 41–50, `deserializeBinaryBulkWithMultipleStreams` 555–650, `deserializeCompactDiscriminators` 710–772), `src/DataTypes/Serializations/SerializationDynamic.cpp` (`reserveOrThrowTooManyTypes` 63–67, structure prefix 405–500), `src/Formats/NativeReader.cpp` (175–200, 355–375).

Verified:

1. **`LowCardinality`**: dictionary keys are never allocated from the wire-declared count — `deserializeDictionaryKeys` reads in `DEFAULT_BLOCK_SIZE` batches and throws `CANNOT_READ_ALL_DATA` on a short stream; the keys serialization version and the index type are validated (`checkVersion`, `checkType`); granule `num_pending_rows` is consumed as `min(limit, num_pending_rows)`; and every index value is bounds-checked against the dictionary size on **all three** read branches (`checkIndexesAreLimited` directly and via `insertRangeFromDictionaryEncodedColumn`, `INCORRECT_DATA` otherwise).
2. **`Nullable`**: no wire-declared sizes at all (null map is a fixed 1 byte/row UInt8 read); nested/null-map size consistency is enforced after deserialization (`INCORRECT_DATA` for native); the no-null-map optimization keeps explicit row accounting.
3. **`FixedString`**: the column grows in steps of at most `MAX_STRINGS_SIZE` bytes regardless of `limit`, with an overflow-checked resize (`__builtin_add_overflow` → `TOO_LARGE_STRING_SIZE`), alignment check on short reads (`read_bytes % n != 0` → `CANNOT_READ_ALL_DATA`), and graceful end-of-stream truncation — the top-level `column.size() != rows` check in `NativeReader` still applies.
4. **`Map`**: the BASIC on-wire serialization delegates to the nested `Array(Tuple(K, V))` (offsets under the session-3 `Array` discipline). The bucketed serialization is chosen by the reader, never read from the input: `SerializationMap`'s version comes from the table's `map_serialization_version` MergeTree setting (default `basic`), and `NativeReader` always uses `getDefaultSerialization()`. The un-capped wire `buckets` count in `deserializeBucketsInfoStatePrefix` is therefore reachable only when reading server-written MergeTree parts, where the bucket count was written clamped to `[1, max_buckets_in_map]` (default 32) and the stream is covered by part checksums. Per-bucket row counts are cross-checked (`checkBucketsHaveSameNumberOfRows`).
5. **`Variant`**: discriminator values are bounds-checked against the variant count on every path — BASIC bulk, compact granules (both per-value check and the RLE-filled value), and the pending-granule state (`checkDiscriminatorValue`, `INCORRECT_DATA` for native); compact `resize_fill` allocations are bounded by `min(limit, remaining_rows_in_granule)`; exact-count checks throw `CANNOT_READ_ALL_DATA`.
6. **`Dynamic`**: structure-prefix type lists are capped — `reserveOrThrowTooManyTypes` reserves at most `DEFAULT_NATIVE_BINARY_MAX_NUM_COLUMNS`, `num_dynamic_types` is checked against `MAX_DYNAMIC_TYPES_LIMIT` *before* a `+ 1` that would wrap a corrupted `SIZE_MAX` (explicit comment), `Nothing` types and duplicates are rejected, type names go through the parse-depth-capped factory or `decodeDataType` with `max_binary_type_complexity`.
7. **`Enum` note**: binary deserialization stores the underlying integer without range validation against the enum entries (a value absent from `Enum8('a'=1)` round-trips as a number); text serialization of such a value throws `BAD_VALUE`. Known `Native`-format tolerance, no memory unsafety (the column is a plain `Int8/Int16` vector; lookups are linear searches that throw when not found). Not a finding.
8. Numbers/`Date*`/`DateTime*`/`UUID`/`Decimal*`/`Bool`/`IPv4/6`/`Tuple` are fixed-size POD reads (or ordered nested delegation with the same `limit`) — no wire-declared sizes on these paths. Aggregate-state columns are `T07.2`.

No finding — the cap-then-allocate discipline holds across the serialization families on the `Native` path.

### `T07.9` — Fuzzer coverage matrix (done, sessions 6 + 18)

Verified: 74 fuzzer targets with `.options` under `tests/fuzz/`, run by `ci/workflows/nightly_fuzzers.py` and `weekly_fuzzers_corpus.py` (verified in session 1 inventory). The generic `format_fuzzer` (`src/Formats/fuzzers/format_fuzzer.cpp`) pins one format per target via `FORMAT_NAME`; `tests/fuzz/seeds/sources.json` seeds format-pinned targets (`parquet_format_fuzzer`, `orc_format_fuzzer`, `avro_format_fuzzer`, `arrow_format_fuzzer`, `vortex_format_fuzzer`) from the repo corpus, `apache/parquet-testing` (pinned revision, including `bad_data` and encrypted Parquet), OSS-Fuzz corpora, and generated seeds. Coverage includes: all wire-protocol entry points (`http_request`, `mysql_handshake`/`mysql_protocol`, `postgresql_startup`/`postgres_protocol`, `tcp_query_packet`, `native_hello`/`native_reader`/`native_client`), codecs (`codec_by_method`, per-codec decompress fuzzers), serializations (`column_variant`, `serialization_dynamic/lowcardinality/variant`, `data_type_deserialization`), aggregate states (`aggregate_function_state_deserialization_fuzzer`), file formats (Parquet variant, BSON, protobuf wire, capnp schema), engine metadata (`mergetree_part`, `mergetree_checksum`, `skip_index_granule`), and infrastructure (`keeper_request`, `keeper_snapshot_changelog`, `replication_log`, `kafka_*`, `iceberg_*`, `mongodb_reply`, `oracle_*`, `mssql_*`, `pulsar_frame`, `hdfs_rpc`, `wasm`, `xml_parser`, `zip_archive_reader`, `archives`, `optimized_regexp`, `regexp_jit_differential`, `lexer`, `create_parser`, `select_parser`, `codegen_select`, `query_plan_deserialize`, `password_check`).

Gaps identified so far:

1. `PostgreSQLQuoting::convertPostgreSQLQuoting` — no target (see `T03.4`).
2. `MySQLPacketPayloadReadBuffer` chain reassembly and `MySQLBinaryRowInputFormat` (parameters) — only the handshake and protocol fuzzers cover MySQL framing; consider a `mysql_query_packet`-style target (native `tcp_query_packet` exists; the MySQL one does not).
3. No `DWARF` target (`src/Common/Dwarf.cpp` is reachable through the `DWARF` input format/table function over user-readable files; all reads are `SAFE_CHECK`-bounded — session 12 — but it is the only un-fuzzed parser left; also relevant for the ULEB varint-length nit recorded in `T07.8`).

Status `partial` — the matrix is recorded; the remaining work is confirming the nightly job actually runs all 74 targets (config inspection) and adding gap targets during the fuzzer-build phase.

Completion (session 18) — nightly execution confirmed. Read: `ci/workflows/nightly_fuzzers.py`, `ci/defs/job_configs.py` (`libfuzzer_jobs` 2674–2717), `ci/jobs/libfuzzer_test_check.py` (`add_single_binary_fuzzers` 64–72, `add_format_fuzzer_instances` 75–84, `add_codec_fuzzer_instances` 87–97, `list_fuzzers`/`select_shard` 207–226).

Verified: the nightly `libFuzzer tests` job is two parameterized shards (`1/2`, `2/2`) of `libfuzzer_test_check.py` with a 5.5 h timeout (5 h fuzzing per target) and the ARM fuzzers artifact + corpus as inputs. Target discovery is complete by construction: every `*_fuzzer` executable in the artifact is enumerated (`list_fuzzers`), including the single-binary targets from `clickhouse-fuzzers.list`, the format-pinned `<format>_format_fuzzer` instances (Parquet/ORC/Avro/Arrow/Vortex, synthesized with per-target `.options` setting `FORMAT_NAME`) and the codec-pinned `<codec>_decompress_fuzzer` instances (zxc/pco_codec/gdeflate/quantized). `select_shard` is a deterministic greedy weighted bin-packing (`TARGET_WEIGHTS`: only `clickhouse_fuzzer` weighs 2) over the full set — order-independent, so both shards agree on the assignment and **every target lands in exactly one shard**; both shards run nightly, so no target is skipped. Each shard uploads only its own targets' corpora (no write conflicts); `libfuzzer_notify.py` alerts on new failures and on a shard that fuzzed nothing. `.options` files (74 in `tests/fuzz/`) configure targets; an executable without `.options` still runs. The three gap targets (PostgreSQLQuoting, a MySQL query-packet target, DWARF) remain engineering follow-ups for the fuzzer-build phase — recorded above as the matrix's gaps, not open review questions.

### `T07.2` — Aggregate state deserialization (done, sessions 7 + 18)

Read: `src/Columns/ColumnAggregateFunction.cpp` (`deserializeAndInsertFromArena`, `insertFrom`, ownership/arena model), `src/AggregateFunctions/AggregateFunctionUniq.h` (deserialize), `src/Common/HashTable/HashTable.h` (`Reader::next`), `src/AggregateFunctions/QuantileTiming.h` (all variants), `src/AggregateFunctions/AggregateFunctionQuantile.h` (`insertResultInto`, `returns_float`), `src/AggregateFunctions/AggregateFunctionQuantileTiming.cpp` (registrations).

Verified facts:

1. **Dispatch and versioning**: states deserialize through `func->deserialize(place, buf, version, arena)`; the wire `version` is checked/relabeled at the `Native` reader level (`setVersionToAggregateFunctions`, `haveSameAggregateStateVersions` — session 3) and mismatched state versions are relabeled to the header's type rather than misparsed.
2. **Hash-set states grow incrementally**: `HashTable::Reader` reads a varuint size then one cell per `next()` — the declared count never drives an up-front allocation.
3. **`QuantileTiming` states are bounds-checked on read**: the tiny variant caps `new_count` at `TINY_MAX_ELEMS` (31) before `readArrayLittleEndian`; the large variant validates `count` against `SMALL_THRESHOLD + BIG_SIZE` and each index against `BIG_SIZE` with `INCORRECT_DATA`.
4. **Empty-state reads are guarded where reachable**: the raw `QuantileTimingTiny::get(level)` has an OOB-looking `elems[count - 1]` for `count == 0`, but every registered function (`quantileTiming`, `quantilesTiming`, weighted variants — all `FloatReturnType = Float32`, `returns_float = true`) goes through `getFloat`/`getManyFloat`, which return NaN for empty states (`tiny.count ? get(...) : NaN`); the union layout reuses the `count` field as the emptiness oracle across kinds (documented). The unguarded `get`/`getMany` are internal helpers only, called under the count guard.
5. Deep byte-level coverage of all ~100 aggregate state decoders is delegated to `aggregate_function_state_deserialization_fuzzer` (verified target, `T07.9`); the remaining manual work for `T07.2` is spot-checking the other complexity hot spots (`groupArray`, `groupUniqArray` state reads, `quantileTDigest`, `sumMap`).

Completion (session 18) — the four named hot spots, by source review. Read: `src/AggregateFunctions/AggregateFunctionGroupArray.cpp` (`checkArraySize` 313–317, both `deserialize` implementations 350–391, 773–804), `src/AggregateFunctions/AggregateFunctionGroupUniqArray.cpp` (140–146, 291–304), `src/Common/HashTable/HashTable.h` (`read` 1824–1848), `src/AggregateFunctions/QuantileTDigest.h` (86–94, 132, 346–380), `src/AggregateFunctions/AggregateFunctionSumMap.cpp` (`deserialize` 362–420).

- `groupArray` (both stored variants): wire `size`/`elems` checked against `max_elems` *before* `resize_exact` (`TOO_LARGE_ARRAY_SIZE`); bulk reads via `readStrict` (short stream throws); the `last`/RNG variants cross-check `value.size() == min(max_elems, total_values)` after reading (`INCORRECT_DATA`).
- `groupUniqArray`: the 8-bit-type variant hard-caps the wire size at 256 (the domain size); the generic variant goes through `HashTable::read` — wire `new_size` capped at 100 000 000 000 (`TOO_LARGE_ARRAY_SIZE` — an overflow guard; the real bound is the memory tracker over the pre-sized allocation), cells then read one at a time with exception-safe destruction of what was read.
- `quantileTDigest`: centroids capped by an explicit security constant `max_centroids_deserialize = 65536`, documented as such ("This is security parameter, preventing allocation of too much centroids in deserialize"); `readStrict`; per-centroid validity enforced after reading (`count <= 0` or NaN → `CANNOT_PARSE_INPUT_ASSERTION_FAILED`, guarding `compress()`).
- `sumMap`: the wire `size` never sizes an allocation — the loop reads one key/value pair at a time into `merged_maps`, so growth is bounded by the input length and the memory tracker; the serialization version is validated (`BAD_ARGUMENTS` on unknown); Bool/Decimal field normalization matches what `add` stores.

No finding — check-before-allocate or stream-bounded-accumulate in all four. With the session-7 record (ownership/arena model, `Uniq`, `QuantileTiming`, `HashTable::Reader::next`), the manual audit of the aggregate-state deserialization hot spots is complete; byte-level fuzzing of the full decoder population remains covered by `aggregate_function_state_deserialization_fuzzer` (`T07.9`).

### `T07.3` — Codec dispatch and parameters (done, sessions 3 + 7)

Read: `src/Compression/CompressionFactory.cpp` (`get(uint8_t)`, `checkMethodByteIsNotGated`, gate tier lookup), `src/Compression/CompressionFactory.h`, plus session 3's `CompressedReadBufferBase.cpp` record.

Verified facts:

1. **The wire carries only a method byte**: `CompressionCodecFactory::get(uint8_t byte_code)` maps the 1-byte family code to a registered codec, `UNKNOWN_CODEC` otherwise; the header comment is explicit — "Get codec by method byte (no params available)". Codec *parameters* (e.g. `Delta(2)` levels) live in column DDL, not in compressed blocks, so a data sender cannot pick parameters.
2. **Experimental codecs are gated on the receive path**: `checkMethodByteIsNotGated` rejects codec families whose `enable_<family>_codec` setting is not enabled when data is received "from a client or another server" (`refuse_gated_codecs` in `readCompressedData`, session 3), with an opt-in `allow_experimental_codecs_in_received_data` escape hatch. This limits the decompression attack surface to codecs enabled by the operator.
3. Compressed/decompressed sizes are hard-capped (512 MiB / 256 MiB, session 3) and buffers grow with arriving bytes; every codec family has a dedicated decompress fuzzer plus the dispatch-level `codec_by_method_fuzzer` (`T07.9`).

No finding.

### `T07.4` — `CapnProto`/`Protobuf` schema loading and decoding (done, session 8)

Read: `src/Formats/CapnProtoSchema.cpp` (`appendCapnProtoTypeName` — depth-capped name construction, `checkStackSize`), `src/Formats/CapnProtoSchemaCompiler.cpp` (own schema interpreter — `compile`, `resolvePath`, `tryLoadFile`, `checkNames`/`checkSchemaStackSize`, `max_schema_nesting_depth` at lines 501–812), `src/Formats/FormatSchemaInfo.cpp` (`processSchemaFile` — server-side path policy, `verifySchemaFileName`), `src/Formats/FormatSchemaInfo.h` (cache, `format_schema_source`), `src/Formats/ProtobufSchemas.cpp` (`ImporterWithSourceTree` — protobuf library `DiskSourceTree` mapped to the schema directory), `src/Formats/ProtobufReader.cpp` (`readFieldNumber`, `readString`, `readStringAndAppend`).

Verified facts:

1. **Schema path policy (server)**: absolute paths in `format_schema` are prohibited (`BAD_ARGUMENTS`); relative paths that escape `format_schema_path` are rejected via `pathStartsWith` (`processSchemaFile`, `FormatSchemaInfo.cpp`). `clickhouse-local` (non-server) is exempt — appropriate for a local tool. `format_schema_source` executes the schema-providing query in the user's own context (no elevation), with content stored under a hash-named `__cache__` bounded by `format_schema_cache_max_entries`.
2. **Cap'n Proto schema interpreter is path-traversal-contained**: `resolvePath` lexically normalizes components (empty and `.` skipped, `..` pops; popping past the accumulated stack fails the resolution), and the result is always joined to `schema_directory` — an `import "../../x.capnp"` cannot escape the schema root; escaping would require a symlink inside the operator-controlled directory. Recursion is guarded (`checkSchemaStackSize` on every nested `addNode`/`checkNames`), type nesting is capped (`max_schema_nesting_depth`), and type-name construction is size-capped (`max_type_name_size = 1000`, stopping mid-name) with an explicit comment about recursive generic types.
3. **Protobuf schemas** go through the protobuf library's own `DiskSourceTree` mapped to the schema directory (two roots: the schema dir and the bundled `google/protobuf` includes); parse errors are converted to ClickHouse exceptions with position info. (The library's own import handling is thus constrained to the same roots.)
4. **`ProtobufReader` wire walking**: wire types are validated (0–5, else `throwUnknownFormat`), field-number keys are 32-bit-checked, `LENGTH_DELIMITED` lengths are bounded by `addLengthToCursor` against the enclosing field/message end (an attacker-declared length cannot overrun its container), strings grow in bounded chunks as bytes arrive (`max_string_chunk_size`), unknown fields are consumed within their framing, and the deprecated `GROUP_START`/`GROUP_END` pairing is validated (`current_message_end` tracking).
5. Both schema parsers and the protobuf wire reader have dedicated fuzzers (`capnp_schema_fuzzer`, `protobuf_schema_fuzzer`, `protobuf_wire_fuzzer` — `T07.9`).

No finding.

### `T07.7` — CSV/TSV/Values/text family (done, sessions 9 + 13)

Read: `src/Processors/Formats/Impl/ValuesBlockInputFormat.cpp` (tokenization at 220–260, row parsing at 930–960), `src/IO/ReadHelpers.cpp` (`readCSVField` at 1261, `readCSVWithTwoPossibleDelimitersImpl` at 1267–1321).

Verified facts:

1. **`Values` rows are parsed as SQL expressions under the standard parser limits**: the format runs the real `ParserExpression` (fast literal path + slow SQL path with per-row template dedup) with `max_parser_depth` and `max_parser_backtracks` applied to the token iterator — recursion is bounded. Expression evaluation per value is the documented behavior of the format (a `VALUES` row can be an arbitrary expression, evaluated with the user's own rights — no elevation).
2. **CSV state machine**: fields are appended as bytes arrive — there are no wire-declared sizes in CSV/TSV, so allocation is bounded by bytes actually received and by the memory tracker; quote handling (`readCSVStringInto`), delimiter handling and the two-delimiter variant (`readCSVWithTwoPossibleDelimitersImpl`, used by `HiveText`-style formats) are EOF-checked with exceptions, delimiters validated non-empty.
3. **TSV backslash escapes** (session 13): the escape parser is a fixed-size state machine — backslash plus one character, or `\x` plus exactly two hex digits with an EOF-checked `buf.read` (`ReadHelpers.cpp:482–530`); every branch either consumes a bounded number of bytes or errors, and non-escape backslashes are preserved with an allow-list. `readEscapedStringIntoImpl` appends to the string as bytes arrive (no declared sizes).
4. **TSKV/`Quoted` bracket fields** (session 13): `readQuotedFieldInBracketsInto` (`ReadHelpers.cpp:2538–2586`) is a fully **iterative** balance-counting state machine — nesting `[...]`, `(...)`, `{...}` is handled with a `balance` counter, not recursion; quoted strings inside are delegated to `readQuotedStringFieldInto`; EOF leaves `balance != 0` → exception/false. `readQuotedFieldInto` (2588–2665) dispatches literals (`NULL`/`NaN`/`true`/`false`/numbers) with exact-length `assertStringCaseInsensitive` checks and a non-throwing float tokenizer that consumes only what it recognizes.
5. The whole family is covered by `format_fuzzer` instances in the nightly matrix. No finding.

### `T07.5` — Binary formats: Avro / BSON / MsgPack / ORC / Arrow (done, session 10)

Read: `src/Processors/Formats/Impl/BSONEachRowRowInputFormat.cpp` (1 461 lines — `readBSONSize`, `readAndInsertStringImpl`, document/array/tuple readers, `ignoreBSONBytes`, `skipRow`), `src/Formats/BSONTypes.cpp`, `src/Processors/Formats/Impl/MsgPackRowInputFormat.cpp` (msgpack-c library parser at 553–570), `src/Processors/Formats/Impl/AvroRowInputFormat.cpp` (segmentation engine 1 900–2 070), `contrib/avro/lang/c++/impl/DataFile.cc` (`readDataBlock`, `checkObjectCountFitsPayload`, `MinEncodedBytesWalker`, `makeSchema`), `src/Processors/Formats/Impl/AvroRowInputFormat.h:31` (`MAX_AVRO_SCHEMA_DEPTH = 256`), `src/Processors/Formats/Impl/ORC/` (own implementation, 10 118 lines — `Reader.cpp` `readTail`/`readStripeFooter`/`getStripeRanges`, `Compression.cpp`, `Stream.cpp` `nextChunk`), `src/Processors/Formats/Impl/ArrowIPC/MessageReader.cpp` (own IPC framing).

Verified facts:

1. **BSON** (finding **F-008**): document/array/tuple loops bound progress by the declared document size with `in->count()` accounting and `nestedNameMaxSize` (a declared sub-document cannot run past its container); `skipRow`/`ignoreBSONBytes` validate remaining bytes. However, string/binary fields resize the column character buffer by the wire-declared `int32` size (≤4 GiB) before the bytes arrive (`readAndInsertStringImpl`), with exception-safe rollback and memory tracking but no per-format size-cap setting — same CWE-770 class as F-002, recorded as F-008 (Low).
2. **MsgPack**: parsed by the msgpack-c library (`Parser::execute` over the in-buffer window) — typed lengths are validated by the library in place; per-value reads go through ClickHouse columns after the object is materialized in the library's zone. (`msgpack_fuzzer` covers the surface.)
3. **Avro**: the parallel segmentation engine grows segment memory in 1 MiB steps (`AVRO_SEGMENT_COPY_STEP`) with an explicit hardening comment, rejecting negative counts and validating sync markers between steps. The contrib avro library is ClickHouse-patched: negative object/byte counts rejected in `readDataBlock`; `checkObjectCountFitsPayload` uses division (no overflow) to reject a declared object count that cannot fit the payload; `MinEncodedBytesWalker` computes the per-record minimum iteratively (memoised, cycle-safe) rather than recursively. The embedded file schema (attacker-controlled JSON) is compiled with `MAX_AVRO_SCHEMA_DEPTH = 256`, enforced by `compileJsonSchema`; the same depth is passed by the Iceberg Avro deserializer.
4. **ORC**: the own reader validates everything — postscript length is one byte, compression block size must be in (0, 1 GiB], footer+metadata+postscript lengths are `__builtin_add_overflow`-checked against the file size, stripe offset/lengths are summed with `common::addOverflow` and checked against the file size (per-stripe, before any data read), stripe count capped at `INT32_MAX`, row count summed with overflow checks. Decompression never trusts the wire: chunk capacity is `min(block_size, maxDecompressedSize(...))` where the bound is derived from the codec's theoretical maximum ratio (`src_size × 22` Snappy, `× 32768` zstd, `× 1032` zlib, `× 256` LZ4/LZO) and `decompressChunk` enforces `dst_capacity`. Encrypted ORC and BROTLI rejected as unimplemented.
5. **ArrowIPC**: the own `MessageReader` rejects a metadata length above 256 MiB (`MAX_REASONABLE_METADATA_LENGTH`) before allocating, validates the FlatBuffer metadata with the `flatbuffers::Verifier`, checks record-batch buffer spans (`offset + length`) with overflow-safe arithmetic against the message body length, and enforces 8-byte vector alignment. (Legacy file-footers cross-checked via `expected_metadata_length`.)
6. All five surfaces have dedicated fuzzers in the nightly matrix (`bson_fuzzer`, `msgpack_fuzzer`, `avro_fuzzer`, `orc_fuzzer`, `arrow_fuzzer` — `T07.9`).

One finding: **F-008**.

### `T07.10` — Format-level `max_` settings audit (done, session 11)

Read: `src/Core/FormatFactorySettings.h` (140 `input_/output_format` `DECLARE`s), `src/DataTypes/Serializations/SerializationString.cpp:37–54` (`checkStringSize`), `src/DataTypes/Serializations/SerializationString.h:27` (`MAX_STRING_SIZE = 16 GiB`), `src/IO/ReadHelpers.cpp:1525–1540` (JSON object-size cap), `:1983–1990` (JSON depth cap), plus the per-family records from sessions 3–10.

Verified caps map (parse paths that trust wire-declared sizes, per family):

1. **`RowBinary` family**: dual enforcement — the user-facing `format_binary_max_string_size` (default 1 GiB, settable to 0 to disable) *and* the hard always-on `MAX_STRING_SIZE = 16 GiB`; arrays via `format_binary_max_array_size` (1 GiB); nested type structures via `format_binary_max_object_size` (100 000) and `input_format_binary_max_type_complexity` (1 000).
2. **JSON family**: `input_format_json_max_depth` (1 000, `TOO_DEEP_RECURSION` on the key path) and `input_format_json_max_object_size` (512 MiB, checked while streaming the object into the buffer).
3. **`Native`/TCP**: 1M columns / 1G rows (`Core/Defines.h:184,193`, session 3), per-string 16 GiB, codec 512/256 MiB caps (session 3), query text 1 GiB (`F-005`).
4. **Text family**: no wire-declared sizes (fields bounded by received bytes + memory tracker, session 9); `Values` under `max_parser_depth`/`max_parser_backtracks`.
5. **Avro / ORC / ArrowIPC**: structural hardcoded caps — schema depth 256, ratio-derived decompression bounds, 256 MiB IPC metadata cap, overflow-checked footer/stripe arithmetic (session 10).
6. **`CapnProto`/`Protobuf`**: schema nesting capped; wire walking container-bounded (session 8).
7. **Schema inference**: `input_format_max_rows_to_read_for_schema_inference` (25 000) / `..._bytes_...` (32 MiB) — caps apply to format probing itself.
8. **Freeform**: `input_format_freeform_max_search_steps` (4 096).
9. **`MySQL`**: 64 KiB pre-auth message cap, 16 MiB packet chains (session 4); **`PostgreSQL`**: 10 KB pre-auth cap (session 4); **gRPC/ArrowFlight**: no cap (F-007).
10. **BSON**: no size-cap setting for string/binary fields — the sole gap, recorded as F-008.

Conclusion: every family that trusts wire-declared sizes has a bound except `BSONEachRow` strings (F-008); families without declared sizes rely on the memory tracker, which is the intended design.

### `T07.8` — Excel/GeoJSON/DWARF/Form/Freeform (done, session 12)

Read: `src/Processors/Formats/Impl/XLSXReader.cpp`, `src/Processors/Formats/Impl/XMLPullParser.cpp` (435 lines), `src/IO/Archives/ZipArchiveReader.cpp`, `src/IO/Archives/ZipCompression.cpp`, `src/Common/Dwarf.cpp` (2 317 lines), `src/Processors/Formats/Impl/FormRowInputFormat.cpp`, `src/Processors/Formats/Impl/FreeformRowInputFormat.cpp`, `src/Processors/Formats/Impl/GeoJSONRowInputFormat.cpp`.

Verified facts:

1. **XLSX/Excel**: parsed by a hand-written non-validating `XMLPullParser` that recognises only the 5 predefined entities plus numeric character references (with a length guard, `throwUnexpected("too long entity reference")`) — there is no DTD, so XXE and billion-laughs entity expansion are structurally impossible. CDATA and comments handled in-stream. ZIP container handling strictly enforces each entry's declared `uncompressed_size` (`throwWrongSize` on overrun, end-of-entry checksum verified before the last byte is handed out, `METHOD_STORE` cross-checked); decompression streams chunk-by-chunk so memory grows with delivered bytes.
2. **GeoJSON**: uses the standard JSON helpers with `checkJSONNestingDepth` (`input_format_json_max_depth`, session 6) and `format_geojson_validate_geometry` for degenerate rings.
3. **DWARF**: every read in `src/Common/Dwarf.cpp` is `SAFE_CHECK`-bounded against the section size (`read<N>`, `readULEB`, `readBytes` — `len <= sp.size()` before any use). Two hardening nits: (a) `readULEB` accepts arbitrarily long varint byte sequences, so a shift of ≥ 64 bits is formally UB in `<< shift` (not memory-unsafe: the masked shift just produces a garbage value; would be flagged by a UBSan fuzzer); (b) there is no DWARF fuzzer target (noted in `T07.9` below).
4. **Form**: reads URL-encoded key/value pairs with `readStringUntilAmpersand`/`readStringUntilEquals` — bounded by the received body, no declared sizes.
5. **Freeform**: the regex-per-position search is step-capped (`input_format_freeform_max_search_steps`, default 4 096, throws past it) — the only format whose parse loop is inherently unbounded otherwise.

No finding (nits (a)/(b) are hardening notes, not exploitable conditions).

---

## WS-04 — Authentication and session management {#ws-04-record}

| Task | Status | Evidence | Findings |
|---|---|---|---|
| `T04.1` local password schemes and nonce exchange | done | session 19 | — (2 posture notes) |
| `T04.2` LDAP configuration handling and filter construction | done | session 19 | — |
| `T04.3` Kerberos `GSSAcceptor` | done | session 19 | — (3 posture notes) |
| `T04.4` external HTTP authenticator (`HTTPAuthClient`) | done | session 19 | — |
| `T04.5` HTTP auth on the HTTP interface and JWT | done | session 19 | — (Cloud-only for JWT) |
| `T04.6` HTTP credentials cache and URL-engine auth forwarding | done | session 19 | — (3 posture notes) |
| `T04.7` unauthenticated request cost and enumeration | done | session 19 | — (3 posture notes) |

### `T04.1` — Local password schemes and nonce exchange (done, session 19)

Read: `src/Access/Authentication.cpp` (547 lines, in full), `src/Access/AuthenticationData.cpp` (salt/hash storage, `Util` hash helpers, `setPassword*`/`setSalt`, bcrypt governance), `src/Access/AuthenticationData.h` (`Digest` = `std::vector<uint8_t, NoDumpAllocator>`), `src/Common/StringUtils.h` (`constantTimeEquals` 285–312), `src/Access/Common/OneTimePassword.cpp` (TOTP, 225–253), `src/Access/OneTimePasswordUsageTracker.cpp`, `src/Access/Credentials.cpp`, `src/Access/IAccessStorage.cpp` (`authenticateImpl` 660–800), `src/Access/AccessControl.cpp` (`setBcryptWorkfactor`/`setMaxBcryptWorkfactor` 1178–1195), `src/Access/fuzzers/password_check_fuzzer.cpp`, `src/Server/TCPHandler.cpp` (`receiveHello` 2310–2540, `sendHello` 2542+, interserver auth 2887–2943), `src/Client/Connection.cpp` (595–630).

Verified:

1. **Scheme storage** (`AuthenticationData`): `PLAINTEXT_PASSWORD` stores the raw bytes (`stringToDigest` is a plain copy — no truncation or zero-padding at any length); `SHA256_PASSWORD` requires exactly 32 bytes (validated); `SCRAM_SHA256_PASSWORD` stores PBKDF2-HMAC-SHA256(password, base64-decoded salt, 4 096 iterations); `DOUBLE_SHA1_PASSWORD` requires 20 bytes; `BCRYPT_PASSWORD` requires 59/60 bytes or the legacy zero-padded 64-byte form, validated with `Bcrypt::isValidHash`, and its embedded work factor is checked against `max_bcrypt_workfactor` at creation; `NO_PASSWORD`, `LDAP`, `KERBEROS`, `SSL_CERTIFICATE`, `SSH_KEY`, `HTTP`, `JWT`, `NO_AUTHENTICATION` store no password (attempts to set one throw `LOGICAL_ERROR`). `getPassword()` returns bytes only for `PLAINTEXT_PASSWORD`, and `Digest` uses `NoDumpAllocator` so hashes never appear in dumps. `setSalt` accepts any length for `SHA256_PASSWORD`/`SCRAM_SHA256_PASSWORD` — the salt is only ever fed to fixed-crypto (SHA256 concat / PBKDF2), so no memory-safety concern.
2. **Native TCP exchange — there is no password scrambling in the modern native protocol**: the client sends `user` + the password in plaintext (`Connection.cpp:608–624`), confidentiality relies on TLS (`tcp_port_secure`), and the server hashes it server-side. This is the documented design; `DBMS_SALT_LENGTH` from the plan no longer exists. The handshake instead has three marked flows: (a) **interserver** — `user == interserver marker` + empty password, requires an SSL build, a protocol revision ≥ `DBMS_MIN_REVISION_WITH_INTERSERVER_SECRET_V2`, a configured cluster with a non-empty `<secret>` (unknown cluster and missing secret are indistinguishable to the unauthenticated peer), then an HMAC over `salt || nonce || query || query_id`; the server `nonce` is a `thread_local_rng` `UInt64` and the client supplies the salt (T11.1 covers the trust model); (b) **SSH key** — `ssh:` user marker + empty password → a 32-byte `RAND_bytes` challenge, signature over a canonical string (revision + default database + username + challenge), signature read capped; (c) **JWT** marker (T04.5). TLS peer-certificate authentication runs first and falls back to password only on `AUTHENTICATION_FAILED`.
3. **Empty user name** → `default_session_user` substitution; the `user_substituted_by_default` flag guarantees such a connection can never be treated as interserver/SSH-marked even if the configured default session user is (mis)set to a marker value; a configured-to-be-empty default rejects the connection with a `session_log` failure entry. `users_to_ignore_early_memory_limit_check` controls a pre-auth memory check.
4. **Constant-time comparisons**: `constantTimeEquals` is a `volatile`-read XOR-accumulating loop — position-independent runtime for equal lengths, with the length treated as public (documented, `CRYPTO_memcmp` semantics). Used for the plaintext-password check and for TOTP codes. Digest comparisons (`SHA256_PASSWORD`, `SCRAM_SHA256_PASSWORD`, `DOUBLE_SHA1_PASSWORD` local checks, the MySQL native41 check, and the SCRAM client-proof check) use `operator==`/early-exit loops — memcmp-style, early-exit on first mismatch. Exploiting the timing would require preimages of the stored digests matching a growing prefix (2^(8k) work per recovered byte), and even full recovery of a stored digest does not produce a valid login (the schemes are one-way). Recorded as a hardening inconsistency (the codebase's own `constantTimeEquals` is not applied uniformly), not a finding.
5. **MySQL native41 compat** (`checkPasswordDoubleSHA1MySQL`): all sizes fixed and checked up front (20/21-byte scramble with the 21st byte `0`, 20-byte response, 20-byte stored hash); standard MySQL semantics.
6. **Server-side SCRAM-SHA-256 exists** (`checkScramSHA256Authentication`, `computeScramSHA256ClientProof` in `Authentication.cpp` — the plan's question "server-side SCRAM verifier?" is resolved): the server recomputes the client proof from the stored PBKDF2 salted password; only `SCRAM_SHA256_PASSWORD` users are eligible (other methods have an empty hash, which must not abort the method loop — explicit comment), and OTP users are rejected so the proof cannot skip the second factor.
7. **One-time password flow**: `password+123456`-style splitting only on the exact shape (trailing `num_digits` numeric, `+` separator, length > num_digits); `NeedSecondFactor` is decided *before* the primary credential is touched (same response and timing for right/wrong passwords — explicit comment); both factors are always evaluated (no timing oracle for which one failed); `consumeOneTimePassword` runs only after the whole authentication succeeds, so failed attempts cannot burn codes; the usage tracker consumes per time step (Keeper-backed, window ±1 step); TOTP verification is constant-time with no early return on the matching window. LDAP/HTTP methods cannot carry an OTP (rejected up front); MySQL native41 and SCRAM proofs cannot carry one either (rejected, forcing the plugin paths that transmit the actual password+OTP).
8. **Multi-method resolution** (`IAccessStorage::authenticateImpl`): first match wins, but with fail-close ambiguity handling — the session grants are the intersection of the grants of **all** locally-verifiable methods that accept the same credential, and `VALID UNTIL` is the earliest of all such methods (an already-expired shadowing method rejects the login); externally-verified methods (`LDAP`/`KERBEROS`/`HTTP`/`JWT`) are excluded from the intersection probe so authentication never performs extra external requests with the same credential (lockout side effects; `GRANTS` on such methods are rejected at creation, so nothing is lost); methods disabled by `allow_no_password`/`allow_plaintext_password` are skipped identically in both loops. A user altered mid-MySQL-handshake is re-checked against the current snapshot (`mysqlNative41CannotVerify`) — a method that Native41 cannot enforce rejects instead of silently dropping out.
9. **bcrypt governance**: the work factor for hashing comes from server config (`bcrypt_workfactor`, default 12, clamped [4, 31]); `max_bcrypt_workfactor` (default 16, itself validated [4, 31]) caps both config and hashes supplied via SQL at creation time; legacy higher-cost hashes still load (`validate=false`). `checkPasswordBcrypt` caches SHA256(password)+hash → bool (LRU, 1 024 entries) — no plaintext stored, no cross-user leakage (hash is in the key), bounded cache-filling. A legacy invalid stored hash throws `AUTHENTICATION_FAILED` (fail-close, same error code as a wrong password).
10. **`AlwaysAllowCredentials` production points** (all trusted-channel): interserver-after-HMAC (`TCPHandler.cpp:2940`, as the propagated `initial_user`), `handler.user`/`metrics` config-defined endpoints (T02.5), and the LDAP external-auth success path. In `authenticateImpl` they never pick up a method's `GRANTS`/`VALID UNTIL` (cleared, with the type preserved for logging).
11. **Fuzzing**: `password_check_fuzzer` (in the nightly set, `T07.9`) is an oracle fuzzer over exactly these paths — bcrypt round-trip/zero-byte/72-byte-truncation semantics, stored-hash validation, and TOTP against an independent RFC 4226/6238 reference implementation.

**Posture notes (not findings):** (a) the native protocol transmits passwords in the clear without TLS — documented design, operator-visibility question only; (b) the memcmp-style digest comparisons of point 4 are a hardening inconsistency with `constantTimeEquals`; (c) interserver mode trusts the peer's `initial_user` over the HMAC-authenticated channel (cluster trust model, `T11.1`).

### `T04.2` — LDAP configuration handling and filter construction (done, session 19)

Read: `src/Access/LDAPClient.cpp` (669 lines, in full), `src/Access/LDAPClient.h` (param defaults), `src/Access/LDAPAccessStorage.cpp` (`authenticateImpl` 558–615, `areLDAPCredentialsValidNoLock` 459–474, config parsing 553–617), `src/Access/ExternalAuthenticators.cpp` (`checkLDAPCredentials` 403–522, server config parsing 74–170), `src/Access/AccessControl.cpp` (`authenticate` catch-all 998–1013).

Verified:

1. **Filter injection — closed**: `escapeForFilter` escapes the RFC 4515 metacharacters (`*`→`\2A`, `(`→`\28`, `)`→`\29`, `\`→`\5C`, NUL→`\00`) and is applied to every substituted value in filter position (`{user_name}`, `{bind_dn}`, `{user_dn}`, `{base_dn}`). `escapeForDN` escapes the DN metacharacters (`,`, `\`, `#`, `+`, `<`, `>`, `;`, `"`, `=`) and is applied to `{user_name}` in DN position. The templates themselves (`base_dn`, `search_filter`) come only from server config (`role_mapping` in `users.xml`/`access_storage` LDAP sections), never from the client. A NUL byte in a username truncates (not injects) a DN-position `c_str()` — the prefix is already DN-escaped, so no separator can be forged.
2. **No search-bind**: authentication always binds *as the user* (template DN `{user_name}` + the supplied password); there is no service-account pre-auth search over attacker-influenced filters. `user_dn_detection` runs only after a successful bind, over the user's own connection; role searches likewise.
3. **Anonymous-bind protection**: empty password → silently `false` (indistinguishable from a wrong password); empty username → `BAD_ARGUMENTS`. The classic LDAP unauthenticated-bind bypass is closed.
4. **TLS defaults are secure**: `enable_tls=YES` (`ldaps://`) by default, `tls_require_cert=DEMAND` by default, STARTTLS supported (`YES_STARTTLS`), client cert/key/CA options, minimum protocol version option, and all values strictly validated (`BAD_ARGUMENTS` on unknown strings). Weakening (`NEVER`/`ALLOW`/`TRY`, `enable_tls=NO`) is explicit operator config.
5. **Referrals**: `follow_referrals` defaults to `false`; unfollowed search references are only logged. Chasing referrals is an explicit operator opt-in.
6. **Verification cache** (`checkLDAPCredentials`): only *successful* verifications are cached; the cache key is a SipHash over the full connection parameters **including the password** plus the role-search parameters — a cache hit therefore requires presenting the exact same password that previously succeeded (no bypass; theoretical collision work is 2^128 against the UInt128 hash). `verification_cooldown` defaults to 0 (cache disabled); expiry, server-removed-mid-check, changed-params-mid-check and newer-check races are all handled by discarding the result. The revocation-lag trade-off is operator-configured and off by default.
7. **`LDAPAccessStorage`**: dynamic in-memory user creation on first successful bind; `isAddressAllowed` enforced for LDAP users; role names prefix-stripped from LDAP group values; failed bind returns user-not-found so later storages can try (the name-collision re-wrap in `MultipleAccessStorage` was recorded in `T02.7`). The `AlwaysAllowCredentials` (interserver) path skips the LDAP bind (acknowledged TODO comment — consistent with the interserver trust model, `T11.1`).
8. **Diagnostics do not leak**: `handleError` embeds the LDAP server's diagnostic message into the exception, but `AccessControl::authenticate`'s catch-all re-wraps every failure into the uniform "password is incorrect, or there is no user with such name" — diagnostics reach only the server log.
9. **Concurrency**: a single process-wide `ldap_global_mutex` serializes all libldap calls (the library is not thread-safe) — concurrent LDAP authentications queue behind each other's network timeouts (operation timeout default 40 s, search 20 s). Availability posture note, bounded by config.

No finding. Posture notes: (6) revocation lag under `verification_cooldown` (operator opt-in, default off); (9) global-mutex serialization.

### `T04.3` — Kerberos `GSSAcceptor` (done, session 19)

Read: `src/Access/GSSAcceptor.cpp` (467 lines, in full), `src/Access/GSSAcceptor.h`, `src/Access/ExternalAuthenticators.cpp` (`checkKerberosCredentials` 525–538, `getKerberosParams`), `src/Server/HTTP/authenticateUserByHTTP.cpp` (full flow 1–460, the SPNEGO path 263–282, 345–370, the `Require` catch blocks 410–436), `src/Access/Authentication.h` (`Require<>` 72–99), `src/Interpreters/Context.cpp` (`makeGSSAcceptorContext`), `docs/concepts/features/security/external-authenticators/kerberos.mdx`; history: commit `d4c1faad3b4` (2024-06-13) which removed the `Require<>` throw sites.

Verified:

1. **Acceptor state machine** (`processToken`): runs under a process-wide `gss_global_mutex` (the GSS-API is not thread-safe); fail-close — *any* exception sets the sticky `is_failed` flag (subsequent `checkKerberosCredentials` returns false) and destroys the context; `GSS_S_CONTINUE_NEEDED` keeps the context for the multi-leg SPNEGO exchange (the credentials object is preserved across HTTP requests via `request_credentials`, so the exchange is per-session).
2. **Completion validation**: when `GSS_S_COMPLETE` — the mechanism is strict-matched against the configured `params.mechanism` (if set); anonymous initiators are rejected (`GSS_C_ANON_FLAG`); both the initiator name and the realm must be non-empty; the realm must match the configured `params.realm` if set; and the GSS context handle is destroyed immediately after completion (no context is retained — ClickHouse never uses GSS wrap/unwrap after the handshake, so there is no message-protection assumption to break).
3. **Realm cross-check at login**: `checkKerberosCredentials` requires Kerberos enabled in server config, a ready non-failed context, and the user's configured realm to match the initiator realm. The cryptographic verification itself is `gss_accept_sec_context` (KDC-mediated); the server never sees a password.
4. **Principal-name mapping** (`PrincipalName`): only the *primary* (first) component of `user/instance@REALM` becomes the ClickHouse user name; instances are dropped. This is documented behavior (`kerberos.mdx`: "The *primary* part of the canonical principal name of the initiator is expected to match the kerberized user name for authentication to succeed"). Effective policy: every KDC principal sharing the primary component in the accepted realm maps to the same ClickHouse user — an operator must treat `user/anything@REALM` as equivalent to `user@REALM`. Posture note, not a finding.
5. **Keytab and credentials**: `krb5_gss_register_acceptor_identity` after a file-existence check (`BAD_ARGUMENTS` otherwise); principal imported as a hostbased service name via `gss_import_name` + `gss_acquire_cred(GSS_C_ACCEPT)`; `realm` and `principal` are mutually exclusive in config. The keytab registration is process-global (one keytab per server — matches the single `<kerberos>` config section).
6. **No channel bindings** (`GSS_C_NO_CHANNEL_BINDINGS`): replay protection relies on the krb5 host-local replay cache — the standard posture for services that do not bind the GSS context to the transport.
7. **HTTP integration**: `Authorization: Negotiate` is decoded with strict base64 (`Poco::BASE64_STRICT`), an empty token is rejected, and all scheme-mixing combinations (config credentials, `X-ClickHouse-*` headers, query parameters, certificates, header) are rejected before any authentication runs. Unknown schemes are rejected (`AUTHENTICATION_FAILED`).
8. **Dead code — the challenge flow**: `Authentication::Require<...>` is *never thrown* in the current tree (the throws were removed in `d4c1faad3b4`, 2024-06-13, the multi-authentication-methods refactor), so the `catch (Require<BasicCredentials>)` and `catch (Require<GSSAcceptorContext>)` blocks in `authenticateUserByHTTP.cpp:410/425` — the only producers of the initial `WWW-Authenticate: Basic`/`Negotiate` challenge — are unreachable. Consequences: Kerberos-over-HTTP requires a preemptive `Negotiate` header, and browsers get a bare 401 with no login prompt for Basic users. This is fail-close (no security weakening); recorded as a code-hygiene/functionality note (the dead catch blocks describe a flow that no longer exists and could mislead future changes).
9. **No GSS timeouts**: no timeout is configured for the acceptor (KDC/network behavior defaults to the krb5 library), and `processToken` holds `gss_global_mutex` for the whole call — a hung KDC hangs all Kerberos authentications process-wide. Availability posture note, same class as the LDAP global mutex.

No finding. Posture notes: (4) principal-mapping granularity (documented); (7) dead challenge code; (8) Kerberos availability under a hung KDC.

### `T04.4` — External HTTP authenticator (done, session 19)

Read: `src/Access/HTTPAuthClient.h` (125 lines, in full), `src/Access/SettingsAuthResponseParser.cpp`/`.h`, `src/Access/ExternalAuthenticators.cpp` (`checkHTTPBasicCredentials` 564–583, `parseHTTPAuthParams` 241–271), `src/IO/HTTPCommon.cpp` (`makeHTTPSession` 56–75, `isRedirect`), `src/Interpreters/Session.cpp` (application of auth-server settings 404–411, 654–655).

Verified:

1. **No SSRF**: the target URI comes only from server config (`<http_authenticators>` sections); the client controls nothing about host, port, path or scheme. Redirects are *not* followed — `SettingsAuthResponseParser::parse` treats any non-200 (including 3xx) as authentication failure, so the Basic credentials (user's password) are never re-sent to a redirect target.
2. **Header forwarding**: only headers named in the server config's `forward_headers` are copied from the incoming request to the auth-server request; a CR, LF or NUL byte in a forwarded value is rejected (`BAD_ARGUMENTS`) — the code documents the exact attack this closes (an injected `Authorization` placed before the authenticator's own). `HTTPBasicCredentials::authenticate` *sets* (replaces) the `Authorization` header, so even a forwarded `Authorization` cannot win.
3. **Username with `:` is rejected** in `checkHTTPBasicCredentials` (RFC 7617 first-colon split — the auth server would check a different user); the password may contain colons (it is the part after the first colon by construction).
4. **Retry loop is bounded**: `max_tries` (default 3) with exponential backoff (50 ms → 1 000 ms default, config-tunable); between attempts `session->reset()` forces a fresh connection — the code documents that a partial response left on the connection must not be parsed as the next attempt's response. Timeouts: connection/receive/send default 1 000 ms each.
5. **Response handling**: only `HTTP 200` authenticates (fail-close on anything else); the JSON body is optional; settings are read from the `settings` object (fixed key); a parse failure skips the settings but keeps the successful login; a settings-conversion failure rejects the whole login (all-or-nothing); `profile` is inserted first so its constraints bind the remaining settings.
6. **Auth-server-provided settings are constrained**: they are applied via `checkSettingsConstraints(..., SettingSource::QUERY)` + `applySettingsChanges` in `Session::makeSessionContext` — the operator's settings profiles/constraints still bind what the auth server may set; unknown setting names throw (login rejected).
7. **Credential forwarding is the feature**: the user's password reaches the configured auth server (BASIC scheme only; `HTTP` methods with other schemes fail in `checkPrimaryCredential`); this is an operator trust decision, like LDAP.

No finding. Posture notes: (7) password forwarding to the auth server by design; (6) the auth server can set session settings within the operator's constraints.

### `T04.5` — HTTP auth on the HTTP interface and JWT (done, session 19)

Read: `src/Server/HTTP/authenticateUserByHTTP.cpp` (1–460, in full — consolidates the session-5 `T02.2` record), `src/Access/AuthenticationData.cpp` (JWT `toAST` 405–410), `src/Parsers/Access/ParserCreateUserQuery.cpp` (JWT rejection 186–187), `src/Access/User.cpp` (reserved user-name markers 30–42), `src/Core/Protocol.h` (68), `src/Client/Connection.cpp` (client-side JWT login 614–618), `src/Interpreters/ClientInfo.cpp` (`have_jwt` read 491–494), `docs/concepts/features/security/external-authenticators/jwt.mdx`, `src/Server/TCPHandler.cpp` (3739, 3802) and the `auth_use_forwarded_address` server-setting docs.

Verified:

1. **HTTP interface auth (full re-read)**: the credential sources are — handler-config credentials (`AlwaysAllowCredentials`, `T02.5`), `X-ClickHouse-User`/`X-ClickHouse-Key` headers (load balancer), `Authorization: Basic`/`Negotiate` (strict base64, empty rejected, unknown schemes rejected), query parameters (documented insecure), TLS client certificates (`X-ClickHouse-SSL-Certificate-Auth: on`, subjects extracted server-side from the *presented* certificate). Every pairwise mixing of sources is rejected (`throwMultipleAuthenticationMethods`) including with config credentials; query parameters take precedence over a remembered `Authorization` header (documented browser rationale) rather than being a smuggling vector; `X-Forwarded-For` influences the authentication address only under `auth_use_forwarded_address` (default `false`, docs carry an explicit spoofing warning — a server enabling it must only be reachable via the trusted proxy; an invalid forwarded address is `INCORRECT_DATA`, fail-close). Empty user names resolve through `default_session_user` with the session-log audit covered in `T04.1`; the pre-auth memory check runs for every source; `REQUIRED_SECOND_FACTOR` is the one error code the uniform re-wrap preserves (2FA challenges are not hidden).
2. **JWT is Cloud-only** — verified from four angles in the OSS tree: (a) `CREATE USER ... IDENTIFIED WITH jwt` is rejected at parse (`BAD_ARGUMENTS`); (b) `AuthenticationData::toAST` throws `SUPPORT_IS_DISABLED, "JWT is available only in ClickHouse Cloud"`; (c) the native-protocol marker ` JWT AUTHENTICATION ` is a *reserved* user name (`User::setName` throws) — no storage (including `users.xml`) can create such a user, so the client-side marker login cannot find one and fails with the uniform `AUTHENTICATION_FAILED`; (d) there is no server-side JWT verifier in the OSS tree and the HTTP `Bearer` scheme is rejected as unsupported. The `ClientInfo::jwt` wire field is read with `readStringBinaryGrowing` (bounded — covered by the `T01.6` `ClientInfo::read` audit) and has no OSS consumer. The documentation is badged Cloud-only (ephemeral users from token claims).

No finding (JWT has no OSS attack surface; the HTTP surface consolidates `T02.2`'s conclusions).

### `T04.6` — HTTP credentials cache and URL-engine auth forwarding (done, session 19)

Read: `src/Interpreters/InterserverCredentials.cpp` (130 lines, in full), `src/Server/InterserverIOHTTPHandler.cpp` (100–132), `src/Storages/StorageURL.cpp` (the failover/credentials flow 780–830, 1343–1470; the query-condition-cache key 1240–1268), `src/Storages/StorageURLCluster.cpp` (185–215), `src/IO/ReadWriteBufferFromHTTP.cpp` (`setCredentialsFromURL` 1328–1347, `callImpl` 335–390, the redirect loop 415–450), `src/Common/HTTPHeaderFilter.h`/`.cpp`, `src/Common/RemoteHostFilter.h`, `src/Core/Settings.cpp` (`max_http_get_redirects` 3390).

Verified:

1. **Interserver HTTP credentials** (port 9009): HTTP Basic authentication of `interserver_http_credentials` — checked *before* endpoint dispatch and before reporting a missing endpoint (`InterserverIOHTTPHandler.cpp:112–122`); config validation rejects `user` without `password` and `password` without `user` (`NO_ELEMENTS_IN_CONFIG`); credential rotation supported (`old*` entries all accepted as valid); `allow_empty` is an explicit migration opt-in; with *no* credentials configured, only credential-less requests pass (a client that offers Basic is rejected) — the documented isolated-network posture of the interserver port (`T11.1` consolidates). Failures echo only the client's own input; the log URI is masked (`maskSensitiveQueryParametersInURI`).
2. **URL engines — credentials come only from the URL** (`setCredentialsFromURL`): the `user:password@` userinfo of the table's URL (first-colon split), named collections, or the table's `headers` — never the session user's login credentials and never the server's interserver credentials. Credentials are cleared for each failover option that has no userinfo (no persistence across `|`-options). The operator can forbid the `Authorization` header globally: `http_forbid_headers` (case-insensitive names + RE2 regexps; an uncompilable pattern is logged and skipped with an explicit "silently forbids nothing" note) — and `checkURIUserInfo`/`checkBasicCredentials` extend the ban to URL-embedded credentials. Header names and values are validated against NUL/CR/LF (`BAD_ARGUMENTS`) — header injection into the outgoing request is closed at three layers (this filter, `checkHeaders` in `HTTPAuthClient`-style code, and the storage-level `checkHeaders` call).
3. **Redirects**: `max_http_get_redirects` defaults to **0** (the error message documents the SSRF rationale — a malicious server redirecting to an internal resource); when enabled, *every* redirect target is re-checked against the `remote_url_allow_hosts` filter (`checkURL(current_uri)` on each `callImpl`), and the credentials (Authorization) are re-sent to the redirect target — documented in the query-condition-cache comment. Cross-host forwarding of Basic credentials after redirect is a hardening delta versus curl/browsers (which strip cross-origin credentials), but the redirect target is chosen by the host that already knows the credentials, so it exposes nothing new.
4. **Query condition cache** (`system.query_condition_cache`): entries are keyed by a `SipHash` over the requested URL, the post-redirect URL, the credentials and the headers — credentials never appear in the cache, its logs, or part names (the comment documents exactly why: the credentials persist after redirects, so different credentials redirected to the same URL must not share an entry).
5. **Remote host filter**: by default all URLs are allowed (`RemoteHostFilter` — "If primary_hosts, regexp_hosts and s3_buckets are empty all urls are allowed"); the SSRF posture is delegated to the `remote_url_allow_hosts` config — consolidated in `T08.3`.

No finding. Posture notes: (1) unauthenticated interserver by default; (3) cross-host credential forwarding on redirect (hardening delta); (5) allow-all URL targets by default.

### `T04.7` — Unauthenticated request cost and enumeration (done, session 19)

Read: `src/Access/AccessControl.cpp` (`authenticate` quota flow 951–1013, `getAuthenticationQuota` 1285–1305), `src/Core/ServerSettings.cpp` (`max_authentication_methods_per_user` 1188), `src/Access/IAccessStorage.cpp` (method loop 671–684), `src/Server/HTTP/authenticateUserByHTTP.cpp` (browser-interactive path 372–385), `src/Access/Credentials.h` (35, 70–85); cross-references: `T02.1`/`T02.3` (pre-auth HTTP costs), `T02.7` (uniform failures), `T01.1` (native hello), `T04.1` (scheme costs, bcrypt cache, workfactor governance), `T04.2`/`T04.3` (external-auth timeouts and global mutexes).

Verified:

**Cost per unauthenticated attempt**

1. Pre-auth parse costs are bounded and recorded: HTTP header limits (`T02.1`), body/chunking (`T02.3`, F-002/F-009), the native Hello (`T01.1`). A memory check runs *before* password verification on both interfaces (`checkUserNameNotEmptyAndServerHasEnoughMemory`, `users_to_ignore_early_memory_limit_check`) — fail-close under memory pressure; the empty-user reject precedes the memory check so the `default_session_user` audit row is written even when the server is over the limit.
2. Local schemes: SHA256/double-SHA1 are microseconds; SCRAM is PBKDF2-HMAC-SHA256 with 4 096 iterations; bcrypt is bounded by `max_bcrypt_workfactor` (default 16) and its results are cached (LRU 1 024, keyed by SHA256(password)+hash — a repeated wrong password costs one bcrypt and free repeats). No amplification: the attacker pays only their own guesses.
3. Per-login cost scales with the target user's authentication-method list (`max_authentication_methods_per_user`, default 100): an operator can create a user whose failed logins cost up to 100 credential checks (worst case 100 bcrypt hashes ≈ minutes of CPU under the default work factor). The list is admin-controlled, not attacker-controlled — posture note, not a finding.
4. External methods make each guess an outbound round trip (LDAP bind with a 40 s operation timeout; the HTTP authenticator ≤ 3 tries × 1 s; Kerberos under krb5 defaults), all serialized behind their global mutexes (`T04.2` item 9, `T04.3` item 9) — the dominant unauthenticated-cost surface, bounded by config timeouts, quota-covered for users that configure `FAILED_SEQUENTIAL_AUTHENTICATIONS`. The quota counter is reserved *inside* the try block, so an exceeded quota is re-wrapped to the uniform failure and reveals nothing.
5. Nonexistent usernames resolve fast (storage lookup throws before any external call) and get no quota — but also no external cost: enumeration and amplification cannot be combined.

**Enumeration**

6. Uniform failure message for every pre-auth failure (T02.7): wrong password, expired `VALID UNTIL`, quota exhaustion, storage errors — "password is incorrect, or there is no user with such name"; the exact reason only in the server log (information level).
7. The two preserved error codes are username-based, not existence-based, and identical for right and wrong passwords: `REQUIRED_SECOND_FACTOR` is decided before the primary credential is touched, and both factors are always evaluated (documented, timing-safe by design); `REQUIRED_PASSWORD` (the browser Basic prompt) applies only when credentials came from a real `Authorization: Basic` header (not `never`, not query parameters) and the username is empty or `default` — it is issued even when no such user exists, so it is not an oracle.
8. Timing residual: the method loop stops at the first matching method, so a user with slow schemes (bcrypt, external) takes measurably longer to fail than a nonexistent user (microseconds). A user-existence timing oracle exists for bcrypt/external-auth users — inherent to per-user slow hashing (any bcrypt system has it), recorded as a posture note rather than a finding.
9. `system.session_log` records every failure server-side (the only per-attempt disclosure — requires authenticated `system` access to read).

No finding. Posture notes: (3) method-count amplification is operator-controlled; (4) external-auth cost and mutex serialization; (8) timing-based user existence for slow-scheme users.

**WS-04 is now 7/7 done.**

## WS-05 — Authorization and multi-tenancy {#ws-05-record}

| Task | Status | Evidence | Findings |
|---|---|---|---|
| `T05.1` `AccessRights` matcher semantics | done | session 19 | — |
| `T05.2` `ContextAccess` per-statement enforcement | done | session 19 | — (2 posture notes) |
| `T05.3` definer semantics for views/UDFs | done | session 19 | — (2 posture notes) |
| `T05.4` named collections and engine-credential reuse | done | session 19 | — |
| `T05.5` row policies | done | session 19 | — (2 posture notes) |
| `T05.6` quotas and settings profiles | done | session 19 | — |
| `T05.7` access-entity persistence and `DiskAccessStorage` | done | session 19 | — (1 posture note) |
| `T05.8` settings that bypass authorization | done | session 19 | — (3 posture notes) |

### `T05.1` — `AccessRights` matcher semantics (done, session 19)

Read: `src/Access/AccessRights.h` (251 lines, in full), `src/Access/AccessRights.cpp` (`ProtoElement` ordering 22–137, the `Node` radix trie 293–1135 incl. `getLeaf`/`tryGetLeaf`/`createChildNode`/`addGrantsRec`, level model 230–292, `getFilters` 761–770, source-filter revoke guards 1503–1548, `isGrantedImpl` dispatch 1689–1754, `getGrantableRights` 1660–1679), `src/Access/Common/AccessRightsElement.h`/`.cpp` (in full, 539 lines), `src/Parsers/parseDatabaseAndTableName.cpp` (`parseDatabaseAndTableNameOrAsterisks` 86–152), `src/Parsers/Access/parseAccessRightsElements.cpp` (in full, 296 lines), `src/Access/ContextAccess.cpp` (the `isGrantedWildcard` call site 880–935).

Verified:

1. **Data structure**: two parallel radix tries — `root` (grants) and `root_with_grant_option` (grant-option grants) — over name components at levels GLOBAL(0) → DATABASE(1, aliased `GLOBAL_WITH_PARAMETER` for source parameters) → TABLE(2) → COLUMN(3), character-compressed (documented examples at `AccessRights.cpp:230–292`).
2. **Node flags and fast paths**: `flags` = (inherited − partial revokes) | explicit grants; `min_flags_with_children` = intersection over the subtree (used as the guaranteed-for-all fast accept), `max_flags_with_children` = union (fast reject). `isGranted` descends one component at a time with `flags_to_check = flags_ − min` (early accept) and a `max` early reject — every accept requires the *intersection* guarantee, so the fast paths are fail-close.
3. **Inheritance for unseen names**: `createChildNode` gives an ephemeral child the parent's flags (masked by the level's grantable set) — this is how `GRANT SELECT ON db.*` covers a table never named in any grant, and how a wildcard node `foo*` covers `foo` itself and `foobar` (`tryGetLeaf` returns an ephemeral leaf inheriting the radix node's flags).
4. **Wildcard grammar** (`parseDatabaseAndTableNameOrAsterisks`): `*.*`, `*` (= current database only, `default_database=true`), `db.*`, `name*` (a trailing `*` immediately after an identifier = prefix semantics), `db.table*`. `db*.table` is explicitly rejected at parse (a database wildcard cannot be combined with a table name); column lists combined with wildcards or `db.*` are rejected at parse (`parseAccessRightsElements.cpp:241`) *and* in `throwIfNotGrantable` — double fail-close.
5. **Partial revoke shadowing**: an exact-name leaf is found before a wildcard ancestor's inherited flags — `GRANT SELECT ON foo*, REVOKE SELECT ON foo` → `isGranted(SELECT, foo)` false, `isGrantedWildcard(SELECT, foo)` true (documented at `AccessRights.cpp:509–522`); `isGrantedWildcard` reads the closest parent node's own flags, used by `ContextAccess` for checks a wildcard grant satisfies.
6. **Level masking**: `getAllGrantableFlags(level)` masks every grant/revoke/inheritance step to the level's grantable set — a flag cannot leak across levels (e.g. `CREATE USER` is not grantable through a table-level node; column-level nodes only accept column-grantable flags).
7. **Column granularity**: per-column leaf nodes; the vector check requires *all* listed columns granted; a table-level grant short-circuits via `min_flags_with_children` before any column node is visited; subcolumn paths are stored as `.x` children of the column node, and `isGrantedInherited` / `getColumnsWithExplicitGrantAndPrefix` expose the distinction for row-policy/masking subcolumn handling (`T05.2`/`T05.5` see the callers).
8. **Grant option**: a separate parallel tree; `getGrantableRights` = the elements held with grant option, minus partial revokes of the option (a right whose grant option was revoked cannot be passed on); `contains`/`containsWithGrantOption` traverse *both* trees bidirectionally so partial revokes on the grantor's side correctly reduce what they can grant (documented example at 633–648).
9. **Source-parameter grants** (`GRANT READ ON S3('s3://foo/.*')`): the filter is stored as a path under the parameter node; the RE2 pattern is compile-validated at grant time (`throwIfFilterIsNotCompilable` — an uncompilable pattern can never look accepted while granting nothing); `getFilters(parameter)` returns `(flags, filter)` pairs the callers match with `RE2::FullMatch`; wildcard-parameter + filter (`GRANT READ ON *(foo)`) is rejected at parse; partial revokes of source filters are rejected with `BAD_ARGUMENTS` in both directions — revoking a filter under an unfiltered grant, and revoking a filter that is granted only via *other* filters (a silently-narrowing revoke would deny the whole source) — fail-close.
10. **Fail-close parsing**: an unknown access type in `REVOKE` becomes `ALL` (with `eraseNotGrantable`) so a newer keyword's revokes are not dropped by an older parser; `db*.table`, columns-on-wildcard, filter-on-wildcard all rejected.
11. Identifier matching is byte-exact (case-sensitive), consistent with ClickHouse identifier semantics; `ON *` means the current database at grant interpretation (`replaceEmptyDatabase`), while check-time uses fully-qualified names — no ambient re-resolution.
12. **Round-trip determinism**: `getElements` sorts with shorter paths first, wildcards before exact names, grants before partial revokes, non-option before option — so re-parsing a dumped grant list re-applies in the same order; `ALL` is kept as one element (every version parses it); deprecated per-source flags are subtracted because `READ, WRITE ON *` implies them.

No finding. The matcher fails closed at every join: parse (grammar rejections, unknown→ALL) → level masking → exact-before-wildcard resolution → min/max containment. Extensive functional coverage exists (`01073_grant_and_revoke` and the later RBAC tests).

### `T05.2` — `ContextAccess` per-statement enforcement (done, session 19)

Read: `src/Access/ContextAccess.h` (in full), `src/Access/ContextAccess.cpp` (`addImplicitAccessRights` 95–348, `initialize` 380–430, `checkAccessImplHelper` 830–1075 incl. the `PrecalculatedFlags` matrix, `checkGranteeIsAllowed`/`checkCanAdministerDefaultRoles`/`isSelectGrantedWithoutPublicSystemTables`/`isGrantedWithFilter` 1283–1378), `src/Access/AccessControl.cpp` (`setValuesFromConfig` — the `access_control_improvements` defaults 355–395), `src/Access/ContextAccessParams.h`; statement sweep: `InterpreterSystemQuery.cpp` + `src/Interpreters/SystemCommands/*` (factory check 136–153, DROP REPLICA access narrowing 73–162), `InterpreterCreateIndexQuery.cpp` (rewrites to `ALTER ... ADD INDEX`), `InterpreterAlterQuery.cpp` (`getRequiredAccess` per command 1509–1511, checks at 991/1057/1139), `InterpreterSetRoleQuery.cpp` (85–175), `InterpreterBackupQuery.cpp` + `src/Backups/BackupUtils.cpp` (`getRequiredAccessToBackup` 150–225) + `RestorerFromBackup.cpp` (`checkAccessForObjectsFoundInBackup` 381–470) + `BackupsWorker.cpp` (692–693), `InterpreterUndropQuery.cpp` (42/72/117), `src/TableFunctions/ITableFunction.cpp` (source access 40–80, 365–390), `src/Planner/PlannerJoinTree.cpp` (`checkAccessRights` per-column 948–1000, `checkAccessRightsForSubquery` 448).

Verified:

1. **Check plumbing**: `checkAccess` dispatches through `checkAccessImplHelper<throw_if_denied, grant_option, wildcard>`; empty database binds to `params.current_database` at check time (no ambient re-resolution); an empty-database element carrying a table name is rejected by the parser; the temporary database short-circuits (temp-table access is controlled via the global `CREATE_TEMPORARY_TABLE`/`CREATE_ARBITRARY_TEMPORARY_TABLE` flags, which are not database-scoped, so the short-circuit cannot bypass them); both granted and denied outcomes are recorded in `QueryPrivilegesInfo` (`system.query_log.used_privileges`).
2. **`readonly` matrix** (`PrecalculatedFlags`): `readonly=1` denies write access (`INSERT|OPTIMIZE`), all DDL (table/dictionary/function/workload/resource/named-collection/handler/iceberg-warehouse), write DCL (`ACCESS_MANAGEMENT−SHOW_ACCESS | IMPERSONATE`), `SYSTEM`, `KILL_QUERY`, `KILL_TRANSACTION`, arbitrary (non-`Memory`) temporary tables, *and* `CREATE_TEMPORARY_TABLE`/`CREATE_TEMPORARY_VIEW`; `readonly=2` re-allows the temporary-table pair only. Grant-option checks are always denied in readonly (`Cannot change grants in readonly mode`). HTTP GET implies readonly (the error names it).
3. **`allow_ddl`** denies all DDL flag groups; **`allow_introspection_functions`** denies `INTROSPECTION`. Both applied after the grant check (defense in depth: the settings can only *narrow*).
4. **Per-auth-method `GRANTS` clause** (`params.authentication_grants`): role-management flags are denied outright (fail-close, documented — the clause cannot express the admin option), `checkCanAdministerDefaultRoles` extends the denial to `SET DEFAULT ROLE` (authorized as plain `ALTER_USER`), and `addImplicitAccessRights(..., limited_by_authentication_grants=true)` restricts the implicit `system` grants to the allow-list (the query logs show the user's other credentials' queries).
5. **Implicit rights** (`addImplicitAccessRights`): implication chains only (`CREATE_TABLE⇒CREATE_VIEW`, column flags ⇒ `SHOW_COLUMNS` ⇒ `SHOW_TABLES` ⇒ `SHOW_DATABASES`, `ALTER_TTL⇒ALTER_MATERIALIZE_TTL`, ...); the `system` database: with the default `access_control_improvements.select_from_system_db_requires_grant=true` only the `always_accessible_tables` allow-list is implicitly granted — constant tables, no-secret settings tables, session tables, and row-filtered metadata (`databases`/`tables`/`columns` hide rows); conditional grants: `users`/`roles`/`row_policies`/... only when the user already holds the matching `SHOW_*`, jemalloc tables only with `SYSTEM_JEMALLOC`, `system.user_query_log` only while the feature is enabled *and* the name is backed by the real storage (a regular table named `user_query_log` must not become world-readable — explicitly reasoned in the code). `information_schema` requires a grant by default. `TABLE_ENGINE` is implicitly granted per engine, synced with the source `READ|WRITE` grants via `StorageFactory`/`DatabaseFactory` `source_access_type`, using grant-only operations to avoid corrupting `root_with_grant_option` (#71544).
6. **ON CLUSTER**: `access_control_improvements.on_cluster_queries_require_cluster_grant` defaults to **true** — the `CLUSTER` flag is enforced by default (cleared from the check only when the operator disables the improvement).
7. **Source filters**: `checkAccessWithFilter`/`isGrantedWithFilter` match the request URI against `getFilters(parameter)` with `RE2::FullMatch`; table functions normalize the URI (scheme and host lower-cased) before matching, so case tricks cannot dodge a filter; the non-throwing variant exists for callers that must not disclose what would have been seen.
8. **Grantee allow-lists**: `checkGranteeIsAllowed` matches the target's UUID against the current user's `grantees` `RolesOrUsersSet` — an `ACCESS_MANAGEMENT` holder can only manage the users/roles their `grantees` clause allows (default: all).
9. **Statement sweep — every family checks access**: `SYSTEM` commands check in `SystemCommandFactory` (simple commands check the `access_type` before the action; `SYSTEM DROP REPLICA` narrows to the affected databases when the user has `SYSTEM_DROP_REPLICA` there, gated by `SHOW_DATABASES`; the cluster path passes `getRequiredAccessOnCluster`); `CREATE`/`DROP INDEX` rewrite to `ALTER` and check `ALTER_ADD_INDEX`/`DROP_INDEX`; `SET ROLE`/`SET DEFAULT ROLE` check readonly, `checkCanAdministerDefaultRoles`, `ALTER_USER` on the targets, and only granted roles are settable (`SET_NON_GRANTED_ROLE`), with `CURRENT_USER` tag resolution carefully ordered against the access check; `BACKUP`/`RESTORE` check `getRequiredAccessToBackup` (table/database/all, plus `backup_create_database_for_tables` requiring the whole database because the database's `CREATE` query can carry engine credentials, plus the named-collections export requiring `SHOW_NAMED_COLLECTIONS_SECRETS` and `displaySecretsInShowAndSelect` — with an explanation of the `ON CLUSTER` full-access host model) and re-check on restore (`checkAccessForObjectsFoundInBackup`); `UNDROP_TABLE` checks per table; `ATTACH` goes through `InterpreterCreateQuery`; `SELECT` (new analyzer) checks in `PlannerJoinTree::checkAccessRights` — per-column grants enforced, with subquery checks and the `columns_names_allowed_to_select` reduction; table functions check source `READ|WRITE` (with filter), `CREATE_TEMPORARY_TABLE` (unless `allow_readonly`), and `TABLE_ENGINE`.
10. **Error messages** do not disclose grant structure beyond the required element; the missing-permissions hint is computed from the actual difference (`makeDifference`) and filtered through `filterAccessElementForHints`.

No finding. Posture notes: (5) with `select_from_system_db_requires_grant=false` (operator opt-out) the whole `system` database becomes readable to every user — the allow-list is the default and the opt-out is documented; (9) `table_engines_require_grant` defaults to false (`TABLE_ENGINE` implicitly granted), documented.

**Note on method**: the plan suggested verifying the statement × privilege matrix with a running server; the matrix was instead verified from code (the `PrecalculatedFlags` groups enumerate every gated flag family, and each statement family's check site was read), consistent with the review's source-audit method. A runtime matrix run can be added in the fuzzer-build phase if needed.

### `T05.3` — Definer semantics for views/UDFs (done, session 19)

Read: `src/Access/DefinerDependencies.h`/`.cpp` (in full), `src/Access/Common/SQLSecurityDefs.h`, `src/Storages/StorageInMemoryMetadata.cpp` (`getSQLSecurityOverriddenContext` 201–330, definer registration 150–175), `src/Storages/StorageView.cpp` (invoker-filter stripping 340–415, sealed-view step 475+, isolation helpers 660–735), `src/Storages/StorageMaterializedView.cpp` (refresh context 851–900), `src/Interpreters/InterpreterCreateQuery.cpp` (`prepareSQLSecurityOfDictionary` 2320–2386, `processSQLSecurityOption` 5296–5365, `getRequiredAccess` view branch 5040–5050), `src/Core/Settings.cpp` (defaults 10596–10630), `src/Interpreters/InsertDependenciesBuilder.cpp` (1550–1590, 1750–1775), `src/Interpreters/Access/InterpreterDropAccessEntityQuery.cpp` (definer-drop guard 70–102), `src/Dictionaries/ClickHouseDictionarySource.cpp` (257), `src/Parsers/ParserCreateFunctionQuery.cpp` + `src/Interpreters/InterpreterCreateFunctionQuery.cpp` (380–470).

Verified:

1. **Model**: `SQLSecurityType` INVOKER (current user's context) / DEFINER (specified user) / NONE (global context). Defaults: normal views `INVOKER`, materialized views `DEFINER` (since 24.2), streaming-table engines (Kafka/RabbitMQ/NATS/Pulsar/FileLog/S3Queue/AzureQueue) `DEFINER` (27.1+, gated by `apply_default_sql_security_to_streaming_tables`), `default_view_definer=CURRENT_USER`.
2. **Creation-time checks**: `SET_DEFINER` is required to name a definer other than the current user; `ALLOW_SQL_SECURITY_NONE` for `NONE`; the creator's access to everything the body reads is checked by `CREATE VIEW` (the `canSeeViewPlan` comment states this invariant explicitly). A definer that is an ephemeral user is promoted to an auto-created `<user>:definer` clone with `NO_AUTHENTICATION` (cannot be logged into), auto-removed when no table or handler references it (`DefinerDependencies::releaseDefinerIfUnusedLocked`). `DROP USER` of a definer in use throws `HAVE_DEPENDENT_OBJECTS` — after waiting for asynchronous table loading and reloading SQL-defined handlers, so a still-loading view cannot be raced past the guard.
3. **Read-time context** (`getSQLSecurityOverriddenContext`): a DEFINER/NONE body runs in a context rebuilt from the *global* context with `setUser(definer)` — never the invoker's identity. Invoker-controlled settings are stripped from the overridden context: `additional_table_filters`, `additional_result_filter`, `cluster_table_function_pushed_down_filter` (row-filter injection), `sql_security_view_isolation` (only the definer decides how much the view shows), the `*_truncate_on_insert` family (a write through the view cannot replace its target's data), `parallel_replicas_count/offset` for initial queries, and `url_base`/`s3_base` (relative sources in the body resolve against the definer's base, not one the invoker chooses). Empty `ClientInfo` user fields are stamped with the definer — with an in-code explanation that an empty `initial_user` over interserver would otherwise be treated as full-access interserver mode (a fixed escalation path). Overridden bodies are tracked via `addSQLSecurityOverriddenBody` for privilege accounting.
4. **Sealed views**: with the default `sql_security_view_isolation`, the outer query's predicates and optimizations cannot reach into a DEFINER/NONE view that hides rows (`ReadFromSealedViewStep` optimizes the body on its own); `KEY_LOOKUP` exposes only key-equality lookups; `UNSEALED` restores pre-26.10 behavior. `EXPLAIN` shows a sealed body only with `show_plan`, and `canSeeViewPlan` requires `SET_DEFINER` *plus* `CREATE_VIEW` on the view *plus* the ability to read everything the body reads — `SET_DEFINER` alone is explicitly not enough.
5. **Materialized views**: during another user's `INSERT` into the source, each view's inner `SELECT` runs in that view's overridden context (`InsertDependenciesBuilder::createSelectInsertContext`) — a `DEFINER` MV runs as its definer; an `INVOKER` MV runs with the inserting user's rights (the inserting user needs the body's grants). Refreshable MVs build their scheduled context through the same override with `Interface::BACKGROUND`, keeping the definer identity for the remote legs.
6. **Invoker hardening**: even for an `INVOKER` view whose body reads a table function with stored credentials, `dropInvokerFiltersIfBodyReadsWithStoredCredentials` drops the invoker's `additional_table_filters` and parallel-replica custom key — the invoker cannot make the body leak rows that only the stored credentials can read.
7. **Dictionaries**: `SQL SECURITY` is accepted only for a ClickHouse-source dictionary *without* credentials; `INVOKER` is explicitly rejected ("its data is loaded once for all users"); the source runs its queries as the definer through the same override (`ClickHouseDictionarySource.cpp:257`). A dictionary whose source takes credentials from a named collection or points at another server is refused the clause.
8. **SQL UDFs**: bodies are lambda expressions only (`ParserExpression` + lambda in `ParserCreateFunctionQuery`) — no table access, so no definer semantics are needed; they expand and execute with the invoker's rights. `CREATE FUNCTION` checks `CREATE_FUNCTION` (+ `DROP_FUNCTION` for `OR REPLACE`); driver-based executable UDFs are experimental, gated by the server setting (re-read live from config) and rejected under replicated UDF storage (artifact lifecycle not replicated). Executable/WASM UDFs remain config-file-defined (operator-only).
9. **Handlers**: the definer of a SQL-defined HTTP handler is registered in `DefinerDependencies` (`setHandlerDefiners`/`addHandlerDefiner`), so a handler's `user` cannot be dropped while in use either (consolidates the T02.5 record).

No finding. Posture notes: (1) `SQL SECURITY NONE` bodies run with the global context (full access) — gated by `ALLOW_SQL_SECURITY_NONE` at creation and by the sealed-view isolation at read time; (2) the definer model rests on the invariant that `CREATE VIEW` checks the creator's access to everything the body reads — verified in `InterpreterCreateQuery` (`checkAccess` of the create-select) and stated in `canSeeViewPlan`.

### `T05.4` — Named collections and engine-credential reuse (done, session 19)

Read: `src/Common/NamedCollections/NamedCollectionsFactory.cpp` (`checkAccess` 102–109, `getAllVisible` 122–129, dependency registry 612–655), `src/Common/NamedCollections/NamedCollections.cpp` (`getCreateStatement` 405–422), `src/Storages/NamedCollectionsHelpers.cpp` (`tryGetNamedCollectionWithOverrides` 402–484, `checkNamedCollectionOverride` + dictionary variant ~330–400), `src/Storages/System/StorageSystemNamedCollections.cpp` (fillData 40–85), `src/Interpreters/formatWithPossiblyHidingSecrets.cpp` (in full), `src/Interpreters/InterpreterCreateQuery.cpp` (`checkAccessToCopyMaskedDefinition` 1350–1420), `src/Interpreters/InterpreterCreateNamedCollectionQuery.cpp`/`InterpreterAlterNamedCollectionQuery.cpp`/`InterpreterDropNamedCollectionQuery.cpp` (checks + the dependency guard 30–75), `src/Core/Settings.cpp` (`check_named_collection_dependencies` 9773), `src/Access/Common/AccessType.h` (`NAMED_COLLECTION`, `INHERIT_TABLE_SECRETS`, `displaySecretsInShowAndSelect`), `src/TableFunctions/TableFunctionURL.cpp` (named-collection path 127–142), `src/Storages/StorageURL.cpp` (3307–3348).

Verified:

1. **Use requires the grant**: every read through `NamedCollectionFactory::get`/`tryGet` (with a context) checks `NAMED_COLLECTION` on the collection name — table functions and engines reach their collections through `tryGetNamedCollectionWithOverrides`, which calls the factory; the empty name is rejected (a grant on an empty name would be the grant on every collection).
2. **Secret disclosure is three-way gated**: `system.named_collections` returns `HIDDEN_SECRET` for every value unless `SHOW_NAMED_COLLECTIONS_SECRETS` is held *and* `canDisplaySecrets` — the server setting `display_secrets_in_show_and_select`, the format setting, and the `displaySecretsInShowAndSelect` grant must all allow (any one missing → masked); `getAllVisible` filters the listing by `SHOW_NAMED_COLLECTIONS`; the create-statement column uses the same flag. `SHOW CREATE TABLE` and query formatting hide secrets through `formatWithPossiblyHidingSensitiveData` with the same `canDisplaySecrets`.
3. **Credential redirection is closed**: `checkNamedCollectionOverride` — overriding a locked or secret key, *or a destination key* (e.g. `url`, `filename`, a replica's host — the `SecretArgumentsSpec::destination_keys` per source type, normalized-key matching), requires `SHOW_NAMED_COLLECTIONS_SECRETS` on that collection: a user with only `NAMED_COLLECTION` cannot make stored credentials be sent to a destination of their choice. Dictionary sources check every configuration key including `replica*` subkeys, and the combination *stores a locked data key + adds SQL to the source* requires the SECRETS grant (the SQL would run against data the stored credentials reach).
4. **Engine-credential reuse (`CREATE TABLE ... AS`, table functions)**: `NAMED_COLLECTION` on the name (plus SECRETS for secret/destination overrides, per the above). For copying a table *definition with secrets*: with the default `inherit_table_secrets_requires_grant=false`, `checkAccessToCopyMaskedDefinition` requires `SELECT` on the source table and rejects the copy when any non-trivial row policy applies to it or to any storage the source reads through (including `Alias` target chains) — "the new table would read the rows that the policy hides"; with the improvement enabled, it requires `INHERIT_TABLE_SECRETS` (or the user can display secrets). `checkAccessToCopyMaskedDefinitionOfAliasTarget` applies the same to `Alias` targets.
5. **Lifecycle**: `CREATE`/`ALTER`/`DROP NAMED COLLECTION` check their respective access types (`OR REPLACE` adds `DROP_NAMED_COLLECTION`); the overridability flags (`NOT OVERRIDABLE`, `SECRET`) are validated at creation; `DROP NAMED COLLECTION` is blocked with `NAMED_COLLECTION_IS_USED` while tables use the collection (`check_named_collection_dependencies` defaults to **true**, waiting for asynchronous table loading first and cleaning stale entries from failed creates — no race via still-loading tables).
6. **Table copies of resolved values**: `tryGetNamedCollectionWithOverrides` returns a `duplicate()` of the stored collection — a table keeps the values resolved at `CREATE` time, so dropping and recreating a collection with the same name cannot alter a running table's credentials.

No finding. The ACL model is layered: `NAMED_COLLECTION` (use), `SHOW_NAMED_COLLECTIONS` (list), `SHOW_NAMED_COLLECTIONS_SECRETS` + `displaySecretsInShowAndSelect` (disclose), with destination-key override analysis preventing credential redirection, and the row-policy guard preventing `CREATE TABLE AS` from laundering hidden rows through a credentials-carrying definition.

### `T05.5` — Row policies (done, session 19)

Read: `src/Access/RowPolicy.cpp` (in full, 137 lines — `checkRowPolicyFilterExpression`, `parseRowPolicyFilter`), `src/Access/Common/RowPolicyDefs.h` (in full), `src/Access/EnabledRowPolicies.cpp` (in full, 110 lines), `src/Access/RowPolicyCache.cpp` (in full, 396 lines — `FiltersMixer`, `mixFiltersFor`, the off-lock rebuild), `src/Access/AccessControl.cpp` (`shouldSkipSQLAccessEntityForUser` 1346–1351), `src/Planner/PlannerJoinTree.cpp` (`buildRowPolicyFilterIfNeeded` 1121–1160), `src/Analyzer/Resolve/QueryAnalyzer.cpp` (inlined-view wrapping 7984/8060–8100), `src/Interpreters/InterpreterAlterQuery.cpp` (810–830), `src/Access/ContextAccess.cpp` (row-policies-of-initial-user plumbing).

Verified:

1. **Model**: `SELECT_FILTER` only (the `INSERT_CHECK`/`UPDATE_*`/`DELETE_FILTER` variants are `#if 0` — not implemented); a policy is `short_name ON [database.][table]` with a roles/users set; `isRestrictive()` selects the permissive or restrictive role of each filter; the effective filter per (user, enabled roles, database, table) is cached in `RowPolicyCache` and atomically published.
2. **Composition** (`FiltersMixer`): permissive filters are joined with **OR**, restrictive filters with **AND** — the OR-of-permissions is pushed as one more restriction, so a row is readable only if (some permissive filter passes) AND (every restrictive filter passes). Database-level policies aggregate first; a table-level mixer is seeded from its database's mixer — the code's own example: policies `a=1` on `db.t`, `b=2`/`c=3` on `db.*` mix to `a=1 AND b=2 AND c=3` for `db.t` and `b=2 AND c=3` for `db.*`. Lookup checks the exact table first, then the database's `ANY_TABLE_MARK` entry.
3. **Fail-close**: a filter that fails to parse becomes `ASTLiteral(false)` — "The policy still applies, so it allows no rows rather than all of them" (policy-changed subscription cannot widen access via a parse failure). At CREATE/ALTER time `checkRowPolicyFilterExpression` rejects `arrayJoin` (a filter must yield one verdict per row) and column matchers.
4. **Default posture**: `users_without_row_policies_can_read_rows` defaults to **true** — a user with no matching policy reads all rows; with it false, the OR of an empty permissive set is the `false` literal, so such a user reads nothing. The OR term is pushed only when permissions exist or the flag is false.
5. **SQL vs `users.xml`**: with `forbid_sql_access_entities_targeting_users_config` (default false), SQL-created policies are skipped for users defined in `users.xml` — a compatibility default, posture note.
6. **Application points**: the planner applies the mixed filter as a `FilterDAGInfo` over the table expression (`buildRowPolicyFilterIfNeeded`), recording the applied policies in `used_row_policies` (query-log attribution). The analyzer refuses to inline a view whose row-policy filter cannot wrap it (column names must match — otherwise no inlining), and wraps the inlined result as `SELECT ... FROM (view) WHERE <filter>` so inlining cannot elide the filter; the filter expression is resolved against the view's column names/types.
7. **Filter execution context**: a row-policy filter is a stored definition — built with `check_access_rights=false` and `allow_compound_table_identifier_qualification=false` (table names read as written, no ambient re-interpretation); combined with the user's `additional_table_filters` by **AND** (`combineRowPolicyFilters`).
8. **Part-moving statements**: `ALTER ... MOVE PARTITION` (and `Merge`-table sources): when the source table does not exist on the initiator, the hosts run without the user's identity, and a restricting `SELECT_FILTER` applies — the query is refused (`UNKNOWN_TABLE`) because no host could check that the moved parts contain no restricted rows — fail-close reasoning written out in the code.
9. **Distributed queries**: the row policies of the *initial* user are forwarded and checked on every node; a node that cannot resolve a forwarded role denies reads (`unknown_current_roles_of_initial_user` / `failed_to_find_row_policies_of_initial_user` in `ContextAccess`).

No finding. Posture notes: (4) the default `users_without_row_policies_can_read_rows=true`; (5) the SQL-vs-`users.xml` compatibility default.

### `T05.6` — Quotas and settings profiles (done, session 19)

Read: `src/Access/EnabledQuota.h`/`.cpp` (`used*`/`usedForQuery`/profile-event accounting 43–140, `checkExceeded*` 127–250, `usedForQuery` 505+), `src/Access/Common/QuotaDefs.h` (in full — the `QuotaType` list and key kinds), `src/Interpreters/executeQuery.cpp` (query-start charging 908–925, end-of-query charging 1369–1544, `usedQuotaProfileEvents` 895–906), `src/Access/SettingsConstraints.cpp` (in the relevant parts: `set` 135–155, the alias-resolution fix 741–760, `checkImpl` 676–735, `getChecker` 907–950, `isAlwaysChangeableInReadonly` 79–114, `SETTINGS_SOURCE_RESTRICTIONS` 57–59, `checkRemovedSettings`), `src/Common/SettingConstraintWritability.h` (in full), `src/Interpreters/Context.cpp` (`checkSettingsConstraints` 4378–4430), `src/Interpreters/InterpreterSetQuery.cpp` (91–131), `src/Access/AccessControl.cpp` (`isSettingNameAllowed` 134–145, `setValuesFromConfig` password-complexity and improvement defaults 355–395).

Verified:

1. **Quota enforcement points**: charged at query *start* (QUERIES, the query kind, an ERRORS check, profile-event limits, per-normalized-hash limits — `chargeQueryStartAgainstQuota`) and at *end* (query time, read/written rows/bytes, result rows, errors, profile events — with `check_exceeded=false` by design: the query has done its work, so it finishes and the exhausted quota rejects the *following* ones). All counters use overflow-saturating arithmetic (`common::addOverflow`, `addSaturating`) and are accounted before any is checked. Keying: per user, per forwarded IP, per client address, per `quota_key`, per normalized query hash; the quota key cannot come from both an HTTP header and a parameter (`BAD_ARGUMENTS`). The authentication quota (`FAILED_SEQUENTIAL_AUTHENTICATIONS`) was verified in `T04.7`.
2. **Settings constraints model**: `WRITABLE` (changeable in `readonly=0`/`2`), `CONST` (immutable), `CHANGEABLE_IN_READONLY`; with the default `settings_constraints_replace_previous=false`, profile constraints *merge* by keeping the tightest bound, and a `READONLY` constraint cannot be widened back to writable; `checkRemovedSettings` refuses to drop a constraint on a setting a profile edit no longer names.
3. **Readonly interplay** (the escalation question): with `readonly > 1` the `readonly` setting itself cannot be modified; with `readonly == 1` only `CHANGEABLE_IN_READONLY` settings and the hard-coded carve-out (`isAlwaysChangeableInReadonly`: HTTP routing/session/output-shaping settings — `database`, `default_format`, `format`, `compression`, `limit`, `offset`, ... — with an in-code backward-compatibility rationale) can change; with `allow_ddl=0` the `allow_ddl` setting cannot be enabled. A user can therefore only *lower* their own privileges with `SET`. The session-level `readonly`/`allow_ddl`/`allow_introspection_functions` enforced in `ContextAccess` (`T05.2`) are cached copies of these constrained settings.
4. **Alias bypass fixed**: constraints are looked up by the canonical name after `resolveName` (the `MergeTreeSettings` overload documents the fix: "a user can bypass a constraint declared on the canonical setting name by writing to an alias"); `merge_tree_`-prefixed names get the same resolution in `getChecker`.
5. **Source restrictions**: `max_sessions_for_user` is `PROFILE`-source-only (a query cannot change it); the external HTTP authenticator's settings are applied with `checkSettingsConstraints(SettingSource::QUERY)` (`T04.4`), so an auth server cannot raise privileges either.
6. **Custom settings**: unknown names are rejected (`checkSettingNameIsAllowed`) unless they carry one of the configured `custom_settings_prefixes`.
7. **Feature tiers**: with `allow_feature_tier` restrictions, changes to EXPERIMENTAL/PRIVATE_PREVIEW/BETA settings are refused (`READONLY`) — enforced through the `Checker` even for trusted config-defined actors.
8. **Profiles**: `SET profile` switches profiles but goes through `checkSettingsConstraints` with the *current* constraints (the new profile's constraints cannot widen what the current ones forbid); `enforceConstraintsAlongProfileChanges` segments a statement's changes around `profile` changes so the right constraint set checks each segment; resets to default are checked against the value the reset lands on (`checkSettingsConstraintsForSettingsReset`, including under `compatibility` where a reset lands on an older version's value).

No finding. The quota counters are fail-close (saturating arithmetic, account-then-check), and the settings-constraint model closes the `SET`-based privilege-escalation paths (readonly, allow_ddl, alias names, profile switching, custom names, source restrictions).

### `T05.7` — Access-entity persistence and `DiskAccessStorage` (done, session 19)

Read: `src/Access/DiskAccessStorage.cpp` (readLists/writeLists 286–415, `reloadAllAndRebuildLists` 432–530, insert/update/remove NoLock paths 636–830, file helpers 60–95), `src/Access/AccessEntityIO.cpp` (in full, 174 lines — `serializeAccessEntity`, `deserializeAccessEntityImpl`, `checkAccessEntityHasNoQueryParameters`), `src/Access/AccessControl.cpp` (`addStoragesFromUserDirectoriesConfig` 530–594, `addStoragesFromMainConfig` 596–638, `checkNoDottedNameCollisionsOfUsersConfig`), `src/Access/MultipleAccessStorage.cpp` (`findImpl` 123–137, `authenticate` with name-collision detection 540–585), `src/Access/UsersConfigAccessStorage.h` (`isReadOnly`).

Verified:

1. **Entity files**: SQL access entities persist as `<uuid>.sql` files containing `ATTACH` statements, written atomically (`.tmp` then rename, optional fsync); per-type `.list` files are only an index. On a duplicate (type, name) across two `.sql` files (a crash between rename and delete), the newer by mtime wins and the older is removed — but only *after* the rebuilt lists are persisted, so a crash mid-cleanup cannot lose the entity.
2. **Parse fail-close**: an unparsable entity file is logged and left on disk for inspection, never loaded; two entities in one file are rejected; query parameters in definitions are rejected (`checkAccessEntityHasNoQueryParameters` — no deferred-expression injection into entity files); deserialization goes through the same interpreter `update*FromQuery` paths as `CREATE USER` (with the documented legacy `allow_no_password`/`allow_plaintext_password` allowances for files the server itself wrote).
3. **List-file failures**: a read failure triggers a full rebuild from the `.sql` files (`need_rebuild_lists.mark`); a write failure stops list writing until restart instead of corrupting the index.
4. **Storage assembly and precedence**: the `access_control_path` disk storage is added first, then `users_config` (users.xml), then the `user_directories` entries in config order (memory, users_config, local/disk, ldap, replicated — aliases normalized, unknown types throw at startup with `UNKNOWN_ELEMENT_IN_CONFIG`). `findImpl` is first-match-wins (SQL-created entities shadow `users.xml` names). A name present in multiple storages *with different UUIDs* throws a name-collision exception at authentication (fail-close; `existing_user_storages` + the post-auth re-check closes the concurrent-insert race). `checkNoDottedNameCollisionsOfUsersConfig` guards `<user>:<role>`-style ambiguity.
5. **`users.xml` is read-only to SQL**: `UsersConfigAccessStorage::isReadOnly() = true` — `INSERT`/`UPDATE`/`DROP` of `users.xml`-defined entities is refused by the storage-level readonly checks, so a SQL-privileged user cannot remove or weaken a `users.xml` user; the same mechanism makes `RESTORE` into a readonly storage refused.
6. **Replicated storage**: a `ReplicatedAccessStorage` (Keeper-backed) lets cluster peers create users — trusted-cluster posture (consolidated with the WS-11/WS-13 records); the `throw_on_invalid_replicated_access_entities` improvement (default false) controls fail-open vs fail-close on invalid entries found in Keeper.
7. **Threat model**: writing the access directory or the Keeper path requires host access or cluster membership — the same trust level as the server's config, not reachable via SQL. Entity file injection is not attacker-reachable in the multi-tenant model (A2).

No finding. Posture note: (6) replicated access storage trusts cluster peers, like every other replicated surface.

### `T05.8` — Settings that bypass authorization (done, session 19)

Read: `src/Interpreters/InterpreterSetQuery.cpp` (`applySettingsFromQuery` 91–131), `src/Access/SettingsConstraints.cpp` (`checkResetToDefault`, `checkSettingsConstraintsForSettingsReset` at the `SettingsChanges` overloads), `src/Storages/MergeTree/MergeTreeData.cpp` (`checkSettingsChange`), `src/Interpreters/InterpreterInsertQuery.cpp` (1035–1093 — `SETTINGS` handling on `INSERT ... SELECT`), `src/Interpreters/InterpreterSelectQuery.cpp` (`parseAdditionalFilterConditionForTable` 486–518, application at 818–825), `src/Planner/PlannerJoinTree.cpp` (`parseAdditionalFilterAstIfNeeded` 1229–1267, `astContainsFunctionVolatileInScopeOfQuery` 1271–1295), `src/Interpreters/executeQuery.cpp` (query result cache read path 3728–3861, write path 3987–4020), `src/Interpreters/Cache/QueryResultCache.cpp` (`Key` construction and `calculateASTHashAndQueryString` 690–724, `operator==`/`KeyHasher` 726–744, `IsAccessible` 748–755), `src/Interpreters/Cache/QueryResultCacheOnDisk.cpp` (`makeFileCacheKey` 137–160), `src/Core/Settings.cpp` (`query_cache_share_between_users` 8059).

Verified:

1. **Query-level `SETTINGS` clauses**: a `SETTINGS` clause on a query (including one hoisted from `CREATE TABLE ... SETTINGS` engine settings into query settings) goes through `InterpreterSetQuery::applySettingsFromQuery` → `Context::checkSettingsConstraints(changes, SettingSource::QUERY)`, with the `readonly`/`allow_ddl`/profile/source checks of `T05.6` applied unchanged. Settings that stay engine-only (storage settings) are pruned from the query context and instead validated as `MergeTreeSettings` below.
2. **Resets and defaults**: `checkResetToDefault` checks a reset against the *actual default* of the setting, not the current value — closing the historical `merge_tree_`-prefixed reset bypass (`a user can bypass a constraint declared on the canonical setting name by writing to an alias` is the sibling fix verified in `T05.6`). `checkSettingsConstraintsForSettingsReset` covers default resets hoisted from `CREATE TABLE` engine settings; `compatibility` values are allowed like any other value; custom (`custom_settings_prefixes`) settings keep the readonly/source checks.
3. **Storage settings**: `MergeTreeData::checkSettingsChange` (`ALTER ... MODIFY SETTING`) rejects changes to readonly storage settings (skipped only for internal secondary-DDL replay, which is server-initiated), and validates polymorphic-parts settings and `storage_policy` changes. Storage settings encode no access rights — the only privilege-bearing state is the user-level settings of `T05.6`, which `SET` can only *lower* (`readonly`>1 cannot modify `readonly`, `allow_ddl=0` cannot re-enable DDL, profile switching checked against the current constraints).
4. **`INSERT`**: carries no per-table `SETTINGS` clause of its own; the `settings_overridden_for_this_path`/`removeSettingsFromQuery` machinery in `InterpreterInsertQuery` only strips server-internal parallel-replica planner settings from the nested `SELECT` — no authorization surface (the settings in question are planner behavior, all still constraint-checked where user-set).
5. **`additional_table_filters`** (the per-table `SETTINGS` override usable in `SELECT`): *restrictive-only*. The setting maps table alias/name → an expression string, which is parsed into an AST (`parseAdditionalFilterConditionForTable`) and assigned to `query_info.additional_filter_ast` — it can only *add* a WHERE conjunct to the table read. Synthetic data sources that borrow a table name are exempt from name matching (`isSyntheticDataSource()`), and the filter is AND-ed alongside — never instead of — the row-policy filter of `T05.5`. It cannot widen access; it is a mechanism for adding filters, not removing them.
6. **Query result cache** (the one path where a query result is returned *without* running the interpreter, and therefore without `checkAccessRightsForSelect`): a cache hit short-circuits `executeQuery` before interpreter creation by design, so reader-side authorization is enforced by the cache *key* — `SipHash` over the AST, current database, the settings snapshot, `query_id`, `user_id`, and `current_user_roles` — plus the `IsAccessible` predicate (`entry_key.user_id == key.user_id && entry_key.current_user_roles == key.current_user_roles` unless the entry is `is_shared`). Same user + same active roles ⇒ same grants and same row policies by construction. The on-disk cache (`makeFileCacheKey`) salts `user_id` + roles into the file-cache key for non-shared entries, so the two caches agree. Entries are invalidated on table mutations and expire by TTL; hits are still charged to the quota like the executed query. `query_cache_share_between_users` (which sets `is_shared` on the *writer's* entries) defaults to **false** and its declaration warns "It is not recommended to enable this setting due to security reasons."
7. **Conclusion**: no setting (query `SETTINGS`, per-table `SETTINGS`, profile, or cache) can bypass a grant. Privilege-bearing settings are user-level and can only be lowered via `SET`; storage settings encode no privileges; `additional_table_filters` is additive-only; the query result cache is user+roles-scoped unless sharing is explicitly enabled.

No finding. Posture notes: (a) with `query_cache_share_between_users=1` (writer-side opt-in, default false), a different user reading a shared entry is served the cached result *without* their own grants or row policies being checked — that is the documented and warned tradeoff of the sharing flag, and enabling it in a multi-tenant deployment is a configuration risk, not a defect; (b) within the default TTL, a row-policy edit does not invalidate cached entries for the *same* user+roles (entries are invalidated on table mutations, not on policy edits) — a bounded staleness window inherent to TTL caches; (c) the residual `isAlwaysChangeableInReadonly` carve-out (HTTP routing/session/output-shaping settings changeable under `readonly=1`) is behavioral, carries no access rights, and is documented in code.

**WS-05 is now complete (8/8).**
