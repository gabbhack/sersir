# id: s04ClientDirectCtor
# mode: check
# category: nimony
# expect: undeclared field: 'secret' for type ModelIncluded
import s04bridge
discard ModelIncluded(number: 7, secret: 5)
