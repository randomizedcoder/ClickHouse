# sanitizers — run the ASan + UBSan clickhouse server (clickhouse.asan)
# with its embedded default config and push well-formed and malformed
# traffic through it (../drivers/smoke-client.py): SQL over HTTP covering
# MergeTree, mutations, joins, every major format in both directions,
# hostile literals and functions; compressed, chunked and multipart HTTP
# bodies; malformed requests; and garbage on the native TCP port.
#
# count.txt is the number of sanitizer reports (ASan, LSan, UBSan); each
# report is kept under reports/.
#
{ pkgs, clickhouse }:

pkgs.runCommand "analysis-sanitizers"
  {
    nativeBuildInputs = [
      pkgs.python3
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.curl
    ];
  }
  ''
    mkdir -p $out/reports work/data work/tmp work/user_files work/format_schemas
    work=$PWD/work
    export HOME=$work

    export ASAN_OPTIONS="log_path=$work/san:detect_leaks=0:abort_on_error=0:halt_on_error=0"
    export UBSAN_OPTIONS="log_path=$work/san:print_stacktrace=1:halt_on_error=0"
    export ASAN_SYMBOLIZER_PATH=${pkgs.llvmPackages_22.llvm}/bin/llvm-symbolizer

    cd $work
    ${clickhouse.asan}/bin/clickhouse server -- \
      --path=$work/data/ --tmp_path=$work/tmp/ --user_files_path=$work/user_files/ \
      --format_schema_path=$work/format_schemas/ \
      --listen_host=127.0.0.1 --http_port=38123 --tcp_port=39000 \
      --mysql_port=0 --postgresql_port=0 --interserver_http_port=0 \
      --logger.console=1 --logger.level=warning \
      > $work/server.log 2>&1 &
    server=$!

    for _ in $(seq 1 300); do
      curl -sf http://127.0.0.1:38123/ping >/dev/null && break
      kill -0 $server 2>/dev/null || { tail -50 $work/server.log; exit 1; }
      sleep 1
    done

    status=0
    python3 ${../drivers/smoke-client.py} $out/responses.txt 38123 39000 || status=$?

    kill -TERM $server 2>/dev/null || true
    wait $server || true

    cp $work/server.log $out/ 2>/dev/null || true
    cp $work/san.* $out/reports/ 2>/dev/null || true

    {
      echo "=== ASan + UBSan smoke run ==="
      echo "client exit: $status (non-zero: the server stopped answering)"
      echo ""
      grep -h -E 'ERROR: (Address|Leak)Sanitizer|runtime error:' \
        $out/reports/* 2>/dev/null | sed 's/==[0-9]*==//' | sort | uniq -c | sort -rn || true
    } > $out/report.txt

    n=$(cat $out/reports/* 2>/dev/null \
      | grep -c -E 'ERROR: (Address|Leak)Sanitizer|runtime error:' || true)
    [ "$status" -eq 0 ] || n=$((n + 1))
    echo "$n" > $out/count.txt

    cat $out/report.txt
  ''
