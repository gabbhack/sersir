from owner import nil

template show(xs: varargs[typed]) {.plugin: "inspect".}
show(owner.enabled, owner.enabled(true))
show:
  template lookup(arg: untyped) =
    owner.enabled(arg)
