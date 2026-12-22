## Include in every consumer, including incremental build probes.
when not defined(nimNativeAlloc): {.error: "requires Nimony's native allocator".}
when defined(gcAtomicArc):
  const manager = "atomicArc"
elif defined(gcArc):
  const manager = "arc"
elif defined(gcOrc):
  const manager = "orc"
elif defined(gcYrc):
  const manager = "yrc"
else: {.error: "unknown memory manager".}
when defined(nimNativeBackend):
  const backend = "n"
else:
  const backend = "c"
when defined(nimTypeNames):
  when not defined(release): {.error: "count in release only".}
  const mode = "counted"
elif defined(release):
  const mode = "release"
else:
  const mode = "debug"
echo "build ", backend, " ", manager, " ", mode
