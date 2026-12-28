import sersir

when declared(selfConversion) or declared(convertValue) or declared(tag) or declared(content) or declared(closed) or
    declared(emptySlot) or declared(filled) or declared(present) or declared(takeField) or
    declared(emptyOption) or declared(isSomeOption) or declared(requireWidth) or
    declared(requireNamedWriter) or
    declared(requireNamedReader) or declared(requireNonNil) or declared(checkWriteMode) or declared(checkReadMode) or
        declared(ignoreValue) or declared(openVariant) or declared(closeVariant) or
    declared(readVariant) or declared(finishVariant) or declared(writeTag) or declared(readTag) or
    declared(readContent) or declared(finishContent) or declared(ssWriteBody) or declared(ssReadBody) or
    declared(CodecSite) or declared(ssReadBodyWith) or declared(ssPlanDump) or declared(ssHasMarker) or
    declared(ssCheckConst) or declared(ssForwarder) or declared(ssCheckSlot) or
    declared(ssRegister) or declared(ssDefaultExpr) or declared(ssCheckHook) or declared(ssBindExpr) or
        declared(ssCheckBinding) or declared(ssCheckViaCycle) or declared(ssCheckVia) or
    declared(ssPrefer) or declared(ssExact) or declared(ssExplicit) or declared(ssLabels) or
    declared(ssExplicitLabels) or declared(NoExact) or
    declared(ssWriteFlag) or declared(ssReadFlag) or
    declared(SersirOrigin) or declared(Registration):
  {.error: "generator symbol in the public import".}
when declared(deriveSerde) or declared(deriveSerialize) or declared(deriveDeserialize) or
    declared(serdeOptions) or declared(configured) or
    declared(serializeWith) or declared(deserializeWith) or declared(deserWith) or
    declared(fromWire) or declared(tryFrom) or declared(into) or declared(tryInto):
  {.error: "removed pre-1.0 auto-derivation symbol in the public import".}
when declared(some) or declared(isSome) or declared(Table) or declared(encodePairs) or
    declared(checkWriter) or declared(matchField):
  {.error: "unrelated module in the public import".}

when declared(Result) or declared(Ok) or declared(Err):
  {.error: "unexpected result export".}
