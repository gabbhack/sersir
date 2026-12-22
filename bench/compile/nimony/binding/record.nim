when defined(inOwner):
  template default*(t: typedesc[bool]): bool = true

type Inner* = object
  flag*: bool

func factory*(): Inner = default(Inner)
