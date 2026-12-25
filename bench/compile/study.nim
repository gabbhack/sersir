import common, options, compilebench, reports, runtime, memory, memoryreport, selftest, variants

const Usage = """Usage: bench/compile/study.sh COMMAND [arguments] [options]
  run {project|cold|probe|scale} OUT  Compile selected --cases and --backends
  runtime OUT                        Alternate two revisions of --fixtures
  memory OUT                         Compare --managers; use --check-only for preflight
  gcc-probe                          Profile generated C code
  variants OUT                       Measure Row/Part constructors and variant build costs (§15)
  summary DIR...                     Summarize builds by --phase, --case and --cols
  compare BEFORE AFTER               Compare build samples (--column ms)
  compare DIR                        Compare a paired runtime run
  memory-report DIR                  Validate evidence and print Markdown tables
  test                               Check synthetic data without taking measurements

Use a new output directory. For pins and examples see bench/compile/README.md."""

proc main() {.raises.} =
  let args = commandLineParams()
  if args.len == 0 or "--help" in args or "-h" in args:
    echo Usage
    return
  require work().len > 0 and here().len > 0, "Use the study.sh launcher to isolate temporary files"
  let cfg = parse(args)
  case cfg.action
  of "run": run(cfg)
  of "summary": summary(cfg)
  of "compare": compare(cfg)
  of "runtime": runtime(cfg)
  of "gcc-probe": gccProbe(cfg)
  of "variants": variants(cfg)
  of "memory": memory(cfg)
  of "memory-report": memoryReport(cfg.paths[0])
  of "test": selftest()
  else: fail("Unknown command: " & cfg.action)

try: main()
except ErrorCode as e:
  stderr.writeLine(if problem.len == 0: $e else: problem)
  quit(1)
