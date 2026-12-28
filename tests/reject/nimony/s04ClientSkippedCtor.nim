# id: s04ClientSkippedCtor
# mode: check
# category: nimony
# expect: undeclared field: 'secret' for type ModelSkipped
import s04bridge
discard ModelSkipped(number: 7, secret: 5)
