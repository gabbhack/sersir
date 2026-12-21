import sersir

when declared(emptySlot) or declared(filled) or declared(present) or declared(takeField) or
    declared(requireNamed) or declared(ignoreValue) or declared(openVariant) or declared(closeVariant) or
    declared(readVariant) or declared(finishVariant) or declared(ssWriteBody) or declared(ssReadBody) or
    declared(ssCheckHook) or declared(ssWriteFlag) or declared(ssReadFlag) or declared(SersirOrigin):
  {.error: "generator symbol in the public import".}
