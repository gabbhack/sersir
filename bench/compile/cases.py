"""Deterministic Nimony consumers. Each timed edit changes generated code."""

import re
from pathlib import Path
from textwrap import indent

DOMAIN = Path(__file__).with_name('domain.nim').read_text()
FORMATS = {'json': ('Json',), 'mp': ('MsgPack',), 'both': ('Json', 'MsgPack')}
PROJECTS = ['plain', 'tiny', 'core', 'marker', 'imports', 'json', 'mp', 'both',
            'test-json', 'test-mp']
PROBES = ['tiny', 'parser', 'marker', 'local', 'split']
# Factory name -> scale parameter. Flat models have four int fields each.
SCALES = {
    'bare': [16, 64], 'unused': [16, 64],
    'flat': [1, 4, 16, 32, 64], 'wide': [16, 64, 128, 256],
    'depth': [4, 8, 16], 'choices': [2, 4, 6, 8], 'calls': [32],
    'write': [16], 'read': [16], 'explicit': [16], 'batch': [16],
    'hooks': [16], 'aliases': [16], 'mp': [16], 'both': [16],
}
SCALE = [f'{kind}{n}' for kind, sizes in SCALES.items() for n in sizes]
DIRECTIONS = ['wideread128', 'widewrite128', 'mixed64']


def imports(fmt):
    modules = ['std/syncio', 'sersir'] + ['sersir_' + f.lower() for f in FORMATS[fmt]]
    return 'import ' + ', '.join(modules) + '\n'


def formats(case):
    return FORMATS['both'] if case in ('local', 'split') else FORMATS.get(case, ())


def project(case, *, raises=True, layouts=False):
    """Keep the same two modules, model declarations and construction in controls."""
    domain = DOMAIN
    if layouts:
        domain = domain.replace('  Customer* {.serde.} = object\n    id*: int',
                                '  Contact* = object').replace('    address*: Address', '''
  Id* {.serde(transparent).} = object
    value*: int
  Customer* {.serde.} = object
    id*: Id
    contact* {.flatten.}: Contact
    address*: Address''')
    if case in ('plain', 'tiny', 'parser', 'core'):
        domain = re.sub(r' \{\..*?\.\}', '', domain).replace('import sersir\n', '')
    app = 'import std/syncio, domain\n'
    if case == 'core':
        app += 'import sersir/core\n'
    elif case in ('tiny', 'parser'):
        app += 'template neverUsed() {.plugin: "stub".}\n'
    elif case == 'marker':
        app += 'import sersir\n'
    elif case != 'plain':
        app = imports(case if case in FORMATS else 'both') + 'import domain\n'
    app += '''let order = Order(id: 7, items: @[Item(sku: "sku", units: 2)])
let page = Page[Order](items: @[order], cursor: 9)
echo page.items.len
'''
    calls = ''
    for fmt in formats(case):
        if raises:
            calls += f'''try:
  let wire = to{fmt}(page)
  let p = from{fmt}(wire, Page[Order])
  echo wire.len, ":", p.items[0].items[0].units
except SerdeFailure as e: echo diagnostic(e).message
'''
            continue
        calls += f'''case to{fmt}(page)
of Ok(wire):
  case from{fmt}(wire, Page[Order])
  of Ok(p): echo wire.len, ":", p.items[0].items[0].units
  of Err(e): echo e.message
of Err(e): echo e.message
'''
    transport = ''
    if case in ('local', 'split'):
        wrapper = 'proc exchange*(page: Page[Order]) =\n' + indent(calls, '  ')
        if case == 'split':
            transport = imports('both') + 'import domain\n' + wrapper
            app = app.replace(imports('both'), 'import std/syncio, transport\n')
        else:
            app += wrapper
        calls = 'exchange(page)\n'
    return domain, app + calls, transport


def shape(case):
    kind, size = re.fullmatch(r'([a-z]+)([0-9]+)', case).groups()
    return kind, int(size)


def scale(case):
    """One module, one changed consumer. Only 'depth' shares child objects."""
    kind, n = shape(case)
    fmt = kind if kind in FORMATS else 'json'
    header = 'import std/syncio\n' if kind == 'bare' else imports(fmt)
    code = header
    if kind == 'hooks':
        code += 'func omit(x: int): bool = x == 0\n'
    wide = kind.startswith('wide') or kind == 'mixed'
    count = 1 if wide or kind in ('choices', 'calls') else n
    names = [f'Row{i}' for i in range(count)]
    marker = '' if kind in ('bare', 'explicit', 'batch') else ' {.serde.}'
    for i, name in enumerate(names):
        code += f'type {name}{marker} = object\n'
        if kind == 'choices':
            for j in range(n):
                code += f'  case flag{j}: bool\n  of true: v{j}: int\n  else: discard\n'
            continue
        for j in range(n if wide else 4):
            typ = names[i-1] if kind == 'depth' and i and not j else 'int'
            if kind == 'mixed':
                typ = ('int', 'uint8', 'bool', 'string')[j % 4]
            opts = {'aliases': f' {{.aliases("old{j}").}}',
                    'hooks': ' {.skipSerializeIf(omit), defaultValue: 0.}'}.get(kind, '')
            code += f'  f{j}{opts}: {typ}\n'
    if kind == 'explicit':
        code += ''.join(f'deriveSerde({name})\n' for name in names)
    elif kind == 'batch':
        code += 'deriveSerde(' + ', '.join(names) + ')\n'
    if kind == 'depth':
        names = names[-1:]
    if kind == 'calls':
        names *= n
    writing = kind not in ('read', 'wideread', 'choices', 'mixed')
    for i, name in enumerate(names):
        if writing:
            code += f'var x{i}: {name}\n'
        if kind in ('bare', 'unused'):
            code += f'discard x{i}\n'
            continue
        for f in FORMATS[fmt]:
            if writing:
                code += f'try: discard to{f}(x{i})\nexcept SerdeFailure as e: panic diagnostic(e).message\n'
            if kind not in ('write', 'widewrite'):
                empty = '"{}"' if f == 'Json' else "[0x80'u8]"
                # Intentionally empty wire: this measures specialization, not a round trip.
                code += f'try: discard from{f}({empty}, {name})\nexcept SerdeFailure: discard\n'
    return header, code
