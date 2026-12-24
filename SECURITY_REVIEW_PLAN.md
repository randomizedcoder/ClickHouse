# ClickHouse Security Review Plan {#clickhouse-security-review-plan}

| | |
|---|---|
| Status | Plan (implementation phase to follow) |
| Date | 2026-12-23 |
| Base | Fork `randomizedcoder/ClickHouse`, branch `master` @ `39d4616658a5df991b0a4947d46ae5f54bfb1f47` |
| Working branch | `security-analysis` |
| Companion document | `SECURITY_REVIEW_IMPLEMENTATION.md` (to be created in phase 1; see [Deliverables](#deliverables)) |
| Findings handling | Private. No security-sensitive findings, PoCs, or exploit details are committed to this repository. See [Disclosure and safe handling](#disclosure-and-safe-handling). |

---

## 1. Objectives {#objectives}

This document defines the full plan for a security review of the ClickHouse codebase as of the base commit above. The review is a source-code-centric assessment: the goal is to find, verify, and document vulnerabilities and security weaknesses in the shipped code, with severity and exploitability determined from the code and default configuration.

Objectives:

1. **Map the attack surface.** Enumerate every remotely reachable entry point and every trust-boundary crossing, mapped to concrete code anchors.
2. **Deep-review the highest-risk code paths.** Prioritize unauthenticated remote code, then authenticated-but-untrusted user code paths, then local and supply-chain surfaces.
3. **Verify with dynamic tooling.** Confirm findings with sanitizer builds, existing fuzzers, targeted new fuzz targets, and reproduction tests.
4. **Produce actionable, traceable output.** Every task in this plan has an ID; the implementation document will record status, evidence, and findings against those IDs.
5. **Responsible disclosure.** Real vulnerabilities are reported to ClickHouse through the channels in `SECURITY.md` and are never published from this fork.

Non-goals (this is a plan, not the review itself):

- No code changes are made as part of the plan; remediation is out of scope unless separately requested.
- No infrastructure, deployment, or cloud-control-plane review beyond what is observable in the repository.

---

## 2. Scope {#scope}

### 2.1 In scope {#in-scope}

Everything shipped in this repository, treated as a set of trust zones:

| Zone | Contents |
|---|---|
| Server protocol servers | Native TCP protocol (`src/Server/TCPHandler`), HTTP interface (`src/Server/HTTPHandler`, `src/Server/HTTP/`), MySQL wire (`src/Server/MySQLHandler`), PostgreSQL wire (`src/Server/PostgreSQLHandler`), gRPC / ArrowFlight (`src/Server/GRPCServer`, `src/Server/ArrowFlight`), interserver (`src/Server/InterserverIOHTTPHandler`) |
| Keeper | `src/Coordination`, `src/Server/KeeperTCPHandler`, keeper HTTP endpoints and dashboard, `contrib/NuRaft`, `programs/keeper*` |
| Identity and access control | `src/Access` (authentication, LDAP, Kerberos, external HTTP auth, RBAC, row policies, quotas, settings profiles) |
| Query pipeline | `src/Parsers`, `src/Analyzer`, `src/Planner`, `src/Interpreters`, `src/Processors`, `src/Functions`, `src/Core` |
| Data ingestion and serialization | `src/Processors/Formats/Impl`, `src/Formats`, `src/Compression`, `src/Columns`, `src/DataTypes`, aggregate function state deserialization |
| Storage and filesystem | `src/Storages` (including `ObjectStorage`), `src/TableFunctions`, `src/Databases`, `src/Disks` |
| External integrations | MySQL/MSSQL/Oracle/PostgreSQL/MongoDB/Redis/Elasticsearch/BigQuery/ArrowFlight/Prometheus integrations, Kafka/NATS, external dictionaries, ODBC/library bridges (`src/BridgeHelper`), AI functions (`src/Functions/AI`, `contrib/ai-sdk-cpp`) |
| Code execution features | Executable UDFs (`src/Functions/UserDefined`), `executable` table function and dictionary sources, WASM UDFs (`contrib/wasmtime`), `programs/su`, `programs/self-extracting` |
| Cluster internals | Replication, `DatabaseReplicated` DDL, distributed queries, backups and restore (`src/Backups`) |
| Clients and local tools | `programs/client`, `programs/local`, `programs/keeper-client`, `programs/disks`, `programs/obfuscator`, `programs/install`, `programs/docker-init`, `programs/static-files-disk-uploader` |
| Build, packaging, supply chain | `contrib/` (325 vendored modules), `cmake/`, `nix/`, `packages/`, `docker/`, CI definitions in `.github/workflows` and `ci/` |
| Observability | System tables (`src/Storages/System`), query and part logs, masking, telemetry (`programs/metrics-agent`) |

### 2.2 Out of scope {#out-of-scope}

1. Vulnerabilities in ClickHouse Cloud or any SaaS control plane not in this repository.
2. Performance tuning, availability engineering, and feature work that is not security-relevant.
3. Third-party services (S3, LDAP servers, Kafka brokers, ...) beyond how ClickHouse interacts with them.
4. Social engineering, physical access, and end-user workstation compromise.
5. Historical CVEs already fixed on `master` (used only as calibration data for methodology, see [References](#appendix-c)).

---

## 3. Threat model {#threat-model}

### 3.1 Actors {#actors}

| ID | Actor | Capabilities | Placement |
|---|---|---|---|
| A1 | Unauthenticated remote attacker | Send arbitrary bytes to any open listener (8123/9000/9004/9005/9009/9181/9440/9363 by default, see `programs/server/config.xml`) | Network |
| A2 | Authenticated low-privilege SQL user | Run arbitrary SQL within grants; limited resources; typical multi-tenant case | Network |
| A3 | Authenticated admin SQL user | Full SQL: `CREATE`, `INSERT`, engine/table-function use, `system.*` access | Network |
| A4 | Malicious cluster node | Manipulate interserver traffic, parts fetch, replication protocol, distributed DDL | In-cluster network |
| A5 | Malicious data source | Craft files/blobs read by ClickHouse: Parquet/ORC/Arrow/CSV/JSON on disk, S3/GCS/Azure/HDFS/SFTP, Kafka/NATS payloads, remote MySQL/PostgreSQL results, backup archives | Outside trust boundary |
| A6 | Local unprivileged OS user | Read/modify readable files, race processes, abuse local tools | Same host |
| A7 | Network man-in-the-middle | Intercept/modify cleartext traffic: native protocol, HTTP, interserver, Keeper, external connections | Network path |
| A8 | Malicious document/URL issuer | Controls content fetched by `url`, `s3` and similar engines; metadata-service SSRF targets | Outside trust boundary |

### 3.2 Trust boundaries and entry points {#trust-boundaries}

Default ports and entry points (from `programs/server/config.xml`; every one of these is a place where untrusted bytes enter the server):

| Listener | Port | Handler | Authenticated by | Inbound trust | Review workstream |
|---|---|---|---|---|---|
| HTTP interface | 8123 | `src/Server/HTTPHandler` + `src/Server/HTTP/` | `src/Server/HTTP/authenticateUserByHTTP` | Arbitrary | WS-02 |
| Native TCP | 9000 | `src/Server/TCPHandler` | Native handshake | Arbitrary | WS-01 |
| MySQL wire | 9004 | `src/Server/MySQLHandler` | MySQL handshake | Arbitrary | WS-03 |
| PostgreSQL wire | 9005 | `src/Server/PostgreSQLHandler` | PG startup message | Arbitrary | WS-03 |
| Interserver | 9009 | `src/Server/InterserverIOHTTPHandler` | Interserver secret | Cluster nodes | WS-11 |
| Keeper TCP | 9181 / 9234 | `src/Server/KeeperTCPHandler` (+`Framing`), `src/Coordination` | Digest / SASL / ACL | Arbitrary | WS-12 |
| Metrics HTTP | 9363 | Prometheus endpoints | Unauthenticated by default | Cluster network | WS-18 |
| gRPC / ArrowFlight | 9100 (`grpc_port`) | `src/Server/GRPCServer` | TLS + clickhouse users | Arbitrary | WS-03 |

Additional untrusted inputs that cross trust boundaries without a network listener:

- INSERT payloads in every input format from A2/A3/A5 (WS-07).
- Aggregate function states, `Native`-encoded blocks, and compressed columns received from remote replicas (A4) (WS-07, WS-11).
- Files and object storage read by engines and table functions (A5, A8) (WS-08).
- External dictionary sources, Kafka/NATS streams, remote databases (A5) (WS-09).
- Backup/restore archives (A5) (WS-14).
- Server configuration itself when sourced from file, environment, or Keeper (`src/Common/Config`) (WS-13).

### 3.3 Assets {#assets}

- **C** — confidentiality of stored and in-flight data (table data, Keeper znodes, logs).
- **I** — integrity of data, metadata, parts, backups, and configuration.
- **A** — availability of the server and the cluster (DoS, resource exhaustion).
- **E** — arbitrary code execution in the server process (and beyond it: container/host pivot via `programs/su`, local file read/write).
- **S** — secret material: passwords, keys, tokens, connection credentials (`src/Access/AuthenticationData`, named collections, disk encryption keys, Keeper digests).

### 3.4 Priority rubric {#priority-rubric}

Workstream priority combines exposure and impact:

- **P0** — remotely reachable before or during authentication, or deserialization of remote-supplied encodings: A1/A5 paths.
- **P1** — reachable by an authenticated (possibly low-privilege) user, or protects secrets and cluster integrity: A2/A3/A4 paths and asset S.
- **P2** — local, build/packaging, observability, and hardening surfaces: A6 and defense-in-depth.

Findings severity (applied at reporting time, not during review) is defined in [Findings management](#findings-management).

---

## 4. Workstreams {#workstreams}

Each workstream lists: code anchors, priority, key review questions, method, deliverables, and task IDs to be tracked in the implementation document. Tasks are written for one focused session each unless noted.

### WS-01 — Native TCP protocol server {#ws-01}

- **Anchors:** `src/Server/TCPHandler`, `src/Server/TCPProtocolStack*`, `src/IO` (`VarInt`, `readStringBinary`, protocol revision negotiation), `src/Compression`, `DBMS_TCP_PROTOCOL_VERSION` handling.
- **Priority:** P0.
- **Questions:** authentication ordering (does any significant work happen before auth completes); rejection and exception paths for malformed packets; `compression` negotiation (`ENABLE_COMPRESSION`, LZ4/zlib deflate decompression limits); protocol revision confusion (client claiming old revision to bypass server-side validation); deserialization of `Data`/`Scalar` packets into column encodings (sized reads, field counts, allocation before validation); `max_query_size` vs memory usage on read; stack depth from recursive/packeted reads; `DBMS_MIN_REVISION_WITH_CLIENT_INFO` fields consumed unsafely (e.g. client-supplied `client_hostname`, `quota_key`); SASL/plain handshake downgrade; TLS wrapping (`tcp_port_secure`, `SSLSocket`, `CertificateReloader`).
- **Method:** read `TCPHandler` line-by-line against the protocol; for every `read*Binary` call, verify the upper bound before allocation; build the `tcp_query_packet_fuzzer` target (`src/Server/fuzzers`) and review coverage of handshake states; write packet-level scenarios replayed against `build/clickhouse server` with modified clients.
- **Deliverables:** annotated packet-state machine with validation checks; fuzzer corpus additions; findings.
- **Tasks:** `T01.1` handshake and pre-auth states; `T01.2` post-auth query and data packet handling; `T01.3` compression negotiation and codec calls; `T01.4` `Native` block/column decoders reachable from `Data` packets; `T01.5` exception, cancel, and error paths; `T01.6` protocol revision and client-info fields; `T01.7` TLS and `tcp_port_secure` configuration paths.

### WS-02 — HTTP interface {#ws-02}

- **Anchors:** `src/Server/HTTPHandler`, `src/Server/HTTP/` (`ReadHeaders`, `HTTPServerRequest`, `checkHTTPHeader`, `HTMLForm`, `authenticateUserByHTTP`, `deferHTTP100Continue`, `setReadOnlyIfHTTPMethodIdempotent`, `exceptionCodeToHTTPStatus`, `sendExceptionToHTTPClient`), `src/Server/HTTPHandlerFactory`, `HTTPPathHints`, `IndexRequestHandler`, `createTableForHTTPPathUpload`.
- **Priority:** P0 (this is the primary unauthenticated network surface).
- **Questions:** header parsing limits (`max_http_request_header_size`-family settings, field count, header count); `Expect: 100-continue` behavior; chunked-body and `Content-Length` confusion (request smuggling against front proxies); URL/parameter parsing (`HTMLForm`, `query_params`, `X-ClickHouse-Format` and friends); URL-encoded and UTF-8 handling in paths; auth via `X-ClickHouse-User`/`X-ClickHouse-Key` and bearer tokens (`jwt`); request smuggling between HTTP methods and query text; CORS behavior (`add_http_cors_header`, allowed origins/headers/methods); header injection in responses (filenames from `INSERT ... FORMAT X`, `Content-Disposition`); whether error responses (`sendExceptionToHTTPClient`) leak paths, hostnames, or queries; `/ping`, `/replica_status`, health endpoints and their auth; upload endpoints (`createTableForHTTPPathUpload`) and path canonicalization; `HTTPServerConnection` connection-lifetime bugs (connection pool reuse with auth state).
- **Method:** read the HTTP server and connection code; use `http_request_fuzzer` (`src/Server/fuzzers`) and extend corpus with malformed chunking, oversized headers, mixed methods; run a local server (`build/clickhouse server`) under proxy configurations (plain HTTP/1.0, smuggling patterns from known proxy CVE classes) and compare behaviors.
- **Deliverables:** endpoint inventory with auth gate for each; fuzzer corpus; findings.
- **Tasks:** `T02.1` header parsing limits and edge cases; `T02.2` auth header/token handling in `authenticateUserByHTTP`; `T02.3` body/chunking/`Content-Length` semantics; `T02.4` parameter and URL parsing, smuggling vectors; `T02.5` endpoint inventory and per-endpoint auth matrix; `T02.6` CORS and response header injection; `T02.7` error-path information disclosure; `T02.8` HTTP-path upload tables and path hints.

### WS-03 — Wire-compatible and additional servers {#ws-03}

- **Anchors:** `src/Server/MySQLHandler` (+`src/Common/mysqlxx`), `src/Server/PostgreSQLHandler`, `PostgreSQLQuoting`, `src/Server/GRPCServer`, `src/Server/ArrowFlight`, `src/Server/GRPCServer` protos under `grpc_protos`.
- **Priority:** P0.
- **Questions:** handshake state machines for MySQL/PostgreSQL: cap flags and auth packet confusion, `mysql_clear_password`/SSL bit handling; PostgreSQL startup/`CANCEL_REQUEST` handling and injection via `MySQLDumpRowInputFormat`; identifier quoting in `PostgreSQLQuoting`/wire output (SQL injection when the client is a proxy); gRPC: message-size limits, reflection service exposure, TLS requirement (`grpc_enable_ssl`-family settings); ArrowFlight ticket and action deserialization.
- **Method:** code review plus `mysql_handshake_fuzzer`, `postgresql_startup_fuzzer`, and arrow-flight protoc-derived harnesses; protocol conformance runs against `build/clickhouse server` from `mysql`/`psql` clients and `programs/keeper-client` style raw sockets.
- **Deliverables:** per-protocol state map with validation gaps; findings.
- **Tasks:** `T03.1` MySQL handshake and auth exchange; `T03.2` MySQL command packet handling and result encoding; `T03.3` PostgreSQL startup, auth, and query paths; `T03.4` PostgreSQL wire quoting/escaping; `T03.5` gRPC server setup, limits, and endpoints; `T03.6` ArrowFlight ticket parsing and auth.

### WS-04 — Authentication and session management {#ws-04}

- **Anchors:** `src/Access/Authentication`, `AuthenticationData`, `Credentials`, `ExternalAuthenticators` (LDAP), `GSSAcceptor` (Kerberos), `src/Access/HTTPAuthClient` (external HTTP authenticator), `src/Server/HTTP/authenticateUserByHTTP`, users configuration, `src/Access/fuzzers`.
- **Priority:** P1 (cross-cutting with P0 surfaces above).
- **Questions:** password hash verification in `src/Access/Authentication` (`computeScramSHA256ClientProof`; hash types in `AuthenticationData`: `sha256_hex`, `double_sha1_hex`, plaintext): nonce handling for the salted schemes on the native protocol (server nonce, replay, comparison with timing-safe functions); LDAP: filter injection through usernames (`src/Access/Common` LDAP helpers), bind-as-user vs search-bind patterns, TLS verification settings; Kerberos: `GSSAcceptor` semantics, mutual auth, context lifetime; external HTTP authenticator (`HTTPAuthClient`): SSRF via attacker-controlled host parts, header injection via user names, TLS verification, credential forwarding to third parties, response parsing; session and token caching (`HTTPAuthClient`-style flows); credential reuse and URL-engine HTTP auth forwarding (interserver: `src/Interpreters/InterserverCredentials`; URL engines: locate the credentials handling during review); password hashing costs and DoS via expensive hash verification of unauthenticated requests; user enumeration timing differences; Keeper SASL.
- **Method:** read all `authenticate*` entry points (`Interpreters` authentication helpers); construct LDAP/Kerberos test setups only where feasible (`tests/` integration configs exist for LDAP/Kerberos); verify constant-time comparisons and nonce propagation by reading call graphs; fuzz `src/Access/fuzzers` targets.
- **Deliverables:** authentication flow diagram per mechanism; findings.
- **Tasks:** `T04.1` local password schemes and nonce exchange; `T04.2` LDAP configuration handling and filter construction; `T04.3` Kerberos `GSSAcceptor`; `T04.4` external HTTP authenticator; `T04.5` HTTP auth on the HTTP interface and JWT (`jwt-cpp` usage); `T04.6` HTTP credentials cache and URL-engine auth forwarding; `T04.7` unauthenticated request cost and enumeration.

### WS-05 — Authorization and multi-tenancy {#ws-05}

- **Anchors:** `src/Access/AccessControl`, `AccessRights`, `ContextAccess`, `ContextAccessParams`, `EnabledQuota`, `EnabledRowPolicies`, `EnabledSettings`, `GrantedRoles`, `CachedAccessChecking`, `DiskAccessStorage`, `AccessEntityIO`, definer semantics (`DefinerDependencies`), named collections.
- **Priority:** P1.
- **Questions:** grant matrix correctness: `GRANT`/`REVOKE` parsing into `AccessRights`, wildcard semantics, column-grant granularity; `readonly` enforcement matrix (which statements and table functions are gated); row-policy composition for OR-ed policies; definer rights for UDFs and views (definer vs invoker); named-collections ACL: does reading a named collection require credentials to be usable (`collection` grants); per-table `SETTINGS` overrides that bypass grants (e.g. `max_...` via `SETTINGS` clause); access-control on `system.*` tables; privilege checks missing on new statements or engines; `DiskAccessStorage` and access-entity storage on persistent disks (entity file injection); `UsersConfig` access storage precedence (order and shadowing of `<users>` from `users.xml`, `access_storage`, `users.d`).
- **Method:** read `AccessRights` matcher logic and enumerate its semantics; write a matrix of statement × privilege and verify each with a running server (`build/clickhouse server` with `users.xml` test users); audit newer statements (`ATTACH`, `UNDROP`, `CREATE DICTIONARY`, `BACKUP`...) for privilege checks; grep for missing `checkAccess` calls.
- **Deliverables:** statement-privilege matrix; findings.
- **Tasks:** `T05.1` `AccessRights` matcher semantics; `T05.2` `ContextAccess` per-statement enforcement; `T05.3` definer semantics for views/UDFs; `T05.4` named collections and engine-credential reuse; `T05.5` row policies; `T05.6` quotas and settings profiles; `T05.7` access-entity persistence and `DiskAccessStorage`; `T05.8` settings that bypass authorization.

### WS-06 — SQL parsing, analysis, execution {#ws-06}

- **Anchors:** `src/Parsers` (+`fuzzers`), `src/Analyzer`, `src/Planner`, `src/Interpreters` (`InterpreterFactory`, constant folding, `formatWithPossiblyHidingSecrets` callers), `src/TableFunctions/TableFunctionEval`, `TableFunctionFuzzQuery`, `TableFunctionFuzzJSON`, `src/Parsers/MySQL` and PostgreSQL parsers.
- **Priority:** P1.
- **Questions:** recursion/stack exhaustion in the recursive-descent parser despite `max_parser_depth`/`max_ast_depth`/`max_ast_elements` (verify defaults and that limits apply to all entry points including `MySQL`/`PostgreSQL` dialects); AST node counting vs memory; deep expressions in the analyzer/planner (constant folding recursion, query plan depth); string-building paths that produce dynamic SQL (search for `format`-built queries passed to nested `Interpreter` executions); `Eval` table function and constant folding invoking user-supplied expressions at `CREATE` time; scalar UDF inlining privilege checks; identifier injection through backticked names into derived contexts; `CREATE ... SELECT` privilege evaluation on merged plans; exception messages that echo attacker data across boundaries.
- **Method:** parser fuzzers exist (`src/Parsers/fuzzers`) — run with large corpora in `tmp/`; differential runs of dialect parsers (`mysql_parser` option) with same inputs; manual review of constant folding and `Eval`.
- **Deliverables:** parser-limit audit; findings.
- **Tasks:** `T06.1` limit enforcement across all parser entry points; `T06.2` analyzer/planner recursion; `T06.3` dynamic SQL construction paths; `T06.4` `Eval` and constant-folding execution; `T06.5` dialect parsers; `T06.6` exception message data flow.

### WS-07 — Input formats, codecs, aggregate states {#ws-07}

- **Anchors:** `src/Processors/Formats/Impl` (CSV, `JSON*`, `TSKV`, `Values`, `Avro`, `BSON`, `CapnProto`, `MsgPack`, `Native`, `MySQLDump`, `HiveText`, `ExcelInputFormat`, `DWARF`, `GeoJSON`, `Form`, `Freeform`, ...), `src/Formats`, `src/Compression` (+fuzzers), `src/IO/Deflate` (+fuzzers), aggregate function state serialization (`src/AggregateFunctions`), `src/Columns`, `src/DataTypes`, `src/Core` field decoding, `src/Storages/fuzzers`.
- **Priority:** P0 for machine-oriented formats (`Native`, `CapnProto`, `Avro`, `BSON`, `MsgPack`, compressed columns, aggregate states — all reachable from remote data or `INSERT`), P1 for text formats.
- **Questions:** every length-prefixed read: is the bound validated against remaining data before allocation; overflow in element counts and offsets (sized reads, `readStringBinary` on 64-bit lengths); column encodings in `Native` and aggregate states: are `Serialization` decoders defensive against inconsistent offsets/indices; exception-safety of partial decode (throw, not `assert`/abort); compression codec identifier trust (`CODEC_NONE`/`Delta`/`DoubleDelta`/`Gorilla`/`ZSTD` with attacker parameters — dictionary size, level, memory during decompress); `max_...` guards on deserialized sizes; `CapnProto`/`protobuf` schema handling (`format_schema` loads a schema file — path handling overlaps WS-08); integer overflow in `LowCardinality` indices; nested array depth caps (`input_format_...`, `max_...` settings) vs deep recursion in JSON parser (simdjson fallback, `JSONEachRow` state machine); `BSON`/`MsgPack` deep nesting; `Values` format parsing (reuses the SQL parser); text format row length caps.
- **Method:** this is the primary fuzz target: run existing fuzzers (`src/Formats/fuzzers`, `src/Processors/fuzzers`, `src/Compression/fuzzers`, `src/IO/Deflate/fuzzers`, `src/DataTypes/fuzzers`, `src/AggregateFunctions/fuzzers`, `src/Columns/fuzzers`) under ASan in `build_asan` for extended sessions with corpuses in `tmp/`; identify formats and codecs without a fuzzer target and add targets (implementation-phase deliverable); review the biggest decoders manually against the "validate then allocate" rule; cross-check `nightly_fuzzers.py` coverage list.
- **Deliverables:** fuzzer coverage matrix per format/codec/state; new/extended fuzz targets list; findings.
- **Tasks:** `T07.1` `Native` column encoders/decoders audit; `T07.2` aggregate state deserialization; `T07.3` compression codec dispatch and parameters; `T07.4` `CapnProto`/`Protobuf` schema loading and decoding; `T07.5` binary formats: Avro/BSON/MsgPack/ORC/Arrow; `T07.6` JSON family; `T07.7` CSV/TSV/Values/HiveText/text family; `T07.8` Excel/GeoJSON/DWARF/Form/Freeform; `T07.9` fuzzer coverage matrix and gaps; `T07.10` format-level `max_` settings audit.

### WS-08 — Filesystem, object storage, table engines {#ws-08}

- **Anchors:** `StorageFile` (+`file`/`fileCluster` table functions, `ITableFunctionFileLike`), `StorageFilesystem`/`filesystem`, `StorageURL` + `url`, `src/Storages/ObjectStorage` (S3, GCS, Azure, HDFS, SFTP via `contrib/libssh`), `src/Databases` (`DatabaseFilesystem`, `DatabaseS3`, `DatabaseURL`, `DatabaseHDFS`), `src/Disks` (`DiskLocal`, `DiskEncrypted`, `DiskObjectStorage`, `DiskFromAST`, caches), `programs/server/FilesystemIsolationPaths`, `programs/static-files-disk-uploader`.
- **Priority:** P1.
- **Questions:** path traversal in `file`/`File` engines: `user_files_path` confinement — `..`, percent-encoding, symlinks (including TOCTOU between check and open), absolute paths, NUL bytes, `file` in `readonly` mode, `disk` and `path` subcolumns; `StorageFile` vs named collections bypasses; `FilesystemIsolationPaths` completeness; URL engines: SSRF to metadata services and localhost (enumerate the settings that restrict target selection and their enforcement points; IPv6/redirect handling), redirects across protocols, header injection via `url` headers settings, `URL` engine user-controlled `format` inference; S3/GCS/Azure/HDFS/SFTP: key/path normalization, hosted-bucket assumptions, credential scope via named collections, `SETTINGS` overriding credentials (`access_key_id` in SQL vs collections), TLS verification options; disk layer: `DiskLocal` path joins for parts, symlinked `disks`, cache path escapes, `DiskFromAST` (disk config from SQL — privilege checks), `DiskEncrypted` key handling overlaps WS-13; `DiskBackup`; `StorageRedis`/`StorageNATS` connection string handling; `FilesystemIsolationPaths` bypass review.
- **Method:** read `ITableFunctionFileLike` and each engine's path canonicalization; write targeted stateless tests under `tests/queries/0_stateless` using existing filesystem-access fixtures; attempt traversal variants (symlink, `..`, absolute, backslash on POSIX, percent-encoding) against a local server with a constrained user; review each object-storage client for redirect and header handling.
- **Deliverables:** path-handling audit table per engine; findings.
- **Tasks:** `T08.1` `file`/`StorageFile` path confinement; `T08.2` symlink and TOCTOU handling; `T08.3` URL engines and SSRF/redirect/header controls; `T08.4` object storage: path normalization and credential handling; `T08.5` SFTP/HDFS specifics; `T08.6` disk layer: local, encypted, from-AST, caches; `T08.7` filesystem databases (`s3`/`url`/`file`/`hdfs` engines in `CREATE DATABASE`); `T08.8` named collections hardening.

### WS-09 — External systems and SSRF surfaces {#ws-09}

- **Anchors:** `src/TableFunctions` (`TableFunctionMySQL`, `TableFunctionPostgreSQL`, `TableFunctionMSSQL`, `TableFunctionOracle`, `TableFunctionMongoDB`, `TableFunctionRedis`, `TableFunctionElasticsearch`, `TableFunctionBigQuery`, `TableFunctionArrowFlight`, `TableFunctionPrometheusQuery`), `src/Storages` (`StorageKafka`, `StorageNATS`, `StorageRedis`), `src/Dictionaries`, `src/Interpreters/ExternalLoader`, `src/BridgeHelper` (+`XDBCBridgeHelper`), `src/Functions/AI` (OpenAI/Anthropic providers, `contrib/ai-sdk-cpp`), external dictionaries, `StoragePostgreSQL`/`StorageMySQL` replication, `src/Client/ConnectionPool`, `HedgedConnections`.
- **Priority:** P1.
- **Questions:** credential exposure: SQL-visible `SETTINGS` vs named collections in every integration; TLS certificate verification defaults per client (`mysql`, `postgresql`, `mongodb`, `aws`, `libcurl`-based engines); connection-string parsing (injection of host/port/params; document-style connection strings in `MongoDB`/`Redis`); Redis protocol injection via crafted keys/hosts; Kafka SASL config from named collections; AI functions (`src/Functions/AI`): which users can configure endpoints, can they redirect to internal hosts, are API keys stored in named collections with `collection` grants; dictionaries: HTTP source headers, executable sources (overlaps WS-10), file paths; ODBC/library bridges (`src/BridgeHelper`): bridge protocol auth, parameter passing, remote bridge (`odbc_bridge_url`); replication from MySQL/PostgreSQL: SQL executed from external WAL, error handling of remote data; `StorageMySQL`/`StoragePostgreSQL` query building (identifier/constant quoting in query building on read) — pre-auth relative to the remote DB.
- **Method:** per-client review of constructor parameters; inventory every outbound call (`Poco::Net` or the in-tree HTTP stack in `src/IO/HTTP`) reachable from SQL with the privilege and settings that gate it; run SSRF matrix tests (localhost, `169.254.169.254`, DNS rebind names, IPv6 literals, URL parsers vs actual connection).
- **Deliverables:** outbound-network matrix: setting/function × auth × target control; findings.
- **Tasks:** `T09.1` outbound-call inventory and auth matrix; `T09.2` SQL databases (MySQL/MSSQL/Oracle/PostgreSQL) query construction; `T09.3` MongoDB/Redis/BigQuery/Elasticsearch/ArrowFlight; `T09.4` Kafka/NATS; `T09.5` AI functions; `T09.6` external dictionaries and bridge helpers; `T09.7` TLS verification defaults per integration; `T09.8` named-collection credential exposure across integrations.

### WS-10 — Server-side code execution features {#ws-10}

- **Anchors:** `src/Functions/UserDefined` (executable and `DriverInvoker` variants), `src/TableFunctions/TableFunctionExecutable`, executable dictionary sources, `contrib/wasmtime` (WASM UDFs), `programs/su`, `programs/self-extracting`, `process` code in `src/IO`/`src/Common` (process launching helpers), `userscripts` directories, `src/Functions/AI`.
- **Priority:** P1.
- **Questions:** who may create executable UDFs/dictionaries (privilege, `readonly` interplay); `argv` construction and parameter injection: shell command templates, splitting of input parameters, NUL/quote/UTF-8 handling; environment inheritance for child processes (secrets in env); executable pool: are pool processes shared between users (user separations — arguments passed via which channel); exit-status/error handling: can the child cause large stdout reads, zombie leaks; userscripts directory path control and file ownership; WASM: memory limits, gas/time limits, host-function exposure, entropy available in `wasmtime`; `programs/su` usage: who is it invoked for, privilege drop, path handling (is it setuid on target platforms, `p_root` interplay); `self-extracting`: extraction path safety (symlink overwrite) — overlaps WS-17; systemd/sandbox helpers interplay.
- **Method:** read each execution primitive and write the "who can reach it" row; run each with hostile argument payloads through `build/clickhouse server`; review process-launching helper usage (parameter vs shell; shell only with sanitized input).
- **Deliverables:** execution-surface matrix with privilege and isolation per primitive; findings.
- **Tasks:** `T10.1` executable UDFs and drivers; `T10.2` `executable` table function and input formats; `T10.3` executable dictionaries; `T10.4` WASM functions; `T10.5` userscripts directory and file handling; `T10.6` `programs/su`; `T10.7` self-extraction; `T10.8` privilege audit for all of the above.

### WS-11 — Cluster internals, replication, distributed queries {#ws-11}

- **Anchors:** `src/Server/InterserverIOHTTPHandler`, `StorageReplicatedMergeTree` parts fetch (`src/Storages` replication), `DatabaseReplicated` and DDL propagation (`src/Databases`), distributed query execution (`src/Server/DistributedQuery`, `src/Interpreters/Cluster`, `src/Interpreters/executeDDLQueryOnCluster`, `DDLTask`), `remote`/`clusterAllReplicas` table functions, Keeper client (`src/Common/ZooKeeper`), `src/Client`.
- **Priority:** P1 (remote unauthenticated against cluster nodes: 9009).
- **Questions:** interserver auth: `interserver_http_credentials` — HMAC correctness, default secret, downgrade to unauthenticated; part-fetch endpoints: path construction from request parameters, arbitrary file read/write via `endpoint`/relative paths, zstd-encapsulated payloads (decompression limits, overlaps WS-07); Keeper ACLs: `Coordination::ACLMap`, znode ACL bypass or weaken-on-modify (setAcls, ephemerals), super-digest handling; `DatabaseReplicated` DDL via Keeper: path traversal in query paths, privilege evaluation on replicas (definer on replicas), `replicated` metadata injection; distributed DDL queue: user-controlled `DDL query ID`, host lists in system tables; `remote` authentication: per-cluster users and secrets in config, cluster secret for distributed INSERT; redirect attacks: replica lists influenced by Keeper content (DNS, IPv6), cross-cluster node lists in `system.clusters`; `Fetch`ed parts: are checksums validated before applying (checksum schema, marks, column files) — pre-auth equivalence against malicious node; `Client`/`HedgedConnections` fallback behaviors; `InterpreterKillQueryQuery` cross-cluster propagation.
- **Method:** read the interserver handler fully; attacker-node scenarios: two-node test cluster in `tests/integration` (or `remote('127.0.0.{1,2}')` stateless clusters), one "compromised" via its own SQL, verifying what the second node accepts; checksum verification audit for `Fetch` paths.
- **Deliverables:** node-to-node trust review; findings.
- **Tasks:** `T11.1` interserver handler and credentials; `T11.2` parts fetch and checksum verification; `T11.3` replicated DDL via Keeper; `T11.4` Keeper ACL semantics; `T11.5` distributed queries and `remote` auth; `T11.6` cluster config parsing from Keeper; `T11.7` replica-list trust and redirects.

### WS-12 — Keeper security {#ws-12}

- **Anchors:** `src/Coordination` (`KeeperTCPHandler`-adjacent: `ACLMap`, `FourLetterCommand`, `Changelog`/`ChangelogPrefiller`, sessions), `src/Server/KeeperTCPHandler` + `KeeperTCPHandlerFraming`, Keeper HTTP endpoints and dashboard (`KeeperHTTPHandlerFactory`, `KeeperDashboardRequestHandler`, `KeeperJemallocHandler`, `KeeperReadinessHandler`), `src/Coordination/fuzzers`, `programs/keeper`, `programs/keeper-client`, `programs/keeper-converter`, `programs/keeper-bench`, S3 snapshots (Keeper S3 sink), `contrib/NuRaft`.
- **Priority:** P1.
- **Questions:** TCP framing (`KeeperTCPHandlerFraming`): length validation, handshake states, SASL/digest auth flow, downgrade; `FourLetterCommand`: which 4LWs are enabled by default (`four_letter_word_allow_list` in `src/Coordination/CoordinationSettings`), do any of them execute code or dump dangerous state (`envi`, `dump`, `stat` — verify); ACLs: super-digest misconfiguration exposure, `ACLMap` handling of creative-ACL semantics, `setAcls` downgrade chains, authz checks for children of znodes (`mkdir` under another's znode); session handling: session token reuse after client drop, rejoin attacks, expired-session ephemeral cleanup; HTTP handlers: `/keeper` API auth (dashboard, storage, prometheus metrics, jemalloc endpoints — `KeeperJemallocHandler` exposure and memory disclosures); NuRaft protocol trust between Keeper nodes (inter-node authentication), `keeper_server` config with secrets; snapshots to S3: credentials, path control, and content; the Keeper OOM/DoS via deep children, transaction size, watches fan-out; `keeper-converter`/`zookeeper-dump-tree` handling of untrusted snapshots.
- **Method:** full read of the framing and request-handling code; use `src/Coordination/fuzzers`; run `programs/keeper` locally and replay raw-socket cases; test ACL edge cases against a real `programs/keeper` server.
- **Deliverables:** Keeper trust model summary with gaps; findings.
- **Tasks:** `T12.1` TCP framing and handshake; `T12.2` request/txn validation and limits; `T12.3` ACL semantics and `ACLMap`; `T12.4` four-letter commands; `T12.5` HTTP endpoints and dashboard; `T12.6` NuRaft inter-node protocol; `T12.7` snapshots (local and S3); `T12.8` local tooling (`keeper-converter`, dump tools).

### WS-13 — Secrets, keys, encryption at rest and in flight {#ws-13}

- **Anchors:** `src/Common/Config` (`ConfigProcessor`, substitutions), `src/Interpreters` secret-masking trio (`formatWithPossiblyHidingSecrets`, `SecretArgumentsRegistry`, `FunctionSecretArgumentsFinder`), `query_masking_rules` implementation, `src/Disks/DiskEncrypted` and KMS integration, `src/Access/AuthenticationData`, named collections storage, `src/Server/CertificateReloader`, `src/Server/ACME`, TLS defaults in `src/Server/createServer`, `programs/obfuscator`, `programs/extract-from-config`.
- **Priority:** P1.
- **Questions:** configuration substitutions: can a SQL query influence config (e.g. `DiskFromAST` → encryption keys) and can config expansion pull secrets into reachable places (`config`, `env`, `keeper` substitution types); secret disclosure via SQL: named-collections `collection` read access, `system.named_collections`, `system.server_settings`, `system.config`-style tables (verify which settings are hidden, consistent with `SecretArgumentsSpec`); masking: does `formatWithPossiblyHidingSecrets` actually cover `SHOW CREATE`/`system.dictionaries`/query logs for every integration added recently (AI functions are new — masked?); TLS defaults: `verificationMode` for server/client endpoints, SNI handling, ciphers, session resumption, `ssl_cert_verification` defaults per integration; `DiskEncrypted`: key rotation, multi-key handling, key FaaS request surface; backup encryption; secrets in logs: `system.text_log`, sentry, exception paths printing config values; `clickhouse-obfuscator` correctness for sensitive dumps; `extract-from-config` exposing `users.xml` passwords from local files.
- **Method:** grep-driven inventory of `substitution` usages; trace `SecretArgumentsSpec` registrations vs all functions with secret arguments; run a server with representative config and enumerate every `system.*` read access path for secrets as a restricted user.
- **Deliverables:** secret-inventory and masking-coverage table; findings.
- **Tasks:** `T13.1` config substitution and env/Keeper-sourced values; `T13.2` SQL-visible secret inventory and named collections; `T13.3` masking coverage (`SecretArgumentsSpec` completeness); `T13.4` TLS defaults, client and server; `T13.5` disk encryption and KMS; `T13.6` ACME challenge handling; `T13.7` secrets in logs and telemetry; `T13.8` local config-reading tools.

### WS-14 — Backups, restore, and data movement {#ws-14}

- **Anchors:** `src/Backups`, `BACKUP`/`RESTORE` interpreters, disk backups (`DiskBackup`), `programs/clickhouse-disks`, `programs/static-files-disk-uploader`, `zookeeper-dump-tree`, ObjectStorageQueue (`src/Storages/ObjectStorageQueue`).
- **Priority:** P2.
- **Questions:** archive parsing (tar/zip contents — path traversal on restore, member-size vs disk usage, symlink members); Keeper path injection into `RESTORE`; privileges required to `BACKUP` and `RESTORE` (cross-database reads); backup credential handling for object-storage targets; `clickhouse-disks` path handling as a client tool; `ObjectStorageQueue` consuming attacker-controlled bucket listing (keys with special names → path handling, overlaps WS-08); `restore` of replicated metadata into a different cluster (session on metadata injection); unsafe deserialization within backups (aggregate states from backup content).
- **Method:** read `src/Backups` restore paths for member-name handling; test `RESTORE` against crafted archives stored under `tmp/` with path-traversal members (only on a disposable local server).
- **Deliverables:** backup trust review; findings.
- **Tasks:** `T14.1` archive parsing and member-name handling; `T14.2` restore privilege checks; `T14.3` backup target credential handling; `T14.4` queue-engine object handling; `T14.5` client-side disk tooling.

### WS-15 — Resource exhaustion and availability {#ws-15}

- **Anchors:** `src/Common/` limit mechanisms (`MemoryTracker`, `*WithMemoryTracking` containers, `limit` settings in `src/Core/Settings`), thread pools (`src/Common/ThreadPool`, `ThreadPoolCallbackRunnerLocal`), connection acceptance (`TCPServer`, `HTTPServer`, `ConnectionRegistry`), `ProcessList`, `system.*` heavy tables, background queues and `FileLog`/`ObjectStorageQueue` workers, async INSERT batching, interserver fetch concurrency.
- **Priority:** P1 (most likely A1 impact class).
- **Questions:** for every expensive server-side operation reachable pre-auth: memory, threads, file descriptors, wall-time; per-query limits: `max_memory_usage` family, `max_execution_time`, `max_rows_to_*`, `max_query_size` vs `max_ast_...` parsing cost, `http_max_*` fields/headers/body caps; can one connection consume a disproportionate share (idle keep-alive limits, `keep_alive_timeout`); can unauthenticated health endpoints be made expensive; `system.*` tables and metrics endpoints (`9363`) that scan everything without limits; DoS via prepared statements, context/setting stores (settings name explosion, `max_...` combinatorics), named-collections count; distributed amplification (one query, N nodes); background workers saturation via `Kafka`/`FileLog`/`ObjectStorageQueue` and heavy merges (remotely triggerable via `INSERT` shape); quota coverage of native/HTTP/mysql/pg entry points; DNS-based stalling on connection setup (`ConnectionPool`, `HedgedConnections` fan-out); `MemoryTracker` correctness so limits actually abort; the role of `programs/oom-canary` in availability diagnostics.
- **Method:** read acceptance paths and thread-pool dispatch for unbounded work; craft per-vector load cases against a local server with per-user quotas to verify each setting set actually bounds the resource; use the `analyze-assembly.py` and `cppexpr.sh` tools for specific hot-path questions.
- **Deliverables:** limit-coverage matrix (vector × limit setting × enforcement point); findings.
- **Tasks:** `T15.1` pre-auth cost inventory; `T15.2` per-query limit enforcement points; `T15.3` connection and keep-alive economics; `T15.4` `system.*` and metrics endpoints; `T15.5` background queues and triggerable background work; `T15.6` distributed amplification; `T15.7` quota coverage across protocol entry points; `T15.8` DNS/network-stall attack surface.

### WS-16 — Client tools and local surface {#ws-16}

- **Anchors:** `programs/client`, `programs/local`, `programs/keeper-client`, `programs/disks`, `programs/obfuscator`, `programs/install`, `programs/docker-init`, `programs/git-import`, `programs/metrics-agent`, `docker/`, `packages/`.
- **Priority:** P2.
- **Questions:** config discovery and precedence in `client`/`local` (`--config-file`, working dir, home), unprivileged-user file access (history, prompts, config write-back); `local` by design reads arbitrary files — is the trust boundary documented and are there server analogs (user files path) inconsistent with it; `install` writes: binary path handling, root-owned file overwrite through path components (symlink attacks); `docker-init` running as root (its `docker/` entrypoint scripts), `docker/` defaults (runs as `clickhouse` user? ports exposed? password default); `obfuscator` output determinism and secret leakage into output; `metrics-agent`: what data it sends and to where, can it be enabled accidentally; setuid bits (verify none — `programs/su` is a child-process helper, not setuid) — document the audit; `keeper-client` connecting without TLS by default; self-update paths (`programs/install` fetching tarballs — verify during review).
- **Method:** read each `programs/` entry; run as unprivileged local user against a disposable directory; check every script under `docker/` and `packages/` for command injection via environment/args.
- **Deliverables:** local-surface review; findings.
- **Tasks:** `T16.1` client config/precedence and file perms; `T16.2` `local` file access; `T16.3` `install` and self-update; `T16.4` docker images and init scripts; `T16.5` obfuscator; `T16.6` metrics-agent and telemetry; `T16.7` keeper/disks local tools; `T16.8` setuid/packaging privilege audit.

### WS-17 — Supply chain, build, packaging {#ws-17}

- **Anchors:** `contrib/` (325 modules — priority subset below), `cmake/`, `nix/`, `packages/`, `programs/self-extracting`, `ci/` and `.github/workflows` (including `ci/workflows/create_release.py`, `ci/workflows/nightly_reproducible_build.py`, `ci/workflows/weekly_cfi.py`, `ci/workflows/nightly_fuzzers.py`, `ci/workflows/weekly_fuzzers_corpus.py`).
- **Priority:** P2 (P1 for anything network-facing in the build, e.g. `curl`/`openssl`/`krb5`).
- **Questions:** dependency inventory and CVE review with emphasis on the vendored, network- or crypto-exposed modules (`contrib/openssl`, `contrib/krb5`, `contrib/cyrus-sasl`, `contrib/libssh`, `contrib/jwt-cpp`, `contrib/NuRaft`, `contrib/avro`, `contrib/aws-*`, `contrib/google-cloud-cpp`, `contrib/delta-kernel-rs`, `contrib/ai-sdk-cpp`, `contrib/wasmtime`, `contrib/jemalloc`, `contrib/SimSIMD`): version pins, local patches, and which functions feed them remote input; vendored fork patches hiding CVE fixes; build flags: PIE, RELRO, FORTIFY, stack canaries, `-Wl,-z` hardening, CFI (`weekly_cfi.py` scope), symbol stripping; self-extracting binary: extraction safety, signature verification, `sha256`-embedded checks; docker images: base image pinning, distroless variant, user privileges, entrypoint injection via env; packages: deb/rpm scripts and post-install hooks; CI: workflow triggers on untrusted inputs (pull_request_target-style pitfalls), third-party actions pinned by digest, artifact provenance and release signing (`create_release.py`); reproducibility (`nightly_reproducible_build.py`) implications for tamper detection; `nix/` build inputs.
- **Method:** generate the dependency/version table from `contrib/` and cross-check CVE databases offline; manual review of build/packaging scripts; produce a hardening checklist against the produced `build/clickhouse` binary (e.g. `readelf` checks run in the implementation phase, output to `tmp/`).
- **Deliverables:** dependency inventory with priorities and version pins; hardening checklist with pass/fail; findings.
- **Tasks:** `T17.1` dependency inventory and version table; `T17.2` CVE triage of priority dependencies; `T17.3` build-flag and binary hardening audit; `T17.4` self-extracting and release signing; `T17.5` docker and package scripts; `T17.6` CI workflow security; `T17.7` reproducible-build posture.

### WS-18 — Observability and information disclosure {#ws-18}

- **Anchors:** `src/Storages/System` (all `system.*` tables), `src/Loggers`, query logs (`system.query_log`, `query_thread_log`, `part_log`), `src/Interpreters` masking, Sentry integration, Prometheus endpoints, OpenTelemetry (`src/Core`/`src/Common` otel spans), heap profile endpoints (`src/Server/HTTP`, jemalloc `KeeperJemallocHandler` analog for the clickhouse server — verify), `system.stack_trace`-style tables, error rendering paths.
- **Priority:** P2.
- **Questions:** which `system.*` tables are readable by default users and leak: paths (`disks`, `parts`), config (`server_settings`), other tenants' queries (`query_log` access control, `system.processes` content), hostnames, IP addresses, user names (`processlist` masking parity with `formatWithPossiblyHidingSecrets` — `InterpreterShowProcesslistQuery`); query logs: `query_masking_rules` application points (are `INSERT` values masked when rules match, `system.query_log` vs `text_log`), logs of exceptions echoing user data; Sentry: what is sent, can a query text carry secrets, opt-out defaults; Prometheus metrics: label cardinality and content injection (metric labels built from user input); heap profile endpoints: auth requirement, exposure of address info; `SHOW PROCESSLIST` for low-priv users and masking parity with processlist for other users' queries.
- **Method:** enumerate `system.*` tables via `SHOW TABLES FROM system` against a disposable server with a low-priv user and inspect each for the leak classes; grep logger calls for interpolation of user-controlled values; verify masking invariants with tests.
- **Deliverables:** disclosure surface table; findings.
- **Tasks:** `T18.1` `system.*` table access control and content audit; `T18.2` query log masking; `T18.3` processlist and inter-user visibility; `T18.4` Sentry/telemetry content; `T18.5` metrics and profile endpoints; `T18.6` log-content review.

---

## 5. Cross-cutting methodology {#methodology}

### 5.1 Static analysis {#static-analysis}

1. Targeted taint searches: entry points (`TCPHandler`, HTTP parsing, format readers, dictionary/config loaders, Keeper framing) to sinks: file open, `system()`/`exec*` (via process helpers), network connect, memory allocation sized from input. Perform with `rg` queries listed in the implementation doc.
2. Semantic review of the "validate then allocate" invariant at every length-prefixed or size-carrying read in the audited paths; any exception must abort the read, not guess.
3. Sanitizer-visibility review: locate `NOLINT`/`NOLINTNEXTLINE` and disabled checks in security-relevant directories and re-audit those lines (existing branches of work in this fork have `nolint` cleanup context; do not port it — just treat suppressed diagnostics as findings candidates).
4. Tooling (run from repository root, results under `tmp/`): `clang-tidy` per config, CodeQL/Semgrep queries only if tooling is available locally; otherwise scripted `rg` audits.
5. ABI/layout questions (e.g. size of parser limit fields, alignment assumptions in format structures) answered with `.claude/tools/cppexpr.sh`, not guesses.

### 5.2 Fuzzing and dynamic analysis {#fuzzing}

Inventory of existing fuzz harnesses (all in `<component>/fuzzers` directories, built with `ENABLE_FUZZING=ON` or `FUZZERS_SINGLE_BINARY` into one binary): `src/Server/fuzzers` (`http_request`, `mysql_handshake`, `postgresql_startup`, `tcp_query_packet`), plus `src/Parsers`, `src/Interpreters`, `src/Compression`, `src/IO`, `src/IO/Deflate`, `src/Common/XML`, `src/Common/ZooKeeper`, `src/Common/mysqlxx`, `src/Access`, `src/AggregateFunctions`, `src/Columns`, `src/Core`, `src/DataTypes`, `src/Formats`, `src/Processors`, `src/Storages`, `src/Coordination`. In addition, `src/Client/BuzzHouse` provides a random-SQL query generator for whole-query semantic fuzzing.

Rules for the implementation phase:

1. Run each harness under the ASan build (`build_asan` per repository convention) with corpuses kept under `tmp/`; long sessions against WS-07 components first.
2. Build a coverage matrix (format/codec/state × harness) and treat every uncovered decoder as a task to either (a) add a harness, or (b) record a manual-review compensating note. New harnesses are implementation-phase work.
3. Cross-check with the nightly fuzzing CI definitions (`ci/workflows/nightly_fuzzers.py`, `ci/workflows/weekly_fuzzers_corpus.py`) to avoid duplicating what upstream already runs, and to know which limits the nightly run enforces.
4. Any sanitizer exception, or abort in release mode, becomes a finding and is minimized before being treated as a crash class.

### 5.3 Sanitizer builds and testing {#sanitizers}

- Sanitizer builds go into `build_asan`/TSan/MSan-style directories under the established `build_*` convention; build output redirects to a log file in the build directory, per repository rules; ninja is invoked without `-j`.
- Each candidate finding gets a minimal `.sql`/`.sh` stateless test sketch (even if it is not committed), and reproduction steps recorded in the implementation document.
- Integration tests (multi-server/Keeper setups) run via `python -m ci.praktika run "integration" --test <selectors>` from the repository root where a real cluster is required (WS-11, WS-12 scenarios).

### 5.4 Attack scenarios {#attack-scenarios}

Narratives used to drive review sessions and to verify findings end-to-end (each maps to workstreams):

1. **Anonymous probe** (A1, WS-01/02/03/12/15): a raw socket connects to every default port; goals: pre-auth memory-safety exception, pre-auth resource exhaustion, information leakage in banners/errors.
2. **Tenant boundary** (A2, WS-05/06/08/09/13): a SQL user with `CREATE` on one database: goals: read/write files outside `user_files_path` via engines and formats, SSRF, secret access via named collections or `system.*`, UDF abuse, other tenants' data.
3. **Poisoned data** (A5, WS-07/08/09/14): an attacker controls upstream files/buckets/streams/replicas consumed by ClickHouse: goals: memory-safety exceptions in parsers and deserializers, path escapes on read or restore, aggregate-state corruption.
4. **Compromised node** (A4, WS-11/12): one replica or Keeper node misbehaves: goals: part forging, DDL injection, znode ACL bypass, fake clusters steering traffic.
5. **Local user** (A6, WS-16/17): goals: config file influence, history/log leakage, packaging privilege issues.
6. **Network attacker** (A7, WS-13): cleartext channels: goals: session capture/replay, interserver abuse, credential sniffing, TLS downgrade where verification is optional.

### 5.5 Hardening checks {#hardening-checks}

Recorded as pass/fail rows in the implementation document (not remediation work):

- Binary hardening of `build/clickhouse`: PIE, full RELRO, stack canaries, FORTIFY use; CFI coverage per `weekly_cfi.py` scope.
- Sandbox posture: is `programs/su`-based isolation used for what it claims; seccomp/capabilities in `docker/` and packages.
- Resource-limit defaults in shipped `config.xml`/`users.xml` distributions.
- Secret handling defaults: masking rules off-the-shelf, telemetry endpoints, Keeper digest config guidance.

---

## 6. Findings management {#findings-management}

### 6.1 Severity taxonomy {#severity-taxonomy}

Every finding is scored with: severity (Critical/High/Medium/Low/Informational), CWE, CVSS vector (v3.1 or v4.0), exploitability conditions (authentication required? specific configuration? specific data? network position?), and confidence (confirmed/reproduced, code-review-confirmed, suspected).

Mapping guidance (details fixed per finding at reporting time):

- **Critical** — pre-authentication remote code execution; pre-auth arbitrary file read/write; cluster-wide auth bypass.
- **High** — post-auth RCE; auth bypass for specific mechanisms; SSRF to metadata services from a default low-priv user; stored corruption of parts/backups.
- **Medium** — path traversal with limited reach; secret disclosure in logs or `system.*` tables; DoS requiring significant but feasible resources; weak TLS defaults.
- **Low** — hardening gaps; minor information disclosure; theoretical DoS; quality issues in limit enforcement.
- **Informational** — trust-model notes, documentation gaps, defense-in-depth suggestions.

### 6.2 Findings register {#findings-register}

The register lives in `SECURITY_REVIEW_FINDINGS.md` (implementation phase). Each entry:

| Field | Content |
|---|---|
| ID | `F-NNN` |
| Workstream / task | e.g. `WS-08 / T08.1` |
| Title | short, no exploit details |
| Severity / CWE / CVSS | per taxonomy above |
| Location | file and line at the base commit |
| Exploitability | conditions and prerequisites |
| Status | new / verified / reported / fixed upstream / wont-fix |
| Report reference | Bugcrowd report ID or advisory link (added after reporting; see below) |

PoCs, step-by-step exploitation instructions, payloads, and reproducer files are **not** stored in this repository (public fork). They are kept locally under `tmp/` and provided only in the disclosure channel.

### 6.3 Disclosure and safe handling {#disclosure-and-safe-handling}

1. This fork is public. Therefore: findings, PoCs, exploit details, and even severity speculation stay out of commits, branch names, and commit messages. The findings register carries titles and locations only.
2. Confirmed vulnerabilities are reported to ClickHouse through the channels defined in `SECURITY.md` (the Bugcrowd program) and are tracked by report ID only.
3. Upstream `SECURITY.md` embargo policy applies to anything reported; nothing is published before the negotiated disclosure date.
4. If a finding has no upstream relevance (fork-only tooling), it is simply documented privately and excluded from the register.
5. Duplicate-with-known-advisory findings are recorded as `Informational` with the advisory link (see the security changelog under `docs` and upstream `SECURITY.md` for known issues).

---

## 7. Schedule and milestones {#milestones}

Effort in focused working days (parallelizable where noted). Sequencing follows priority; each phase gates the next.

| Phase | Window | Content | Exit criteria |
|---|---|---|---|
| 0 — Setup | 1–2 days | Build dirs (`build`, `build_asan`), fuzzer builds, corpuses in `tmp/`, tool verification; create `SECURITY_REVIEW_IMPLEMENTATION.md` skeleton | All tooling commands run once cleanly; attack-surface map skeleton populated |
| 1 — Entry points (P0) | 10–15 days | WS-01, WS-02, WS-03, WS-07 (+`T15.1` pre-auth cost inventory) | Every default listener reviewed; fuzzer matrix for formats complete; findings triaged and reported |
| 2 — Trusted-user and cluster surfaces (P1) | 20–30 days | WS-04, WS-05, WS-06, WS-08, WS-09, WS-10, WS-11, WS-12, WS-13, WS-15 | Workstream deliverable tables complete; scenario narratives executed at least once each |
| 3 — Local, supply chain, observability (P2) | 10–15 days | WS-14, WS-16, WS-17, WS-18 | Checklists pass/fail recorded |
| 4 — Verification and wrap-up | 5 days | Re-run fuzzers with new seeds from phase-1..3 findings; re-test reported items; final report | Findings register final; per-workstream summaries written; open items converted to follow-up tasks |

Total: roughly 6–10 focused weeks single-tracked, less if workstreams run in parallel (phases 1–3 can overlap heavily given separate sessions).

---

## 8. Deliverables {#deliverables}

1. `SECURITY_REVIEW_PLAN.md` — this document (the plan; frozen after review).
2. `SECURITY_REVIEW_IMPLEMENTATION.md` — the per-task execution record for every task ID in this plan: status (`todo`/`in progress`/`done`/`blocked`), evidence (files/lines inspected, commands and their log locations, tests written), and findings by ID. This is the document promised for the second step; it contains no exploit details.
3. `SECURITY_REVIEW_FINDINGS.md` — the findings register (schema in [Findings register](#findings-register)); sensitive detail omitted per [Disclosure and safe handling](#disclosure-and-safe-handling).
4. Local-only artifacts (never committed): PoCs, payloads, minified reproducers, sanitizer logs — under `tmp/`.
5. Optional upstream contributions (separate decision, out of band): new fuzz harnesses, regression tests, and fixes for reported issues — submitted through the disclosure channel or as clean, non-security-labeled PRs after the embargo lifts.

---

## 9. Assumptions and limitations {#assumptions}

1. Review is against the base commit; upstream movement during the review is tracked by re-testing findings on the current `master` before reporting, but no continuous rebase.
2. Dynamic testing happens on this workstation and on throwaway local clusters; behavior of cloud-managed deployments differs and is not covered.
3. Fuzzing is bounded by locally available compute; the nightly fuzzing CI (`nightly_fuzzers.py`, `weekly_fuzzers_corpus.py`) provides an upstream baseline that this review complements, not replaces.
4. Prioritized CVE triage in WS-17 is limited to dependencies used in default and common configurations; a full 325-module audit is explicitly out of scope.
5. Style conventions of this repository apply to any committed artifact: names of settings, functions, classes in inline code; ASan spelling; "exception" not "crash"; ISO dates.

---

## Appendix A: Attack-surface-to-code map {#appendix-a}

| Surface | Anchor | WS | Notes |
|---|---|---|---|
| Native protocol | `src/Server/TCPHandler` | WS-01 | Port 9000 / 9440 secure |
| HTTP | `src/Server/HTTPHandler`, `src/Server/HTTP/` | WS-02 | Port 8123; TLS 8443 variant |
| MySQL wire | `src/Server/MySQLHandler`, `src/Common/mysqlxx` | WS-03 | Port 9004 |
| PostgreSQL wire | `src/Server/PostgreSQLHandler` | WS-03 | Port 9005 |
| gRPC / ArrowFlight | `src/Server/GRPCServer`, `src/Server/ArrowFlight` | WS-03 | Default off |
| Interserver | `src/Server/InterserverIOHTTPHandler` | WS-11 | Port 9009 |
| Keeper | `src/Coordination`, `src/Server/KeeperTCPHandler` | WS-12 | Ports 9181/9234 |
| Metrics | Prometheus endpoints (`9363`) | WS-18 | Unauthenticated by default |
| Formats | `src/Processors/Formats/Impl` | WS-07 | Including `Native`, aggregate states |
| Compression | `src/Compression`, `src/IO/Deflate` | WS-07 | Wire-reachable codecs |
| File/URL/object engines | `src/Storages`, `src/TableFunctions` | WS-08, WS-09 | Includes SFTP via `contrib/libssh` |
| Disks | `src/Disks` | WS-08, WS-13 | `DiskEncrypted`, `DiskFromAST` |
| Databases from remote | `src/Databases` | WS-08 | `DatabaseS3`, `DatabaseURL`, `DatabaseHDFS`, `DataLake` |
| External DBs/dicts | `src/Dictionaries`, `src/BridgeHelper` | WS-09 | ODBC/library bridges |
| Streaming | `StorageKafka`, `StorageNATS`, `FileLog`, `ObjectStorageQueue` | WS-09, WS-15 | |
| AI functions | `src/Functions/AI` | WS-09 | Outbound HTTP |
| Executables | `src/Functions/UserDefined`, `TableFunctionExecutable`, `contrib/wasmtime` | WS-10 | |
| RBAC/authn | `src/Access` | WS-04, WS-05 | LDAP/Kerberos/external HTTP |
| Secrets | `src/Interpreters` masking trio, `src/Common/Config` | WS-13 | |
| Backups | `src/Backups` | WS-14 | |
| System tables | `src/Storages/System` | WS-18 | |
| Clients | `programs/*` | WS-16 | |

## Appendix B: Tooling quick reference {#appendix-b}

Repository-internal tools used by this review (all from the repository root; outputs under `tmp/`):

- Builds: `ninja` into `build*` directories, logs redirected into the build directory; sanitizer and fuzzer builds via CMake options `ENABLE_FUZZING`, `FUZZERS_SINGLE_BINARY`.
- CI links: `node .claude/tools/fetch_ci_report.js` and `python3 .claude/tools/fetch_perf_report.py` (used to check upstream sanitizer/fuzzer status for calibration).
- Structure/perf questions: `.claude/tools/cppexpr.sh` (sizes/layout) and `python3 .claude/tools/analyze-assembly.py` (hardening/codegen questions).
- Integration tests: `python -m ci.praktika run "integration" --test <selectors>`.
- Stateless tests: `./tests/queries/0_stateless/add-test <name>` — used in the implementation phase if any regression tests are contributed.

## Appendix C: References {#appendix-c}

- `SECURITY.md` — vulnerability response policy, supported versions, Bugcrowd program, embargo policy (autogenerated; do not edit).
- Security changelog (upstream): https://clickhouse.com/docs/whats-new/security-changelog/ — calibration data for known issue classes.
- `ci/workflows/nightly_fuzzers.py`, `ci/workflows/weekly_fuzzers_corpus.py`, `ci/workflows/weekly_cfi.py`, `ci/workflows/nightly_reproducible_build.py` — upstream security-relevant CI definitions.
- `programs/server/config.xml` — default listeners and ports.
- The base commit for all code anchors: `39d4616658a5df991b0a4947d46ae5f54bfb1f47` (fork `master`, 2026-12-23).
