"""Syntax highlighting for the handbook's Nimony and shell examples."""

from pygments import highlight
from pygments.formatters import HtmlFormatter
from pygments.lexer import inherit
from pygments.lexers.nimrod import NimrodLexer
from pygments.lexers.shell import BashLexer
from pygments.token import Keyword, Name, Number


class NimonyLexer(NimrodLexer):
    # The stock pragma state consumes the closing dot after ")".
    # Tokenize the delimiters directly so strings and expressions use normal rules.
    tokens = {
        "root": [
            (r"\{\.\w*|\.\}", Name.Decorator),
            (r"(?:uint(?:8|16|32|64)?|byte)\b", Name.Builtin),
            inherit,
        ],
        "int-suffix": [(r"'u(?:8|16|32|64)?\b", Number.Integer, "#pop"), inherit],
    }


class ShellLexer(BashLexer):
    tokens = {
        "root": [(r"^(?:nimony|pnak|tools/ci\.sh|taskset)(?=\s)", Name.Builtin), inherit],
    }


def render(source, language, *args, **kwargs):
    lexer = ShellLexer if language in ("sh", "bash") else NimonyLexer
    return highlight(source, lexer(), HtmlFormatter(wrapcode=True))


# Both constructs used to swallow the following tokens without a build warning.
_sample = set(NimonyLexer().get_tokens("type T {.serde(x).} = object\nlet a = [7'u16, 11]"))
assert (Keyword, "object") in _sample and (Number.Integer, "11") in _sample
