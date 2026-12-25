# id: s04ClientDirectRead
# mode: check
# category: nimony
# expect: undeclared field: 'secret' for type ModelIncluded
import s04bridge
let m = makeModelIncluded(7, 5)
discard m.secret
