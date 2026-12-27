## Compile-time execution plan built from a validated Schema.
## Separates semantic field policies from lookup, storage and construction heuristics.
{.feature: "staticContracts".}
import plugins, schema, cost
import std/strutils

type
  NodeStrategy* = enum
    RecordNode, SumNode, TransparentNode, ConvertedNode, CodecNode
  SlotDispatch* = enum
    LinearDispatch, SwitchDispatch
  ConstructMode* = enum
    DirectConstruct, BatchConstruct, SharedChoiceConstruct
  StorageKind* = enum
    LocalSlot, IgnoredFlag, GroupedSlot
  FieldStorage* = object
    case kind*: StorageKind
    of GroupedSlot:
      group*: GroupId
      offset*: GroupOffset
    of LocalSlot, IgnoredFlag: discard
  PathSource* = enum
    CanonicalPath, DynamicSpelling
  RestorePolicy* = enum
    RestoreRequired, RestoreDefault, RestoreSkipped
  FieldPlan* = object
    id*: FieldId
    label*, owner*: string
    parent*: RecordId
    gate*: GateId
    role*: FieldRole
    isRef*: bool
    writeActive*: bool
    validateOnWrite*: bool
    writeKey*: string
    writeConditional*: bool
    readActive*: bool
    validateOnRead*: bool
    restore*: RestorePolicy
    canonicalKey*: string
    inputs*: seq[string]
    missing*: MissingKind
    pathSource*: PathSource
    storage*: FieldStorage
  LayoutPlan* = object
    id*: LayoutId
    ctorName*, wire*: string
    namedOnly*, transparent*, tagPrefix*, fixedWrite*: bool
    writeWidth*, readCount*, recordCount*, rowCtors*, partCtors*: int
    dispatch*: SlotDispatch
    construct*: ConstructMode
    fields*: Pool[FieldId, FieldPlan]
    groups*: Pool[GroupId, Pool[GroupOffset, FieldId]]
  DispatchHint* = enum
    AutoDispatch, ForceLinear, ForceSwitch
  ConstructHint* = enum
    AutoConstruct, ForceDirect, ForceBatch, ForceShared, ForceNested
  GroupHint* = enum
    AutoGroup, ForceGrouped, ForceUngrouped
  PlanHints* = object
    dispatch*: DispatchHint
    construct*: ConstructHint
    grouping*: GroupHint
    semanticOnly*: bool
  SchemaPlan* = object
    name*, owner*: string
    mode*: SchemaMode
    strategy*: NodeStrategy
    participant*: FieldId
    layouts*: Pool[LayoutId, LayoutPlan]

proc `=copy`(dest: var LayoutPlan; src: LayoutPlan) {.error.}
proc `=dup`(src: LayoutPlan): LayoutPlan {.error.}
proc `=copy`(dest: var SchemaPlan; src: SchemaPlan) {.error.}
proc `=dup`(src: SchemaPlan): SchemaPlan {.error.}

proc parseHints*(text: string; where: NifCursor): PlanHints {.raises: SchemaError.} =
  result = default(PlanHints)
  if text == "": return
  for raw in text.split(','):
    let token = raw.strip()
    case token
    of "", "default": discard
    of "linear": result.dispatch = ForceLinear
    of "switch": result.dispatch = ForceSwitch
    of "direct": result.construct = ForceDirect
    of "batch": result.construct = ForceBatch
    of "shared": result.construct = ForceShared
    of "nested": result.construct = ForceNested
    of "grouped": result.grouping = ForceGrouped
    of "ungrouped": result.grouping = ForceUngrouped
    of "semantic": result.semanticOnly = true
    else: bad(where, "unknown plan strategy hint: " & token)

proc scalarKey*(t: NifCursor): string =
  # Compare closed builtin types only. Do not equate aliases by spelling,
  # drop foreign attributes, or move managed values out of array elements.
  if t.typeKind notin {IT, UT, FT, BoolT}: return ""
  result = t.tagText
  var bits = t.firstChild
  if bits.hasMore:
    if bits.kind != IntLit: return ""
    result.add $bits.intValue
    skip bits
    if bits.hasMore: return ""

proc needsRecordGraph(m: Layout): bool =
  result = false
  if m.records.len > 1 and m.choices.len > 0: return true
  for choice in m.choices:
    if choice.owner != RootRecord: return true

proc canShareChoices(m: Layout; forced: bool): bool =
  if needsRecordGraph(m): return true
  if m.choices.len < 2: return false
  var combinations = 1
  for choice in m.choices:
    if choice.native or m.fields[choice.tag].gate != Shared: return false
    if combinations < 8:
      var labels = 0
      for arm in choice.arms: labels += arm.labels.len
      combinations *= labels
  if not forced and combinations < 8: return false
  for f in m.fields:
    if f.opts.depth > 1: return false
  result = true

proc canBatch(m: Layout; forced: bool): bool =
  if m.choices.len != 0: return false
  if not forced and m.fields.len < 16: return false
  for f in m.fields:
    if f.opts.depth > 1: return false
    if not forced and f.opts.noRead: return false
  result = true

proc grouped*(lp: LayoutPlan; i: FieldId): bool =
  lp.fields[i].storage.kind == GroupedSlot

proc offsets*(lp: LayoutPlan): string =
  var values: seq[string] = @[]
  for fp in lp.fields:
    if fp.storage.kind == GroupedSlot: values.add $fp.storage.offset
    else: values.add "0"
  result = values.join(", ")

proc buildLayoutPlan(id: LayoutId; m: Layout; hints: PlanHints): LayoutPlan {.raises: SchemaError.} =
  var fixedWrite = m.choices.len == 0
  var writeWidth, readCount = 0
  for f in m.fields:
    if not f.opts.noWrite:
      inc writeWidth
      if f.opts.predicate.hasMore or f.opts.missing.kind == RestoreNone: fixedWrite = false
    if not f.opts.noRead: inc readCount
  let dispatch =
    case hints.dispatch
    of ForceLinear: LinearDispatch
    of ForceSwitch: SwitchDispatch
    of AutoDispatch:
      if m.fields.len <= 4: LinearDispatch else: SwitchDispatch
  let construct =
    if needsRecordGraph(m): SharedChoiceConstruct
    else:
      case hints.construct
      of ForceDirect, ForceNested: DirectConstruct
      of ForceBatch:
        if canBatch(m, forced = true): BatchConstruct else: DirectConstruct
      of ForceShared:
        if canShareChoices(m, forced = true): SharedChoiceConstruct else: DirectConstruct
      of AutoConstruct:
        if canBatch(m, forced = false): BatchConstruct
        elif canShareChoices(m, forced = false): SharedChoiceConstruct
        else: DirectConstruct
  let est = estimateRecord(buildRecordSpec(m, RootRecord))
  let ctorName = if m.ctor.hasMore: spelling(m.ctor) else: ""
  result = LayoutPlan(
    id: id,
    ctorName: ctorName,
    wire: m.wire,
    namedOnly: m.namedOnly,
    transparent: m.transparent,
    tagPrefix: m.choices.len != 0 and not m.namedOnly,
    fixedWrite: fixedWrite,
    writeWidth: writeWidth,
    readCount: readCount,
    recordCount: m.records.len,
    rowCtors: est.row,
    partCtors: est.parts,
    dispatch: dispatch,
    construct: construct
  )
  for i, f in m.fields:
    let writeActive = not f.opts.noWrite
    let readActive = not f.opts.noRead
    let restore =
      if not readActive: RestoreSkipped
      elif f.opts.missing.kind != Required: RestoreDefault
      else: RestoreRequired
    let validateOnWrite = writeActive and f.opts.validator.hasMore
    let validateOnRead = readActive and f.opts.validator.hasMore
    let storage = if not readActive: FieldStorage(kind: IgnoredFlag) else: FieldStorage(kind: LocalSlot)
    let pathSource =
      if f.inputs.len > 1 and (validateOnRead or f.gate != Shared or not readActive): DynamicSpelling
      else: CanonicalPath
    let canonical = if f.inputs.len > 0: f.inputs[0] else: f.name
    result.fields.add FieldPlan(
      id: i,
      label: f.opts.label,
      owner: f.opts.source,
      parent: f.parent,
      gate: f.gate,
      role: f.role,
      isRef: f.isRef,
      writeActive: writeActive,
      validateOnWrite: validateOnWrite,
      writeKey: f.output,
      writeConditional: f.opts.predicate.hasMore or f.opts.missing.kind == RestoreNone,
      readActive: readActive,
      validateOnRead: validateOnRead,
      restore: restore,
      canonicalKey: canonical,
      inputs: f.inputs,
      missing: f.opts.missing.kind,
      pathSource: pathSource,
      storage: storage
    )
  if construct == BatchConstruct and hints.grouping != ForceUngrouped:
    let threshold = if hints.grouping == ForceGrouped: 1 else: 8
    var groups: seq[tuple[key: string; fields: Pool[GroupOffset, FieldId]]] = @[]
    for i, f in m.fields:
      template fp: FieldPlan = result.fields[i]
      if not fp.readActive or f.opts.withCodec.hasMore or f.opts.viaWire.hasMore or fp.validateOnRead:
        continue
      let key = scalarKey(f.decl.typ)
      if key == "": continue
      block assignGroup:
        for group in groups:
          if group.key == key:
            group.fields.add i
            break assignGroup
        var fields = default(Pool[GroupOffset, FieldId])
        fields.add i
        groups.add (key: key, fields: ensureMove(fields))
    for group in groups:
      if group.fields.len < threshold: continue
      let gid = result.groups.nextId
      for pos, index in group.fields:
        result.fields[index].storage = FieldStorage(kind: GroupedSlot, group: gid, offset: pos)
      result.groups.add move(group.fields)

proc buildPlan*(schema: Schema; hints = default(PlanHints)): SchemaPlan {.raises: SchemaError.} =
  let strategy =
    if schema.opts.withCodec.hasMore:
      CodecNode
    elif schema.opts.viaWire.hasMore:
      ConvertedNode
    elif schema.opts.transparent:
      TransparentNode
    elif schema.layouts.len > 0 and schema.layouts[RootLayout].ctor.hasMore:
      SumNode
    else:
      RecordNode
  result = SchemaPlan(
    name: schema.name,
    owner: schema.opts.source,
    mode: schema.mode,
    strategy: strategy,
    participant: schema.participant
  )
  for id, m in schema.layouts:
    result.layouts.add buildLayoutPlan(id, m, hints)

func modeText(m: SchemaMode): string =
  case m
  of PairedMode: "paired"
  of WriteOnlyMode: "serialize"
  of ReadOnlyMode: "deserialize"

func strategyText(s: NodeStrategy): string =
  case s
  of RecordNode: "record"
  of SumNode: "sum"
  of TransparentNode: "transparent"
  of ConvertedNode: "converted"
  of CodecNode: "codec"

func dispatchText(d: SlotDispatch): string =
  case d
  of LinearDispatch: "linear"
  of SwitchDispatch: "switch"

func constructText(c: ConstructMode): string =
  case c
  of DirectConstruct: "direct"
  of BatchConstruct: "batch"
  of SharedChoiceConstruct: "shared"

func missingText(m: MissingKind): string =
  case m
  of Required: "required"
  of ImplicitDefault: "implicit"
  of ExplicitDefault: "explicit"
  of DefaultFactory: "factory"
  of RestoreNone: "omitNone"

func roleText(r: FieldRole): string =
  case r
  of Ordinary: "ordinary"
  of Discriminator: "discriminator"
  of Payload: "payload"

func restoreText(r: RestorePolicy): string =
  case r
  of RestoreRequired: "required"
  of RestoreDefault: "default"
  of RestoreSkipped: "skipped"

func pathText(p: PathSource): string =
  case p
  of CanonicalPath: "canonical"
  of DynamicSpelling: "dynamic"

func storageText(s: FieldStorage): string =
  case s.kind
  of LocalSlot: "slot"
  of IgnoredFlag: "ignored"
  of GroupedSlot: "group:" & $s.group & "[" & $s.offset & "]"

proc dumpPlan*(plan: SchemaPlan; includeExecution = true): string =
  var lines: seq[string] = @[]
  lines.add "schema=" & plan.name & " mode=" & modeText(plan.mode) &
      " strategy=" & strategyText(plan.strategy) & " owner=" & plan.owner
  for id, lp in plan.layouts:
    var header = "layout=" & $id & " ctor=" & lp.ctorName & " namedOnly=" & $lp.namedOnly &
        " tagPrefix=" & $lp.tagPrefix & " fixedWrite=" & $lp.fixedWrite
    if includeExecution:
      header.add " dispatch=" & dispatchText(lp.dispatch) &
          " construct=" & constructText(lp.construct) &
          " groups=" & $lp.groups.len &
          " records=" & $lp.recordCount &
          " ctors=" & $lp.rowCtors & "+" & $lp.partCtors
    lines.add header
    for fp in lp.fields:
      var line = "  field=" & $fp.id & " label=" & fp.label & " owner=" & fp.owner &
          " parent=" & $fp.parent & " gate=" & $fp.gate & " role=" & roleText(fp.role) &
          " write=" & $fp.writeActive & " valWrite=" & $fp.validateOnWrite & " output=" & fp.writeKey &
          " cond=" & $fp.writeConditional & " read=" & $fp.readActive & " valRead=" & $fp.validateOnRead &
          " restore=" & restoreText(fp.restore) &
          " canonical=" & fp.canonicalKey & " inputs=[" & fp.inputs.join(",") & "]" &
          " missing=" & missingText(fp.missing) & " path=" & pathText(fp.pathSource)
      if includeExecution:
        line.add " storage=" & storageText(fp.storage)
      lines.add line
  result = lines.join("\n")
