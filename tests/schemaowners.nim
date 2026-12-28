import sersir

type
  InputBase*[T] {.deserialize.} = object of RootObj
    id*: T
  OutputBase* {.serialize.} = object of RootObj
    id*: int
  FlatHeader* {.flattenable.} = object of RootObj
    code*: int
    cache {.skipped.}: int
