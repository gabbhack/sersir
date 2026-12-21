import sersir
from markedmodels import Custom

type Wrapper* {.serde.} = object
  payload*: Custom

proc make*(): Wrapper = Wrapper(payload: Custom(id: 1))
